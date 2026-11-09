import json
from django.test import TestCase, Client
from django.contrib.auth import get_user_model
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework import status

from shield_api.models import (
    ImmuneNumberRegistry,
    AIDecisionProposal,
    AIProposalActionChoices,
    AIProposalStatusChoices,
    AIRiskLevelChoices,
    BlacklistedNumber,
    SpamReport,
    AuditLog,
    AuditLogAction,
)
from shield_api.services import (
    ImmunityService,
    SnowshoeingClusterDetector,
    AIArbitrageProposalEngine,
    hash_phone_number,
    mask_phone_number,
)

User = get_user_model()


class ImmunityServiceTestCase(TestCase):
    """
    Vérification du registre d'immunité institutionnelle vitale (Anti-Faux Positifs).
    Garantit qu'aucun service d'urgence, hôpital ou ligne de crise ne soit bloqué par erreur.
    """

    def setUp(self):
        ImmunityService.seed_default_institutions()
        self.user = User.objects.create_user(
            username="citizen_user",
            password="StrongPassword2026!",
        )

    def test_vital_institutions_are_immune(self):
        """Les services d'urgence et lignes de crise vitales doivent être reconnus comme immunisés."""
        # Info-Santé 811
        p_hash_811 = hash_phone_number("+1 811")
        is_immune, inst_name = ImmunityService.is_immune(p_hash_811)
        self.assertTrue(is_immune)
        self.assertIn("Info-Santé", inst_name)

        # Ligne de crise du suicide 988
        p_hash_988 = hash_phone_number("+1 988")
        is_immune, inst_name = ImmunityService.is_immune(p_hash_988)
        self.assertTrue(is_immune)
        self.assertIn("988", inst_name)

        # Numéro ordinaire non immunisé
        unknown_hash = hash_phone_number("+1 514 999 8877")
        is_immune, inst_name = ImmunityService.is_immune(unknown_hash)
        self.assertFalse(is_immune)
        self.assertEqual(inst_name, "")

    def test_custom_institution_registration(self):
        """L'enregistrement d'une nouvelle institution vitale doit l'immuniser immédiatement."""
        raw_number = "+1 514 340 8222"
        inst = ImmunityService.register_institution(
            raw_number=raw_number,
            institution_name="Hôpital Général Juif",
            category="health",
            notes="Centre hospitalier de référence",
        )
        self.assertIsNotNone(inst)

        p_hash = hash_phone_number(raw_number)
        is_immune, retrieved_name = ImmunityService.is_immune(p_hash)
        self.assertTrue(is_immune)
        self.assertEqual(retrieved_name, "Hôpital Général Juif")

    def test_api_check_immune_number_returns_zero_risk_and_allow(self):
        """
        Un appel API de vérification sur un numéro immunisé doit impérativement retourner
        risk_score: 0, is_spam: False, is_immune: True, action_recommendation: ALLOW.
        """
        client = APIClient()
        client.force_authenticate(user=self.user)
        raw_number = "+1 988"
        p_hash = hash_phone_number(raw_number)

        url = reverse('check-number', kwargs={'phone_hash': p_hash})
        response = client.get(f"{url}?raw_number={raw_number}")

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        data = response.json()
        self.assertEqual(data['risk_score'], 0)
        self.assertFalse(data['is_spam'])
        self.assertTrue(data['is_immune'])
        self.assertEqual(data['action_recommendation'], 'ALLOW')
        self.assertEqual(data['reputation_status'], 'confirmed_safe')


class SnowshoeingClusterDetectorTestCase(TestCase):
    """
    Vérification de la détection de dispersion par blocs contigus (Snowshoeing / Anti-Faux Négatifs).
    """

    def test_no_snowshoeing_on_clean_block(self):
        """Un bloc contigu sans numéros malveillants ne doit pas déclencher d'alerte."""
        raw_number = "+1 514 800 1234"
        result = SnowshoeingClusterDetector.evaluate_cluster(raw_number=raw_number)
        self.assertFalse(result['is_snowshoeing'])
        self.assertEqual(result['active_cluster_count'], 0)

    def test_snowshoeing_detected_when_cluster_has_multiple_offenders(self):
        """
        Si 2 numéros ou plus d'une même tranche /24 (ex: +1 514 777 88xx) sont déjà bloqués,
        tout appel émanant d'un autre numéro de la même tranche doit activer l'alerte Snowshoeing.
        """
        # Création de 2 numéros malveillants dans le bloc +1 514 777 88xx
        num1 = "+1 514 777 8810"
        num2 = "+1 514 777 8825"
        BlacklistedNumber.objects.create(
            phone_hash=hash_phone_number(num1),
            masked_number="+1 514 777 88**",
            category="fraud",
            risk_score=95,
            is_blocked=True,
            is_whitelisted=False,
        )
        BlacklistedNumber.objects.create(
            phone_hash=hash_phone_number(num2),
            masked_number="+1 514 777 88**",
            category="robocall",
            risk_score=90,
            is_blocked=True,
            is_whitelisted=False,
        )

        # Évaluation d'un 3ème numéro du même bloc /24
        target_number = "+1 514 777 8899"
        result = SnowshoeingClusterDetector.evaluate_cluster(raw_number=target_number)

        self.assertTrue(result['is_snowshoeing'])
        self.assertGreaterEqual(result['active_cluster_count'], 2)
        self.assertIn("+1 514 777 88", result['cluster_prefix'])
        self.assertIn("Snowshoeing", result['description'])


