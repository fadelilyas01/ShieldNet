"""
Tests unitaires de sécurité pour le module de limitation de débit (Throttling)
Conformité OWASP API4:2023 / CWE-307 / CWE-770 / Zero-Vulnerability Standard.
"""
from django.test import TestCase, RequestFactory
from django.contrib.auth.models import User
from django.core.cache import cache
from shield_api.throttles import (
    get_client_ip,
    SensitiveAuthThrottle,
    SensitiveOtpThrottle,
    SensitiveRegisterThrottle,
    StrictReportSubmissionThrottle,
    PhoneCheckThrottle,
    BatchPhoneCheckThrottle,
    AIDiagnosticThrottle,
)


class ThrottlingSecurityTests(TestCase):
    def setUp(self):
        self.factory = RequestFactory()
        self.user = User.objects.create_user(
            username='rate_limit_user',
            email='throttle@shieldnet.app',
            password='TestPassword123!',
        )
        cache.clear()

    def tearDown(self):
        cache.clear()

    def test_get_client_ip_cloudflare_header_ignored_by_default(self):
        """CF-Connecting-IP ne doit pas être cru si l'API n'est pas derrière Cloudflare."""
        request = self.factory.get('/api/v1/check/')
        request.META['HTTP_CF_CONNECTING_IP'] = '198.51.100.42'
        self.assertEqual(get_client_ip(request), '127.0.0.1')

    def test_get_client_ip_cloudflare_header_when_enabled(self):
        request = self.factory.get('/api/v1/check/')
        request.META['HTTP_CF_CONNECTING_IP'] = '198.51.100.42'
        request.META['HTTP_X_FORWARDED_FOR'] = '10.0.0.1'
        with self.settings(TRUST_CLOUDFLARE_HEADER=True):
            self.assertEqual(get_client_ip(request), '198.51.100.42')

    def test_get_client_ip_x_real_ip_ignored(self):
        request = self.factory.get('/api/v1/check/')
        request.META['HTTP_X_REAL_IP'] = '198.51.100.43'
        self.assertEqual(get_client_ip(request), '127.0.0.1')

    def test_get_client_ip_x_forwarded_for_rightmost_untrusted(self):
        """L'entrée de gauche est contrôlée par le client : seule l'adresse ajoutée par le proxy compte."""
        request = self.factory.get('/api/v1/check/')
        request.META['HTTP_X_FORWARDED_FOR'] = '198.51.100.44, 203.0.113.9, 10.0.0.2'
        self.assertEqual(get_client_ip(request), '203.0.113.9')

    def test_get_client_ip_headers_ignored_from_untrusted_peer(self):
        """Un client direct (hors proxy de confiance) ne peut pas usurper une IP via les en-têtes."""
        request = self.factory.get('/api/v1/check/')
        request.META['REMOTE_ADDR'] = '203.0.113.50'
        request.META['HTTP_X_FORWARDED_FOR'] = '198.51.100.99'
        request.META['HTTP_CF_CONNECTING_IP'] = '198.51.100.98'
        with self.settings(TRUST_CLOUDFLARE_HEADER=True):
            self.assertEqual(get_client_ip(request), '203.0.113.50')

    def test_get_client_ip_malformed_forwarded_chain(self):
        request = self.factory.get('/api/v1/check/')
        request.META['HTTP_X_FORWARDED_FOR'] = '198.51.100.44, not-an-ip'
        self.assertEqual(get_client_ip(request), '127.0.0.1')

    def test_get_client_ip_remote_addr_fallback(self):
        request = self.factory.get('/api/v1/check/')
        request.META['REMOTE_ADDR'] = '192.0.2.10'
        self.assertEqual(get_client_ip(request), '192.0.2.10')

    def test_sensitive_auth_throttle_cache_key_anonymous(self):
        throttle = SensitiveAuthThrottle()
        request = self.factory.post('/api/v1/auth/login/')
        request.user = None
        request.META['REMOTE_ADDR'] = '192.0.2.1'

        key = throttle.get_cache_key(request, None)
        self.assertIn('throttle_sensitive_auth_ip_192.0.2.1', key)

    def test_sensitive_auth_throttle_cache_key_authenticated(self):
        throttle = SensitiveAuthThrottle()
        request = self.factory.post('/api/v1/auth/password/change/')
        request.user = self.user

        key = throttle.get_cache_key(request, None)
        self.assertIn(f'throttle_sensitive_auth_user_{self.user.pk}', key)

    def test_sensitive_otp_throttle_cache_key_with_email(self):
        throttle = SensitiveOtpThrottle()
        request = self.factory.post('/api/v1/auth/email/send-otp/')
        request.data = {'email': 'Target.User@ShieldNet.App'}
        request.user = None

        key = throttle.get_cache_key(request, None)
        self.assertIn('throttle_sensitive_otp_email_target.user@shieldnet.app', key)

    def test_sensitive_otp_throttle_cache_key_authenticated_fallback(self):
        throttle = SensitiveOtpThrottle()
        request = self.factory.post('/api/v1/auth/email/send-otp/')
        request.data = {}
        request.user = self.user

        key = throttle.get_cache_key(request, None)
        self.assertIn(f'throttle_sensitive_otp_user_{self.user.pk}', key)

    def test_sensitive_register_throttle_cache_key(self):
        throttle = SensitiveRegisterThrottle()
        request = self.factory.post('/api/v1/auth/register/')
        request.META['REMOTE_ADDR'] = '198.51.100.99'

        key = throttle.get_cache_key(request, None)
        self.assertIn('throttle_sensitive_register_ip_198.51.100.99', key)

    def test_strict_report_throttle_authenticated(self):
        throttle = StrictReportSubmissionThrottle()
        request = self.factory.post('/api/v1/reports/')
        request.user = self.user

        key = throttle.get_cache_key(request, None)
        self.assertIn(f'throttle_strict_report_user_{self.user.pk}', key)

    def test_phone_check_throttle_keys(self):
        throttle = PhoneCheckThrottle()
        anon_request = self.factory.get('/api/v1/check/')
        anon_request.user = None
        anon_request.META['REMOTE_ADDR'] = '198.51.100.10'
        self.assertIn('throttle_phone_check_ip_198.51.100.10', throttle.get_cache_key(anon_request, None))

        auth_request = self.factory.get('/api/v1/check/')
        auth_request.user = self.user
        self.assertIn(f'throttle_phone_check_user_{self.user.pk}', throttle.get_cache_key(auth_request, None))

    def test_batch_phone_check_throttle_keys(self):
        throttle = BatchPhoneCheckThrottle()
        request = self.factory.post('/api/v1/check/batch/')
        request.user = self.user
        self.assertIn(f'throttle_batch_phone_check_user_{self.user.pk}', throttle.get_cache_key(request, None))

    def test_ai_diagnostic_throttle_keys(self):
        throttle = AIDiagnosticThrottle()
        request = self.factory.post('/api/v1/ai/diagnose/')
        request.user = self.user
        self.assertIn(f'throttle_ai_diagnose_user_{self.user.pk}', throttle.get_cache_key(request, None))

    def test_throttle_rate_resolution(self):
        auth_throttle = SensitiveAuthThrottle()
        self.assertEqual(auth_throttle.get_rate(), '10/minute')

        otp_throttle = SensitiveOtpThrottle()
        self.assertEqual(otp_throttle.get_rate(), '5/minute')

        report_throttle = StrictReportSubmissionThrottle()
        self.assertEqual(report_throttle.get_rate(), '15/hour')

        phone_throttle = PhoneCheckThrottle()
        self.assertEqual(phone_throttle.get_rate(), '60/minute')
