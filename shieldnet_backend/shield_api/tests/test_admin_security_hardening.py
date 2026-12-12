"""
Tests de validation du durcissement avancé de la console d'administration (Zero-Trust Admin).

Couvre :
- Chiffrement au repos des secrets TOTP (CWE-312)
- Protection anti-rejeu RFC 6238 §5.2 des codes TOTP (CWE-294)
- Blocage strict du contournement 2FA via /2fa/setup/ (CWE-287)
- Rotation de clé de session lors de l'élévation 1FA -> 2FA (CWE-384)
- Moindre privilège sur UserProfileAdmin et masquage des secrets 2FA (CWE-269 / CWE-312)
- Liaison contextuelle de session (User-Agent / IP) et révocation anti-hijacking (CWE-384)
- Expiration d'inactivité et durée absolue des sessions admin (CWE-613)
- Liste blanche IP CIDR ADMIN_ALLOWED_IPS (CWE-284)
- En-têtes anti-cache, anti-indexation, COOP/CORP et CSP form-action 'self' (CWE-525 / CWE-1021)
- Journalisation WORM des connexions et verrouillages admin (CWE-778)
"""
import time
from django.contrib.admin.sites import site
from django.contrib.auth.models import User
from django.core.cache import cache
from django.test import TestCase, Client, RequestFactory, override_settings

from shield_api.admin import UserProfileAdmin, UserProfileInline
from shield_api.models import AuditLog, AuditLogAction, UserProfile
from shield_api.totp import (
    calculate_totp_code,
    decrypt_totp_secret,
    encrypt_totp_secret,
    generate_backup_codes,
    generate_totp_secret,
    verify_totp_code,
)


class AdminSecurityHardeningTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = Client()
        self.factory = RequestFactory()
        self.superuser = User.objects.create_superuser(
            username='sec_admin',
            email='sec_admin@shieldnet.app',
            password='UltraStrongPassword#2026!',
        )
        self.manager = User.objects.create_user(
            username='sec_manager',
            email='sec_manager@shieldnet.app',
            password='ManagerStrongPassword#2026!',
            is_staff=True,
            is_superuser=False,
        )
        self.profile = self.superuser.profile
        self.secret = generate_totp_secret()
        self.plain_codes, self.hashed_codes = generate_backup_codes(count=8)

    def test_totp_secret_encrypted_at_rest_and_transparently_decrypted(self):
        """Vérifie que le secret TOTP est chiffré en base (enc:v1:) et jamais en clair."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.profile.refresh_from_db()

        self.assertTrue(self.profile.two_factor_secret.startswith('enc:v1:'))
        self.assertNotIn(self.secret, self.profile.two_factor_secret)
        self.assertEqual(decrypt_totp_secret(self.profile.two_factor_secret), self.secret)

        # Compatibilité ascendante : un secret déjà chiffré n'est pas rechiffré
        self.assertEqual(encrypt_totp_secret(self.profile.two_factor_secret), self.profile.two_factor_secret)

        # Vérification fonctionnelle avec le secret chiffré stocké en base
        code = calculate_totp_code(self.secret)
        self.assertTrue(verify_totp_code(self.profile.two_factor_secret, code, user_id=self.superuser.id))

    def test_totp_replay_attack_blocked(self):
        """Vérifie qu'un code TOTP valide ne peut être utilisé qu'une seule fois (RFC 6238 §5.2)."""
        code = calculate_totp_code(self.secret)
        self.assertTrue(verify_totp_code(self.secret, code, user_id=self.superuser.id))
        # Rejeu immédiat du même code pour le même utilisateur : doit être refusé
        self.assertFalse(verify_totp_code(self.secret, code, user_id=self.superuser.id))

    def test_2fa_setup_overwrite_bypass_blocked(self):
        """
        Vérifie qu'un attaquant ayant le mot de passe d'un admin protégé par 2FA
        ne peut PAS accéder à /2fa/setup/ pour écraser le secret TOTP.
        """
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        original_stored_secret = self.profile.two_factor_secret
        self.client.login(username='sec_admin', password='UltraStrongPassword#2026!')

        # Tentative d'accès direct à /2fa/setup/ sans validation 2FA préalable
        res_get = self.client.get('/shield-ops-gateway/2fa/setup/')
        self.assertEqual(res_get.status_code, 302)
        self.assertIn('/shield-ops-gateway/2fa/verify/', res_get.url)

        # Même en POST direct
        res_post = self.client.post('/shield-ops-gateway/2fa/setup/', {'action': 'confirm', 'otp_code': '123456'})
        self.assertEqual(res_post.status_code, 302)
        self.assertIn('/shield-ops-gateway/2fa/verify/', res_post.url)

        self.profile.refresh_from_db()
        self.assertEqual(self.profile.two_factor_secret, original_stored_secret)

    def test_session_key_rotated_on_2fa_verification(self):
        """Vérifie la rotation de l'identifiant de session après validation 2FA (CWE-384)."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.client.login(username='sec_admin', password='UltraStrongPassword#2026!')
        session_key_before = self.client.session.session_key

        code = calculate_totp_code(self.secret)
        response = self.client.post('/shield-ops-gateway/2fa/verify/', {'otp_code': code})
        self.assertEqual(response.status_code, 302)

        session_key_after = self.client.session.session_key
        self.assertIsNotNone(session_key_after)
        self.assertNotEqual(session_key_before, session_key_after)

    def test_user_profile_admin_rbac_and_secret_exclusion(self):
        """
        Vérifie que UserProfileAdmin est strictement réservé aux super-administrateurs
        et que les secrets 2FA sont exclus de tous les formulaires d'administration.
        """
        profile_admin = UserProfileAdmin(UserProfile, site)

        req_mgr = self.factory.get('/shield-ops-gateway/shield_api/userprofile/')
        req_mgr.user = self.manager
        self.assertFalse(profile_admin.has_module_permission(req_mgr))
        self.assertFalse(profile_admin.has_view_permission(req_mgr))
        self.assertFalse(profile_admin.has_change_permission(req_mgr))
        self.assertFalse(profile_admin.has_delete_permission(req_mgr))

        req_super = self.factory.get('/shield-ops-gateway/shield_api/userprofile/')
        req_super.user = self.superuser
        self.assertTrue(profile_admin.has_module_permission(req_super))
        self.assertTrue(profile_admin.has_view_permission(req_super))

        self.assertIn('two_factor_secret', profile_admin.exclude)
        self.assertIn('two_factor_backup_codes', profile_admin.exclude)
        self.assertIn('two_factor_secret', UserProfileInline.exclude)
        self.assertIn('two_factor_backup_codes', UserProfileInline.exclude)

    def test_session_hijacking_user_agent_change_revokes_session(self):
        """Vérifie qu'un changement de User-Agent révoque immédiatement la session admin."""
        self.client.login(username='sec_admin', password='UltraStrongPassword#2026!')

        # Première requête avec UA légitime -> lie la session
        res1 = self.client.get('/shield-ops-gateway/', HTTP_USER_AGENT='Mozilla/5.0 LegitimateAdminBrowser/1.0')
        self.assertEqual(res1.status_code, 200)

        # Requête suivante avec un autre UA (vol de cookie) -> révocation immédiate
        res2 = self.client.get('/shield-ops-gateway/', HTTP_USER_AGENT='curl/8.4.0 AttackerReplay')
        self.assertEqual(res2.status_code, 302)
        self.assertIn('/shield-ops-gateway/login/?security_logout=1', res2.url)

        # AuditLog WORM consigné
        self.assertTrue(
            AuditLog.objects.filter(
                user=self.superuser,
                action=AuditLogAction.ADMIN_SESSION_REVOKED,
            ).exists()
        )

    @override_settings(ADMIN_SESSION_IDLE_TIMEOUT_SECONDS=60)
    def test_admin_session_idle_timeout_forces_relogin(self):
        """Vérifie l'expiration d'inactivité dédiée aux sessions d'administration (CWE-613)."""
        self.client.login(username='sec_admin', password='UltraStrongPassword#2026!')
        ua = 'Mozilla/5.0 AdminBrowser/1.0'
        res1 = self.client.get('/shield-ops-gateway/', HTTP_USER_AGENT=ua)
        self.assertEqual(res1.status_code, 200)

        # Simuler une inactivité supérieure au seuil
        session = self.client.session
        session['admin_session_last_seen'] = int(time.time()) - 120
        session.save()

        res2 = self.client.get('/shield-ops-gateway/', HTTP_USER_AGENT=ua)
        self.assertEqual(res2.status_code, 302)
        self.assertIn('/shield-ops-gateway/login/?session_expired=1', res2.url)

    @override_settings(ADMIN_ALLOWED_IPS=['10.20.30.0/24', '203.0.113.42'])
    def test_admin_ip_allowlist_blocks_unauthorized_and_allows_cidr(self):
        """Vérifie le filtrage IP strict par CIDR sur la console admin (CWE-284)."""
        # IP non autorisée (127.0.0.1 par défaut du client de test) -> 403 Forbidden
        res_denied = self.client.get('/shield-ops-gateway/login/')
        self.assertEqual(res_denied.status_code, 403)
        self.assertTrue(
            AuditLog.objects.filter(action=AuditLogAction.ADMIN_IP_DENIED).exists()
        )

        # IP dans la plage CIDR autorisée -> 200 OK
        res_allowed = self.client.get('/shield-ops-gateway/login/', REMOTE_ADDR='10.20.30.55')
        self.assertEqual(res_allowed.status_code, 200)

    def test_admin_security_and_anti_cache_headers(self):
        """Vérifie les en-têtes anti-cache, anti-indexation, COOP/CORP et CSP form-action."""
        res = self.client.get('/shield-ops-gateway/login/')
        self.assertEqual(res.status_code, 200)
        self.assertIn('no-store', res['Cache-Control'])
        self.assertEqual(res['Pragma'], 'no-cache')
        self.assertIn('noindex', res['X-Robots-Tag'])
        self.assertEqual(res['Cross-Origin-Opener-Policy'], 'same-origin')
        self.assertEqual(res['Cross-Origin-Resource-Policy'], 'same-origin')
        self.assertIn("form-action 'self'", res['Content-Security-Policy'])

    @override_settings(ADMIN_LOGIN_MAX_FAILURES_PER_IP=3, ADMIN_LOGIN_LOCKOUT_SECONDS=600)
    def test_admin_login_lockout_sets_retry_after_and_audit_log(self):
        """Vérifie l'en-tête Retry-After et la consignation AuditLog lors d'un verrouillage brute-force."""
        for _ in range(3):
            res = self.client.post(
                '/shield-ops-gateway/login/',
                {'username': 'sec_admin', 'password': 'WrongPassword!'},
            )
            self.assertEqual(res.status_code, 200)

        res_locked = self.client.post(
            '/shield-ops-gateway/login/',
            {'username': 'sec_admin', 'password': 'UltraStrongPassword#2026!'},
        )
        self.assertEqual(res_locked.status_code, 429)
        self.assertEqual(res_locked.headers.get('Retry-After'), '600')
        self.assertTrue(
            AuditLog.objects.filter(action=AuditLogAction.ADMIN_LOGIN_LOCKED).exists()
        )