class AIArbitrageProposalEngineTestCase(TestCase):
    """
    Vérification du moteur d'arbitrage IA assisté par validation humaine (Human-in-the-Loop).
    L'IA ne prend pas de décision autonome destructrice : elle soumet une proposition
    argumentée en base de données et attend la validation souveraine de l'opérateur SOC.
    """

    def setUp(self):
        self.operator = User.objects.create_superuser(
            username="soc_lead",
            email="soc@shieldnet.local",
            password="SecurePassword2026!",
        )

    def test_analyze_and_propose_creates_pending_proposal(self):
        """L'analyse d'un numéro usurpé ou non attribué génère une proposition PENDING."""
        raw_number = "+1 514 911 1234"  # Central N11 invalide
        p_hash = hash_phone_number(raw_number)

        proposal = AIArbitrageProposalEngine.analyze_and_propose(
            phone_hash=p_hash,
            raw_number=raw_number,
        )

        self.assertIsNotNone(proposal)
        self.assertEqual(proposal.status, AIProposalStatusChoices.PENDING)
        self.assertEqual(proposal.proposed_action, AIProposalActionChoices.BLOCK_PERMANENT)
        self.assertEqual(proposal.risk_level, AIRiskLevelChoices.RED)
        self.assertIn("usurpation", proposal.reasoning_fr.lower())

    def test_apply_human_approval_executes_action_and_logs_audit(self):
        """L'approbation humaine applique l'action en base et consigne l'audit immuable."""
        raw_number = "+1 514 888 5678"
        p_hash = hash_phone_number(raw_number)

        proposal = AIDecisionProposal.objects.create(
            phone_hash=p_hash,
            masked_number="+1 514 888 5***",
            proposed_action=AIProposalActionChoices.BLOCK_PERMANENT,
            risk_level=AIRiskLevelChoices.RED,
            confidence_score=0.95,
            reasoning_fr="Robocall massif détecté sur plage non attribuée.",
            status=AIProposalStatusChoices.PENDING,
        )

        success = AIArbitrageProposalEngine.apply_human_approval(
            proposal_id=proposal.id,
            user=self.operator,
            notes="Validé par analyste SOC suite à vérification télécom.",
        )

        self.assertTrue(success)
        proposal.refresh_from_db()
        self.assertEqual(proposal.status, AIProposalStatusChoices.APPROVED)
        self.assertEqual(proposal.reviewed_by, self.operator)

        # Vérification de l'inscription au blacklist
        blacklisted = BlacklistedNumber.objects.filter(phone_hash=p_hash, is_blocked=True).exists()
        self.assertTrue(blacklisted)

        # Vérification du journal d'audit
        audit = AuditLog.objects.filter(action=AuditLogAction.AI_PROPOSAL_APPROVED).first()
        self.assertIsNotNone(audit)
        self.assertEqual(audit.user, self.operator)

    def test_apply_human_rejection_cancels_proposal_without_blacklisting(self):
        """Le rejet de la recommandation IA par l'humain annule l'action sans blacklister."""
        raw_number = "+1 514 888 9999"
        p_hash = hash_phone_number(raw_number)

        proposal = AIDecisionProposal.objects.create(
            phone_hash=p_hash,
            masked_number="+1 514 888 9***",
            proposed_action=AIProposalActionChoices.BLOCK_PERMANENT,
            risk_level=AIRiskLevelChoices.YELLOW,
            confidence_score=0.65,
            reasoning_fr="Suspicion de démarchage non confirmée.",
            status=AIProposalStatusChoices.PENDING,
        )

        success = AIArbitrageProposalEngine.apply_human_rejection(
            proposal_id=proposal.id,
            user=self.operator,
            notes="Faux positif confirmé après contre-enquête.",
        )

        self.assertTrue(success)
        proposal.refresh_from_db()
        self.assertEqual(proposal.status, AIProposalStatusChoices.REJECTED)
        self.assertEqual(proposal.reviewed_by, self.operator)

        # Le numéro ne doit PAS être blacklisté
        blacklisted = BlacklistedNumber.objects.filter(phone_hash=p_hash).exists()
        self.assertFalse(blacklisted)

        # Journal d'audit
        audit = AuditLog.objects.filter(action=AuditLogAction.AI_PROPOSAL_REJECTED).first()
        self.assertIsNotNone(audit)

    def test_admin_ai_proposal_action_endpoint(self):
        """Test de l'endpoint POST d'action humaine depuis la console SOC."""
        raw_number = "+1 514 222 3344"
        p_hash = hash_phone_number(raw_number)

        proposal = AIDecisionProposal.objects.create(
            phone_hash=p_hash,
            proposed_action=AIProposalActionChoices.BLOCK_PERMANENT,
            risk_level=AIRiskLevelChoices.RED,
            confidence_score=0.91,
            reasoning_fr="Usurpation d'identité institutionnelle.",
            status=AIProposalStatusChoices.PENDING,
        )

        url = reverse('admin-ai-proposal-action', kwargs={'proposal_id': proposal.id})

        # Sans authentification -> Rejet (302 vers login admin)
        anon_client = Client()
        res_anon = anon_client.post(url, {'action': 'approve'}, content_type='application/json')
        self.assertEqual(res_anon.status_code, status.HTTP_302_FOUND)

        # Authentifié en tant qu'opérateur SOC
        auth_client = Client()
        auth_client.force_login(self.operator)
        res_auth = auth_client.post(url, {'action': 'approve'}, content_type='application/json')
        self.assertEqual(res_auth.status_code, status.HTTP_200_OK)
        data = res_auth.json()
        self.assertTrue(data['success'])
        self.assertEqual(data['action'], 'approve')

        proposal.refresh_from_db()
        self.assertEqual(proposal.status, AIProposalStatusChoices.APPROVED)

    def test_admin_ai_proposals_rest_api_list_and_action(self):
        """Test de l'endpoint REST API /api/v1/admin/ai-proposals/ (GET et POST approve/reject)."""
        raw_number = "+1 514 111 2233"
        p_hash = hash_phone_number(raw_number)

        proposal = AIDecisionProposal.objects.create(
            phone_hash=p_hash,
            masked_number=mask_phone_number(raw_number),
            proposed_action=AIProposalActionChoices.BLOCK_PERMANENT,
            risk_level=AIRiskLevelChoices.RED,
            confidence_score=0.95,
            reasoning_fr="Campagne de phishing bancaire automatisée.",
            status=AIProposalStatusChoices.PENDING,
        )

        api_client = APIClient()
        url = reverse('admin-ai-proposals')

        # 1. Non authentifié -> 401
        res_unauth = api_client.get(url)
        self.assertEqual(res_unauth.status_code, status.HTTP_401_UNAUTHORIZED)

        # 2. Authentifié -> 200 et liste des propositions
        api_client.force_authenticate(user=self.operator)
        res_get = api_client.get(url)
        self.assertEqual(res_get.status_code, status.HTTP_200_OK)
        data = res_get.json()
        self.assertGreaterEqual(data['count'], 1)
        found = any(p['id'] == str(proposal.id) for p in data['proposals'])
        self.assertTrue(found)

        # 3. POST avec action invalide -> 400
        res_bad = api_client.post(url, {'proposal_id': str(proposal.id), 'action': 'invalid'})
        self.assertEqual(res_bad.status_code, status.HTTP_400_BAD_REQUEST)

        # 4. POST approve -> 200
        res_approve = api_client.post(url, {
            'proposal_id': str(proposal.id),
            'action': 'approve',
            'notes': 'Validé par analyste SOC mobile',
        })
        self.assertEqual(res_approve.status_code, status.HTTP_200_OK)
        self.assertTrue(res_approve.json()['success'])

        proposal.refresh_from_db()
        self.assertEqual(proposal.status, AIProposalStatusChoices.APPROVED)
        self.assertTrue(BlacklistedNumber.objects.filter(phone_hash=p_hash, is_blocked=True).exists())

    def test_bloom_filter_download_both_url_aliases(self):
        """Vérifie que les deux routes /api/v1/sync/bloom/ et /api/v1/sync/bloom-filter/ fonctionnent."""
        api_client = APIClient()
        url_bloom = reverse('sync-bloom')
        url_bloom_filter = reverse('sync-bloom-filter')

        res1 = api_client.get(url_bloom)
        self.assertEqual(res1.status_code, status.HTTP_200_OK)
        self.assertIn('bit_array_base64', res1.json())

        res2 = api_client.get(url_bloom_filter)
        self.assertEqual(res2.status_code, status.HTTP_200_OK)
        self.assertIn('bit_array_base64', res2.json())


