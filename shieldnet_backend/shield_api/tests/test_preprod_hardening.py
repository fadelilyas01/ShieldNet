"""
Tests de non-régression du durcissement avant production (revue de sécurité du 11-12 novembre).
Couvre : rétention des IP du honeypot, verrouillage de la connexion admin, révocation des JWT.
"""
from datetime import timedelta
from io import StringIO

from django.contrib.auth.models import User
from django.core.cache import cache
from django.core.management import call_command
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient
from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken, OutstandingToken
from rest_framework_simplejwt.tokens import RefreshToken

from shield_api.models import AuditLog, AuditLogAction


class HoneypotRetentionTests(TestCase):
    def test_honeypot_ip_records_are_purged_after_30_days(self):
        """Une adresse IP est un renseignement personnel : aucune exclusion de la purge Loi 25."""
        log = AuditLog.objects.create(
            action=AuditLogAction.HONEYPOT_TRIGGERED,
            source='HONEYPOT',
            details="Scan hostile | IP: 203.0.113.7 | UA: test",
        )
        AuditLog.objects.filter(id=log.id).update(created_at=timezone.now() - timedelta(days=31))

        call_command('purge_expired_records', days=30, stdout=StringIO())

        self.assertFalse(AuditLog.objects.filter(id=log.id).exists())

    def test_recent_honeypot_records_are_kept(self):
        log = AuditLog.objects.create(
            action=AuditLogAction.HONEYPOT_TRIGGERED,
            source='HONEYPOT',
            details="Scan hostile | IP: 203.0.113.8 | UA: test",
        )
        call_command('purge_expired_records', days=30, stdout=StringIO())
        self.assertTrue(AuditLog.objects.filter(id=log.id).exists())


@override_settings(ADMIN_LOGIN_MAX_FAILURES_PER_IP=3, ADMIN_LOGIN_MAX_FAILURES_PER_USER=10)
class AdminLoginThrottleTests(TestCase):
    def setUp(self):
        cache.clear()
        self.admin_user = User.objects.create_superuser(
            username='ops_admin', email='ops@shieldnet.app', password='Str0ng-Admin-Passphrase!'
        )
        self.url = reverse('admin:login')

    def tearDown(self):
        cache.clear()

    def test_admin_login_locks_after_repeated_failures(self):
        for i in range(3):
            resp = self.client.post(self.url, {'username': 'ops_admin', 'password': f'wrong-{i}'})
            self.assertEqual(resp.status_code, 200)

        # Même le bon mot de passe est refusé pendant le verrouillage
        resp = self.client.post(self.url, {'username': 'ops_admin', 'password': 'Str0ng-Admin-Passphrase!'})
        self.assertEqual(resp.status_code, 429)

    def test_successful_login_resets_failure_counter(self):
        for i in range(2):
            self.client.post(self.url, {'username': 'ops_admin', 'password': f'wrong-{i}'})
        resp = self.client.post(self.url, {'username': 'ops_admin', 'password': 'Str0ng-Admin-Passphrase!'})
        self.assertIn(resp.status_code, (302, 303))

        self.client.logout()
        for i in range(2):
            resp = self.client.post(self.url, {'username': 'ops_admin', 'password': f'again-{i}'})
            self.assertEqual(resp.status_code, 200)


class JwtRevocationTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.user = User.objects.create_user(
            username='citizen_jwt', email='jwt@shieldnet.app', password='Initial-Passphrase-2026!'
        )

    def test_password_change_revokes_every_outstanding_refresh_token(self):
        first = RefreshToken.for_user(self.user)
        second = RefreshToken.for_user(self.user)
        self.client.force_authenticate(user=self.user)

        resp = self.client.post(reverse('auth-password-change'), {
            'old_password': 'Initial-Passphrase-2026!',
            'new_password': 'Brand-New-Passphrase-2026!',
            'confirm_password': 'Brand-New-Passphrase-2026!',
        }, format='json')
        self.assertEqual(resp.status_code, 200, resp.content)

        for token in (first, second):
            outstanding = OutstandingToken.objects.get(jti=token['jti'])
            self.assertTrue(BlacklistedToken.objects.filter(token=outstanding).exists())

        # Le nouveau jeton émis après le changement reste valide
        new_refresh = RefreshToken(resp.json()['tokens']['refresh'])
        self.assertFalse(BlacklistedToken.objects.filter(token__jti=new_refresh['jti']).exists())

    def test_logout_blacklists_refresh_token_and_refresh_is_rejected(self):
        refresh = RefreshToken.for_user(self.user)
        self.client.force_authenticate(user=self.user)

        resp = self.client.post(reverse('auth-logout'), {'refresh': str(refresh)}, format='json')
        self.assertEqual(resp.status_code, 200)

        self.client.force_authenticate(user=None)
        resp = self.client.post(reverse('token_refresh'), {'refresh': str(refresh)}, format='json')
        self.assertEqual(resp.status_code, 401)

    def test_logout_rejects_token_of_another_user(self):
        other = User.objects.create_user(username='other_jwt', email='o@shieldnet.app', password='Other-Passphrase-2026!')
        foreign_refresh = RefreshToken.for_user(other)
        self.client.force_authenticate(user=self.user)

        resp = self.client.post(reverse('auth-logout'), {'refresh': str(foreign_refresh)}, format='json')
        self.assertEqual(resp.status_code, 400)
        self.assertFalse(BlacklistedToken.objects.filter(token__jti=foreign_refresh['jti']).exists())

    def test_logout_error_does_not_leak_internal_details(self):
        self.client.force_authenticate(user=self.user)
        resp = self.client.post(reverse('auth-logout'), {'refresh': 'not-a-jwt'}, format='json')
        self.assertEqual(resp.status_code, 400)
        self.assertNotIn('Token', resp.json()['detail'])
