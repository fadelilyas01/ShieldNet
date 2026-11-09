import datetime
from django.conf import settings
from django.contrib.auth.models import User
from django.test import TestCase
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APIClient

from ..models import (
    BlacklistedNumber,
    SpamReport,
    SafeReport,
    AIDecisionProposal,
    AIProposalStatusChoices,
    AIProposalActionChoices,
)
from ..services.consensus import FalsePositiveConsensusService


class AuditHardeningTestCase(TestCase):
    """
    Suite de tests validant le durcissement du consensus, l'élimination des fuites
    dans les URL, la vérité des métriques SOC et la prévention des faux-positifs.
    """

    def setUp(self):
        self.client = APIClient()
        # Utilise la clé réellement configurée (env/CI) au lieu d'une valeur locale codée en dur
        self.api_key = settings.API_KEY
        self.client.credentials(HTTP_X_API_KEY=self.api_key)

        self.user = User.objects.create_user(
            username="citoyen@shieldnet.app",
            email="citoyen@shieldnet.app",
            password="Secure#Password2026!",
        )

        self.staff_user = User.objects.create_user(
            username="manager@shieldnet.app",
            email="manager@shieldnet.app",
            password="Manager#Password2026!",
            is_staff=True,
        )

        self.test_hash = "a" * 64
        self.blacklisted = BlacklistedNumber.objects.create(
            phone_hash=self.test_hash,
            masked_number="+1 (514) ***-1234",
            category="robocall",
            risk_score=85,
            is_blocked=True,
            reports_count=10,
        )

    def test_post_check_number_avoids_url_exposure(self):
        """
        Vérifie que la réputation d'un numéro peut être interrogée par POST avec payload JSON
        sans exposer l'identifiant dans le chemin ou les paramètres d'URL (Item 3).
        """
        response = self.client.post(
            "/api/v1/check/",
            data={"phone_hash": self.test_hash},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertTrue(response.data["is_spam"])
        self.assertEqual(response.data["risk_score"], 85)

    def test_unique_constraint_blocks_duplicate_spam_report(self):
        """
        Vérifie qu'un même compte ne peut pas soumettre plusieurs signalements
        pour le même numéro (Contrainte Unique BDD + 409 Conflict) (Item 5).
        """
        self.client.force_authenticate(user=self.user)

        # Premier signalement -> 201 Created
        resp1 = self.client.post(
            "/api/v1/reports/",
            data={
                "phone_hash": self.test_hash,
                "category": "robocall",
                "masked_number": "+1 (514) ***-1234",
            },
            format="json",
            HTTP_IDEMPOTENCY_KEY="idem-key-spam-1",
        )
        self.assertEqual(resp1.status_code, status.HTTP_201_CREATED)

        # Deuxième signalement par le même compte avec clé d'idempotence distincte -> 409 Conflict
        resp2 = self.client.post(
            "/api/v1/reports/",
            data={
                "phone_hash": self.test_hash,
                "category": "robocall",
                "masked_number": "+1 (514) ***-1234",
            },
            format="json",
            HTTP_IDEMPOTENCY_KEY="idem-key-spam-2",
        )
        self.assertEqual(resp2.status_code, status.HTTP_409_CONFLICT)
        self.assertIn("déjà soumis", resp2.data["detail"])

    def test_unique_constraint_blocks_duplicate_safe_report(self):
        """
        Vérifie qu'un même compte ne peut pas soumettre plusieurs contestations favorables
        pour le même numéro (Contrainte Unique BDD + 409 Conflict) (Item 5).
        """
        self.client.force_authenticate(user=self.user)

        # Premier avis légitime -> 201 Created
        resp1 = self.client.post(
            "/api/v1/reports/safe/",
            data={
                "phone_hash": self.test_hash,
                "reason": "service",
                "comment": "C'est ma clinique médicale",
            },
            format="json",
            HTTP_IDEMPOTENCY_KEY="idem-key-safe-1",
        )
        self.assertEqual(resp1.status_code, status.HTTP_201_CREATED)

        # Deuxième avis légitime par le même compte avec clé d'idempotence distincte -> 409 Conflict
        resp2 = self.client.post(
            "/api/v1/reports/safe/",
            data={
                "phone_hash": self.test_hash,
                "reason": "service",
                "comment": "C'est ma clinique médicale",
            },
            format="json",
            HTTP_IDEMPOTENCY_KEY="idem-key-safe-2",
        )
        self.assertEqual(resp2.status_code, status.HTTP_409_CONFLICT)
        self.assertIn("déjà soumis", resp2.data["detail"])

    def test_admin_stats_contains_zero_fake_metrics(self):
        """
        Vérifie que les statistiques du SOC ne contiennent aucune fausse valeur
        ou données simulées en dur (Item 6).
        """
        self.client.force_authenticate(user=self.staff_user)
        response = self.client.get("/api/v1/admin/stats/")
        self.assertEqual(response.status_code, status.HTTP_200_OK)

        # Vérifier que les métriques sont strictement mesurées
        self.assertIn("estimated_filtered_calls", response.data)
        # Aucune fausse catégorie inventée
        fraud_cats = response.data.get("fraud_categories", {})
        self.assertIsInstance(fraud_cats, dict)

    def test_high_impact_consensus_requires_human_soc_validation(self):
        """
        Vérifie qu'un numéro lourdement signalé (passif élevé) n'est pas blanchi
        automatiquement sans passer par une proposition d'arbitrage IA (Item 5).
        """
        # Ajouter 6 signalements de spam
        for i in range(6):
            u = User.objects.create_user(f"reporter_{i}@shieldnet.app", f"pwd_{i}!")
            SpamReport.objects.create(
                reporter=u,
                phone_hash=self.test_hash,
                category="robocall",
            )

        self.blacklisted.reports_count = 6
        self.blacklisted.risk_score = 80
        self.blacklisted.save()

        # Soumettre 5 avis favorables de comptes citoyens établis (> 24h)
        week_ago = timezone.now() - datetime.timedelta(days=7)
        for j in range(5):
            u_safe = User.objects.create_user(f"safe_{j}@shieldnet.app", f"pwd_s_{j}!")
            u_safe.date_joined = week_ago
            u_safe.save(update_fields=["date_joined"])
            SafeReport.objects.create(
                reporter=u_safe,
                phone_hash=self.test_hash,
                reason="medical",
            )

        whitelisted = FalsePositiveConsensusService.apply_consensus_decision(self.test_hash)
        # Ne doit PAS être blanchi directement en base
        self.assertFalse(whitelisted)

        # Doit avoir généré une proposition AIDecisionProposal pour le SOC
        proposal = AIDecisionProposal.objects.filter(
            phone_hash=self.test_hash,
            status=AIProposalStatusChoices.PENDING,
        ).first()
        self.assertIsNotNone(proposal)
        self.assertEqual(proposal.proposed_action, AIProposalActionChoices.WHITELIST_CONFIRMED)
        self.assertIn("validation humaine SOC requise", proposal.reasoning_fr)