class CryptoAndSnowshoeingHardeningTestCase(TestCase):
    """
    Validation du durcissement fail-secure (CWE-754 / Loi 25) :
    - Gestion robuste des valeurs nulles/invalides
    - Formatage NANP préservant les tranches pour la détection snowshoeing
    """

    def test_hash_phone_number_null_safety(self):
        """hash_phone_number ne doit jamais lever d'exception sur None ou types inattendus."""
        self.assertEqual(hash_phone_number(None), "")
        self.assertEqual(hash_phone_number(""), "")
        self.assertEqual(hash_phone_number("   "), "")
        self.assertEqual(hash_phone_number(12345), "")

    def test_mask_phone_number_null_safety_and_formatting(self):
        """mask_phone_number doit masquer de manière conforme et fail-secure."""
        self.assertEqual(mask_phone_number(None), "***")
        self.assertEqual(mask_phone_number(""), "***")
        self.assertEqual(mask_phone_number(12345), "***")
        # Formatage NANP avec préservation de tranche
        masked = mask_phone_number("+1 514 777 8810")
        self.assertEqual(masked, "+1 514 777 88**")

    def test_snowshoeing_finds_dynamically_masked_numbers(self):
        """Vérifie que SnowshoeingClusterDetector détecte les numéros masqués par mask_phone_number."""
        raw1 = "+1 514 999 1111"
        raw2 = "+1 514 999 1122"
        target = "+1 514 999 1133"

        BlacklistedNumber.objects.create(
            phone_hash=hash_phone_number(raw1),
            masked_number=mask_phone_number(raw1),
            category="fraud",
            risk_score=95,
            is_blocked=True,
            is_whitelisted=False,
        )
        BlacklistedNumber.objects.create(
            phone_hash=hash_phone_number(raw2),
            masked_number=mask_phone_number(raw2),
            category="robocall",
            risk_score=90,
            is_blocked=True,
            is_whitelisted=False,
        )

        res = SnowshoeingClusterDetector.evaluate_cluster(target)
        self.assertTrue(res['is_snowshoeing'])
        self.assertEqual(res['active_cluster_count'], 2)


