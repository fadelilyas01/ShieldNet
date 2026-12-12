"""
Tests de validation des améliorations SOC, rotation courte des JWT (15 min),
révocation globale des sessions, déblocage WAF, triage en masse et alertes anti-SSRF.
"""
import json
from datetime import timedelta
from django.conf import settings
from django.contrib.auth.models import User
from django.core.cache import cache
from django.test import TestCase, Client
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from shield_api.middleware import EmbeddedWAFMiddleware
from shield_api.models import AuditLog, AuditLogAction, BlacklistedNumber, SpamReport
from shield_api.security_alerts import _validate_webhook_url


class SocAndJwtRotationUpgradesTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = Client()
        self.api_client = APIClient()
        self.superuser = User.objects.create_superuser(
            username='soc_boss',
            email='boss@shieldnet.app',
            password='BossStrongPassword#2026!',
        )
        self.manager = User.objects.create_user(
            username='soc_mgr',
            email='mgr@shieldnet.app',
            password='MgrStrongPassword#2026!',
            is_staff=True,
            is_superuser=False,
        )

    def test_jwt_lifetime_is_short_and_rotating(self):
        """Vérifie que les jetons JWT ont une durée courte (<= 15 min) avec rotation et blacklist."""
        jwt_cfg = settings.SIMPLE_JWT
        self.assertLessEqual(jwt_cfg['ACCESS_TOKEN_LIFETIME'], timedelta(minutes=15))
        self.assertTrue(jwt_cfg['ROTATE_REFRESH_TOKENS'])
        self.assertTrue(jwt_cfg['BLACKLIST_AFTER_ROTATION'])
        self.assertTrue(jwt_cfg['UPDATE_LAST_LOGIN'])

    def test_web_admin_security_tab_renders(self):
        self.client.login(username='soc_boss', password='BossStrongPassword#2026!')
        res = self.client.get('/shield-ops-gateway/')
        self.assertEqual(res.status_code, 200)
        html = res.content.decode('utf-8')
        self.assertIn('tab-security', html)
        self.assertIn('Couverture 2FA', html)
        self.assertIn('Déconnecter mes autres appareils', html)

    def test_revoke_all_sessions_web_and_mobile_blacklists_jwts(self):
        # Créer un RefreshToken actif pour le superuser
        refresh = RefreshToken.for_user(self.superuser)
        self.client.login(username='soc_boss', password='BossStrongPassword#2026!')

        res = self.client.post('/shield-ops-gateway/operations/sessions/revoke-all/')
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertTrue(body['success'])
        self.assertGreaterEqual(body['revoked_jwts'], 1)
        self.assertTrue(
            AuditLog.objects.filter(user=self.superuser, action=AuditLogAction.ADMIN_SESSION_REVOKED).exists()
        )

        # Le refresh token révoqué doit être rejeté par /api/v1/auth/token/refresh/
        refresh_res = self.api_client.post('/api/v1/auth/token/refresh/', {'refresh': str(refresh)}, format='json')
        self.assertEqual(refresh_res.status_code, 401)

    def test_waf_unjail_web_and_mobile_restricted_to_superuser(self):
        jailed_ip = '198.51.100.77'
        cache.set(f"{EmbeddedWAFMiddleware.JAIL_PREFIX}{jailed_ip}", True, timeout=600)
        self.assertTrue(EmbeddedWAFMiddleware.is_ip_jailed(jailed_ip))

        # Manager refusé (403) sur l'endpoint mobile
        self.api_client.force_authenticate(user=self.manager)
        res_mgr = self.api_client.post('/api/v1/admin/waf/unjail/', {'ip_address': jailed_ip}, format='json')
        self.assertEqual(res_mgr.status_code, 403)
        self.assertTrue(EmbeddedWAFMiddleware.is_ip_jailed(jailed_ip))

        # Superuser autorisé (200) et IP libérée
        self.api_client.force_authenticate(user=self.superuser)
        res_ok = self.api_client.post('/api/v1/admin/waf/unjail/', {'ip_address': jailed_ip}, format='json')
        self.assertEqual(res_ok.status_code, 200)
        self.assertTrue(res_ok.json()['was_jailed'])
        self.assertFalse(EmbeddedWAFMiddleware.is_ip_jailed(jailed_ip))

    def test_triage_bulk_action_blocks_multiple_reports(self):
        r1 = SpamReport.objects.create(phone_hash='1' * 64, category='fraud')
        r2 = SpamReport.objects.create(phone_hash='2' * 64, category='phishing')

        self.client.login(username='soc_mgr', password='MgrStrongPassword#2026!')
        res = self.client.post(
            '/shield-ops-gateway/operations/triage/bulk/',
            data=json.dumps({'report_ids': [str(r1.id), str(r2.id)], 'action': 'escalate_block'}),
            content_type='application/json',
        )
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.json()['processed'], 2)
        self.assertTrue(BlacklistedNumber.objects.get(phone_hash='1' * 64).is_blocked)
        self.assertTrue(BlacklistedNumber.objects.get(phone_hash='2' * 64).is_blocked)

    def test_security_alert_webhook_ssrf_guard(self):
        self.assertEqual(_validate_webhook_url('http://hooks.slack.com/services/abc'), '')
        self.assertEqual(_validate_webhook_url('https://localhost/hook'), '')
        self.assertEqual(_validate_webhook_url('https://127.0.0.1/hook'), '')
        self.assertEqual(_validate_webhook_url('https://169.254.169.254/latest/meta-data/'), '')
