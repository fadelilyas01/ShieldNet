"""
Tests Unitaires d'Ingénierie Entreprise & Résilience Télécom
Vérifie la sonde de santé K8s/Railway (/api/v1/healthz/), la purge légale Loi 25
et le respect des en-têtes RFC 6585 sur le Rate Limiting.
"""

from datetime import timedelta
from unittest.mock import MagicMock
from django.core.management import call_command
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient
from rest_framework.exceptions import Throttled
from shield_api.models import AuditLog, AuditLogAction
from shield_api.exceptions import shieldnet_exception_handler


class EnterpriseResilienceTestCase(TestCase):
    def setUp(self):
        self.client = APIClient()

    def test_health_and_healthz_endpoints(self):
        """Les sondes /api/v1/health/ et /api/v1/healthz/ doivent renvoyer un statut enrichi 200 OK."""
        for endpoint in ['/api/v1/health/', '/api/v1/healthz/']:
            resp = self.client.get(endpoint)
            self.assertEqual(resp.status_code, 200, f"Échec sur {endpoint}")
            data = resp.json()
            self.assertEqual(data['status'], 'healthy')
            self.assertIn('components', data)
            self.assertIn('database', data['components'])
            self.assertIn('latency_ms', data['components']['database'])
            self.assertIn('circuit_breaker', data['components'])
            self.assertIn('sentry', data['components'])

    def test_purge_expired_records_dry_run(self):
        """La commande de purge en mode dry-run ne doit supprimer aucune donnée."""
        from io import StringIO
        out = StringIO()
        call_command('purge_expired_records', days=30, dry_run=True, stdout=out)
        output = out.getvalue()
        self.assertIn("SIMULATION DRY-RUN", output)

    def test_purge_expired_records_execution(self):
        """La purge doit détruire les enregistrements plus vieux que 30 jours et tracer l'acte d'audit."""
        # Créer un enregistrement expiré artificiellement
        old_log = AuditLog.objects.create(
            action=AuditLogAction.APPROVE_BLOCK,
            details="Vieux log archivé",
            target_hash="1111222233334444555566667777888899990000aaaabbbbccccddddeeeeffff",
            source="TEST"
        )
        AuditLog.objects.filter(id=old_log.id).update(
            created_at=timezone.now() - timedelta(days=45)
        )

        from io import StringIO
        out = StringIO()
        call_command('purge_expired_records', days=30, stdout=out)
        output = out.getvalue()
        self.assertIn("SUCCÈS", output)

        # L'ancien log doit avoir été détruit
        self.assertFalse(AuditLog.objects.filter(id=old_log.id).exists())

        # Un enregistrement d'audit PURGE_DATABASE doit être présent
        purge_audit = AuditLog.objects.filter(action=AuditLogAction.PURGE_DATABASE).first()
        self.assertIsNotNone(purge_audit)
        self.assertIn("Loi 25", purge_audit.details)

    def test_rfc6585_rate_limit_headers_on_throttled(self):
        """Le gestionnaire d'exception doit enrichir l'erreur 429 avec Retry-After et X-RateLimit-Remaining."""
        throttled_exc = Throttled(wait=45)
        mock_request = MagicMock()
        mock_request.path = '/api/v1/check/'
        context = {'request': mock_request}

        response = shieldnet_exception_handler(throttled_exc, context)
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response.get('Retry-After'), '45')
        self.assertEqual(response.get('X-RateLimit-Remaining'), '0')
        self.assertIsNotNone(response.get('X-RateLimit-Reset'))