class TriageAndCacheSynchronizationTestCase(TestCase):
    """
    Validation de la synchronisation entre triage opérateur, arbitrage IA et cache mémoire.
    """

    def setUp(self):
        self.operator = User.objects.create_superuser(
            username="triage_lead",
            email="triage@shieldnet.app",
            password="SecurePassword2026!",
        )
        self.client = Client()
        self.client.force_login(self.operator)

    def test_triage_escalate_block_syncs_ai_proposal(self):
        """L'escalade en blocage dans le triage doit automatiquement approuver la proposition IA."""
        phone = "+1 514 333 4455"
        p_hash = hash_phone_number(phone)
        report = SpamReport.objects.create(
            phone_hash=p_hash,
            category="fraud",
            comment="Tentative d'arnaque bancaire",
        )
        proposal = AIDecisionProposal.objects.create(
            phone_hash=p_hash,
            proposed_action=AIProposalActionChoices.BLOCK_PERMANENT,
            risk_level=AIRiskLevelChoices.RED,
            confidence_score=0.92,
            reasoning_fr="Usurpation d'identité.",
            status=AIProposalStatusChoices.PENDING,
        )

        url = reverse('admin-triage-action')
        res = self.client.post(
            url,
            data=json.dumps({'report_id': str(report.id), 'action': 'escalate_block'}),
            content_type='application/json',
        )
        self.assertEqual(res.status_code, 200)

        proposal.refresh_from_db()
        self.assertEqual(proposal.status, AIProposalStatusChoices.APPROVED)
        self.assertEqual(proposal.reviewed_by, self.operator)

    def test_cache_invalidation_signal_clears_multipart_keys(self):
        """Le signal d'invalidation doit purger les clés fast_check_ multipart."""
        from django.core.cache import cache

        phone = "+1 514 444 5566"
        p_hash = hash_phone_number(phone)
        key = f"fast_check_{p_hash}_A_15144445566_15140000000"
        cache.set(key, {'cached': True}, 60)
        self.assertIsNotNone(cache.get(key))

        # Modification déclenchant le signal post_save
        BlacklistedNumber.objects.create(
            phone_hash=p_hash,
            masked_number=mask_phone_number(phone),
            is_blocked=True,
            risk_score=90,
        )

        # La clé multipart doit être invalidée
        self.assertIsNone(cache.get(key))
