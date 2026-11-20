"""
Tests unitaires de l'optimisation ETag (D) et de la Double Authentification 2FA TOTP (B).
"""
import hashlib
import json
import time
from django.conf import settings
from django.contrib.auth.models import User
from django.test import TestCase, Client, override_settings
from django.urls import reverse
from rest_framework import status

from shield_api.models import BlacklistedNumber, UserProfile
from shield_api.totp import (
    generate_totp_secret,
    calculate_totp_code,
    verify_totp_code,
    generate_backup_codes,
    verify_and_consume_backup_code,
)


class ETagSyncTests(TestCase):
    """Validation de la synchronisation différentielle et des codes HTTP 304 (RFC 7232)."""

    def setUp(self):
        self.client = Client()
        self.api_key = getattr(settings, 'API_KEY', 'test_key_valide')
        self.auth_headers = {'HTTP_X_API_KEY': self.api_key}
        self.salt = "test_salt_telecom_2026"
        self.number = BlacklistedNumber.objects.create(
            phone_hash=hashlib.sha256(b"+15145550100").hexdigest(),
            category='FRAUD',
            risk_score=85,
            is_blocked=True,
            is_whitelisted=False,
            reports_count=5,
        )

    def test_classic_blacklist_etag_and_304(self):
        """Vérifie que /api/v1/blacklist/ renvoie un ETag et 304 quand If-None-Match correspond."""
        response = self.client.get('/api/v1/blacklist/', **self.auth_headers)
        self.assertEqual(response.status_code, 200)
        etag = response.headers.get('ETag')
        self.assertIsNotNone(etag)
        self.assertTrue(etag.startswith('"'))

        # Requête conditionnelle avec If-None-Match
        response_304 = self.client.get('/api/v1/blacklist/', HTTP_IF_NONE_MATCH=etag, **self.auth_headers)
        self.assertEqual(response_304.status_code, 304)
        self.assertEqual(response_304.headers.get('ETag'), etag)

    def test_delta_sync_etag_and_304(self):
        """Vérifie le fonctionnement d'ETag en mode delta sync ?since=..."""
        response = self.client.get('/api/v1/blacklist/?since=2026-01-01T00:00:00Z', **self.auth_headers)
        self.assertEqual(response.status_code, 200)
        etag = response.headers.get('ETag')
        self.assertIsNotNone(etag)

        # Nouvelle requête avec If-None-Match
        response_304 = self.client.get('/api/v1/blacklist/?since=2026-01-01T00:00:00Z', HTTP_IF_NONE_MATCH=etag, **self.auth_headers)
        self.assertEqual(response_304.status_code, 304)

    def test_bloom_filter_etag_and_304(self):
        """Vérifie que le téléchargement du filtre de Bloom supporte ETag et 304."""
        response = self.client.get('/api/v1/sync/bloom/')
        self.assertEqual(response.status_code, 200)
        etag = response.headers.get('ETag')
        self.assertIsNotNone(etag)

        response_304 = self.client.get('/api/v1/sync/bloom/', HTTP_IF_NONE_MATCH=etag)
        self.assertEqual(response_304.status_code, 304)


class AdminTwoFactorTests(TestCase):
    """Validation du protocole TOTP RFC 6238 et des contrôles d'accès administratifs."""

    def setUp(self):
        self.client = Client()
        self.admin_user = User.objects.create_superuser(
            username='soc_commander',
            email='soc@shieldnet.app',
            password='ValidComplexPassword123!',
        )
        self.profile = self.admin_user.profile
        self.secret = generate_totp_secret()
        self.plain_codes, self.hashed_codes = generate_backup_codes(count=8)

    def test_totp_generation_and_verification(self):
        """Valide le calcul et la vérification temps-réel du code TOTP."""
        code = calculate_totp_code(self.secret)
        self.assertEqual(len(code), 6)
        self.assertTrue(code.isdigit())
        self.assertTrue(verify_totp_code(self.secret, code))
        self.assertFalse(verify_totp_code(self.secret, "000000" if code != "000000" else "111111"))

    def test_backup_codes_single_use(self):
        """Valide que les codes de secours sont à usage unique et consommés immédiatement."""
        first_code = self.plain_codes[0]
        is_valid, remaining = verify_and_consume_backup_code(first_code, self.hashed_codes)
        self.assertTrue(is_valid)
        self.assertEqual(len(remaining), 7)

        # Rejeu du même code : doit être formellement rejeté
        is_valid_again, _ = verify_and_consume_backup_code(first_code, remaining)
        self.assertFalse(is_valid_again)

    def test_admin_2fa_middleware_interception(self):
        """Vérifie que l'accès admin est bloqué tant que le 2FA n'a pas été validé."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.client.login(username='soc_commander', password='ValidComplexPassword123!')

        # Requête vers l'accueil admin -> Redirection vers /2fa/verify/
        response = self.client.get('/shield-ops-gateway/')
        self.assertEqual(response.status_code, 302)
        self.assertIn('/shield-ops-gateway/2fa/verify/', response.url)

    def test_admin_2fa_verify_success(self):
        """Vérifie la validation réussie du formulaire 2FA."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.client.login(username='soc_commander', password='ValidComplexPassword123!')

        valid_code = calculate_totp_code(self.secret)
        response = self.client.post('/shield-ops-gateway/2fa/verify/', {'otp_code': valid_code})
        self.assertEqual(response.status_code, 302)

        # Accès admin maintenant autorisé
        admin_response = self.client.get('/shield-ops-gateway/')
        self.assertEqual(admin_response.status_code, 200)

    def test_admin_2fa_open_redirect_neutralized(self):
        """Valide la neutralisation stricte des attaques Open Redirect (CWE-601)."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.client.login(username='soc_commander', password='ValidComplexPassword123!')

        valid_code = calculate_totp_code(self.secret)
        # Tentative d'injection d'une URL externe malveillante via next
        response = self.client.post(
            '/shield-ops-gateway/2fa/verify/?next=https://malicious-phishing.com/steal',
            {'otp_code': valid_code},
        )
        self.assertEqual(response.status_code, 302)
        # Ne doit JAMAIS rediriger vers le domaine externe
        self.assertNotIn('malicious-phishing.com', response.url)
        self.assertEqual(response.url, '/shield-ops-gateway/')

    def test_admin_2fa_protocol_relative_redirect_neutralized(self):
        """Valide le rejet des redirections protocol-relative '//evil.com' (CWE-601)."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.client.login(username='soc_commander', password='ValidComplexPassword123!')

        valid_code = calculate_totp_code(self.secret)
        response = self.client.post(
            '/shield-ops-gateway/2fa/verify/?next=//evil.com/phishing',
            {'otp_code': valid_code},
        )
        self.assertEqual(response.status_code, 302)
        self.assertNotIn('evil.com', response.url)
        self.assertEqual(response.url, '/shield-ops-gateway/')

    def test_admin_2fa_valid_internal_redirect_preserved(self):
        """Valide qu'une URL interne légitime est préservée après vérification 2FA."""
        self.profile.enable_two_factor(self.secret, self.hashed_codes)
        self.client.login(username='soc_commander', password='ValidComplexPassword123!')

        valid_code = calculate_totp_code(self.secret)
        internal_url = '/shield-ops-gateway/shield_api/blacklistednumber/'
        response = self.client.post(
            f'/shield-ops-gateway/2fa/verify/?next={internal_url}',
            {'otp_code': valid_code, 'next': internal_url},
        )
        self.assertEqual(response.status_code, 302)
        self.assertEqual(response.url, internal_url)
