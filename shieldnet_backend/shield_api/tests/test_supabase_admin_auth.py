"""
Tests unitaires de la passerelle Zero-Trust Supabase Auth pour Admin & Manager.

Valide :
- Connexion SSO Admin (app_metadata.role='admin', aal='aal2') + AuditLog WEB_ADMIN
- Connexion SSO Manager (app_metadata.role='manager', aal='aal2') + AuditLog WEB_MANAGER
- Rejet strict des jetons sans MFA (aal='aal1' -> 403 MFA_REQUIRED)
- Rejet strict de l'usurpation via user_metadata.role='admin' (403 INSUFFICIENT_ROLE)
- Rejet de l'élévation de privilège (JWT admin sur compte Django non-superuser -> 403)
- Rejet des jetons expirés, malformés ou signés avec une mauvaise clé (401)
- Protection anti-SSRF sur SUPABASE_URL en mode production
"""
import json
import time
import jwt
from django.contrib.auth.models import User
from django.core.cache import cache
from django.test import TestCase, Client, override_settings

from shield_api.models import AuditLog, AuditLogAction
from shield_api.supabase_auth import SupabaseAuthError, _validate_supabase_base_url

TEST_SUPABASE_URL = 'https://shieldnet-test.supabase.co'
TEST_JWT_SECRET = 'test-supabase-jwt-signing-secret-32-chars-minimum'


def _make_supabase_jwt(
    email: str,
    app_metadata=None,
    user_metadata=None,
    aal: str = 'aal2',
    exp_offset: int = 600,
    secret: str = TEST_JWT_SECRET,
    extra_claims=None,
):
    now = int(time.time())
    payload = {
        'sub': '11111111-2222-3333-4444-555555555555',
        'email': email,
        'aud': 'authenticated',
        'iss': f'{TEST_SUPABASE_URL}/auth/v1',
        'iat': now,
        'exp': now + exp_offset,
        'aal': aal,
        'app_metadata': app_metadata if app_metadata is not None else {},
        'user_metadata': user_metadata if user_metadata is not None else {},
    }
    if extra_claims:
        payload.update(extra_claims)
    return jwt.encode(payload, secret, algorithm='HS256')


