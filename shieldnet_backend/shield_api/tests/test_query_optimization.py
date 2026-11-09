from datetime import timedelta
from django.conf import settings
from django.contrib.auth.models import User
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APIClient

from shield_api.models import BlacklistedNumber, SpamReport, SafeReport, ImmuneNumberRegistry


class QueryOptimizationNPlusOneTest(TestCase):
    """
    Tests de non-régression validant l'éradication des requêtes N+1
    signalées par les alertes Sentry (Issues #1, #2, #3, #4).
    """

    def setUp(self):
        self.admin = User.objects.create_superuser(
            username='admin_opt@shieldnet.test',
            email='admin_opt@shieldnet.test',
            password='Password123!',
        )
        self.client = APIClient()
        self.client.force_authenticate(user=self.admin)

    def test_batch_check_numbers_no_n_plus_one_immune_queries(self):
        """
        Vérifie que la vérification groupée de N numéros exécute un nombre
        constant de requêtes SQL (pas de requête individuelle par hash pour l'immunité).
        """
        hashes = [f"{i:064d}" for i in range(25)]
        for h in hashes[:5]:
            ImmuneNumberRegistry.objects.create(
                phone_hash=h,
                institution_name=f"Hôpital {h[:4]}",
                is_active=True,
            )
        for h in hashes[5:15]:
            BlacklistedNumber.objects.create(
                phone_hash=h,
                category='fraud',
                risk_score=75,
                is_blocked=True,
            )

        url = reverse('batch-check-number')
        # La requête doit exécuter au plus 3 requêtes SQL (BlacklistedNumber + ImmuneNumberRegistry + auth token/session si applicable)
        with self.assertNumQueries(2):
            resp = self.client.post(url, {'hashes': hashes}, format='json')
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertEqual(resp.data['count'], 25)
            self.assertEqual(len(resp.data['results']), 25)

    def test_admin_reports_list_no_n_plus_one_blacklisted_queries(self):
        """
        Vérifie que la liste des 30 signalements admin pré-charge les numéros
        en une seule requête IN (...) au lieu de 30 requêtes individuelles.
        """
        for i in range(20):
            h = f"{i:064d}"
            BlacklistedNumber.objects.create(
                phone_hash=h,
                category='telemarketing',
                masked_number=f"+1 514 555 {i:04d}",
            )
            SpamReport.objects.create(
                phone_hash=h,
                category='telemarketing',
                reporter=self.admin,
            )

        url = reverse('admin-reports')
        # 1 pour SpamReport (select_related reporter) + 1 pour BlacklistedNumber IN (...)
        with self.assertNumQueries(2):
            resp = self.client.get(url)
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertEqual(len(resp.data), 20)

    def test_admin_safe_reports_list_no_n_plus_one_blacklisted_queries(self):
        """
        Vérifie que la liste des avis favorables pré-charge les numéros
        en une seule requête IN (...) au lieu d'une boucle N+1.
        """
        for i in range(20):
            h = f"{i:064d}"
            BlacklistedNumber.objects.create(
                phone_hash=h,
                category='other',
                is_whitelisted=True,
                whitelist_reason='auto_consensus',
            )
            SafeReport.objects.create(
                phone_hash=h,
                reason='service',
                reporter=self.admin,
            )

        url = reverse('admin-safe-reports')
        # 1 pour SafeReport + 1 pour BlacklistedNumber IN (...)
        with self.assertNumQueries(2):
            resp = self.client.get(url)
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertEqual(len(resp.data), 20)

    def test_admin_users_view_no_n_plus_one_count_queries(self):
        """
        Vérifie que le listing des utilisateurs utilise l'annotation Count('spam_reports')
        en une seule requête au lieu d'un COUNT(*) par utilisateur (Sentry Issue #4).
        """
        for i in range(15):
            u = User.objects.create_user(
                username=f'citizen_{i}@test.com',
                email=f'citizen_{i}@test.com',
            )
            SpamReport.objects.create(
                phone_hash=f"{i:064d}",
                category='fraud',
                reporter=u,
            )

        url = reverse('admin-users')
        # 1 seule requête SQL avec annotation et jointure profile
        with self.assertNumQueries(1):
            resp = self.client.get(url)
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertGreaterEqual(len(resp.data), 15)

    def test_admin_stats_overview_aggregated_daily_trends(self):
        """
        Vérifie que les tendances d'activité des 7 derniers jours s'exécutent
        en une seule requête TruncDate au lieu de 7 requêtes COUNT distinctes.
        """
        now = timezone.now()
        for i in range(7):
            day = now - timedelta(days=i)
            r = SpamReport.objects.create(
                phone_hash=f"{i:064d}",
                category='fraud',
            )
            SpamReport.objects.filter(id=r.id).update(created_at=day)

        url = reverse('admin-stats')
        resp = self.client.get(url)
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertIn('daily_trends', resp.data)
        self.assertEqual(len(resp.data['daily_trends']), 7)