@override_settings(
    SUPABASE_URL=TEST_SUPABASE_URL,
    SUPABASE_JWT_SECRET=TEST_JWT_SECRET,
    SUPABASE_ADMIN_REQUIRE_AAL2=True,
    SUPABASE_VERIFY_ACTIVE_SESSION=False,
)
class SupabaseAdminAuthTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = Client()
        self.admin_user = User.objects.create_superuser(
            username='sb_admin',
            email='admin@shieldnet.app',
            password='AdminPassword#2026!',
        )
        self.manager_user = User.objects.create_user(
            username='sb_manager',
            email='manager@shieldnet.app',
            password='ManagerPassword#2026!',
            is_staff=True,
            is_superuser=False,
        )
        self.endpoint = '/shield-ops-gateway/auth/supabase/exchange/'

    def test_admin_sso_login_with_aal2_succeeds_and_audits(self):
        token = _make_supabase_jwt(
            email='admin@shieldnet.app',
            app_metadata={'role': 'admin'},
            aal='aal2',
            extra_claims={'shieldnet_role': 'admin'},
        )
        res = self.client.post(
            self.endpoint,
            data=json.dumps({'access_token': token}),
            content_type='application/json',
            HTTP_USER_AGENT='Mozilla/5.0 ShieldNetAdmin/1.0',
        )
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertTrue(body['success'])
        self.assertEqual(body['role'], 'admin')
        self.assertEqual(body['aal'], 'aal2')

        # Session établie et 2FA déjà validé via AAL2 -> accès direct au tableau de bord
        dash = self.client.get('/shield-ops-gateway/', HTTP_USER_AGENT='Mozilla/5.0 ShieldNetAdmin/1.0')
        self.assertEqual(dash.status_code, 200)

        # Journalisation WORM dans AuditLog
        self.assertTrue(
            AuditLog.objects.filter(
                user=self.admin_user,
                action=AuditLogAction.ADMIN_LOGIN_SUCCESS,
                source='WEB_ADMIN',
            ).exists()
        )

    def test_manager_sso_login_with_aal2_succeeds_with_web_manager_source(self):
        token = _make_supabase_jwt(
            email='manager@shieldnet.app',
            app_metadata={'role': 'manager'},
            aal='aal2',
        )
        res = self.client.post(
            self.endpoint,
            HTTP_AUTHORIZATION=f'Bearer {token}',
            HTTP_USER_AGENT='Mozilla/5.0 ShieldNetManager/1.0',
        )
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.json()['role'], 'manager')
        self.assertTrue(
            AuditLog.objects.filter(
                user=self.manager_user,
                action=AuditLogAction.ADMIN_LOGIN_SUCCESS,
                source='WEB_MANAGER',
            ).exists()
        )

    def test_aal1_without_mfa_is_rejected(self):
        token = _make_supabase_jwt(
            email='admin@shieldnet.app',
            app_metadata={'role': 'admin'},
            aal='aal1',
        )
        res = self.client.post(self.endpoint, HTTP_AUTHORIZATION=f'Bearer {token}')
        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.json()['code'], 'MFA_REQUIRED')

    def test_user_metadata_role_spoofing_is_rejected(self):
        """Un attaquant qui modifie son user_metadata.role='admin' doit être rejeté."""
        token = _make_supabase_jwt(
            email='admin@shieldnet.app',
            app_metadata={'role': 'user'},
            user_metadata={'role': 'admin'},
            aal='aal2',
        )
        res = self.client.post(self.endpoint, HTTP_AUTHORIZATION=f'Bearer {token}')
        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.json()['code'], 'INSUFFICIENT_ROLE')

    def test_manager_cannot_escalate_with_admin_claim(self):
        token = _make_supabase_jwt(
            email='manager@shieldnet.app',
            app_metadata={'role': 'admin'},
            aal='aal2',
        )
        res = self.client.post(self.endpoint, HTTP_AUTHORIZATION=f'Bearer {token}')
        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.json()['code'], 'ROLE_PRIVILEGE_MISMATCH')

    def test_expired_and_forged_tokens_are_rejected(self):
        expired = _make_supabase_jwt(
            email='admin@shieldnet.app',
            app_metadata={'role': 'admin'},
            aal='aal2',
            exp_offset=-60,
        )
        res_exp = self.client.post(self.endpoint, HTTP_AUTHORIZATION=f'Bearer {expired}')
        self.assertEqual(res_exp.status_code, 401)
        self.assertEqual(res_exp.json()['code'], 'TOKEN_EXPIRED')

        forged = _make_supabase_jwt(
            email='admin@shieldnet.app',
            app_metadata={'role': 'admin'},
            aal='aal2',
            secret='wrong-attacker-secret-key-00000000',
        )
        res_forged = self.client.post(self.endpoint, HTTP_AUTHORIZATION=f'Bearer {forged}')
        self.assertEqual(res_forged.status_code, 401)
        self.assertEqual(res_forged.json()['code'], 'INVALID_TOKEN')

    @override_settings(DEBUG=False, IS_TESTING=False)
    def test_ssrf_guard_blocks_http_and_localhost_in_production(self):
        with self.assertRaises(SupabaseAuthError) as ctx_http:
            _validate_supabase_base_url('http://example.supabase.co')
        self.assertEqual(ctx_http.exception.code, 'INVALID_SUPABASE_URL')

        with self.assertRaises(SupabaseAuthError) as ctx_local:
            _validate_supabase_base_url('https://localhost:54321')
        self.assertEqual(ctx_local.exception.code, 'SSRF_BLOCKED')
