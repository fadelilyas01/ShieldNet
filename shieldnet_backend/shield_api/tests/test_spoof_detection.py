from django.test import TestCase
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework import status
from shield_api.models import BlacklistedNumber
from shield_api.services import (
    UnassignedAndSpoofDetector,
    hash_phone_number,
)


class UnassignedAndSpoofDetectorTestCase(TestCase):
    """
    Suite de tests de détection avancée d'usurpation de numéros non attribués
    et d'appels automatisés (Robocallers / CLI Spoofing / Neighbor Spoofing).
    """

    def test_reserved_n11_central_code_is_blocked_immediately(self):
        """
        Un numéro NANP utilisant un code de central N11 (ex: 911, 311, 211)
        est techniquement impossible à router et doit être bloqué à 100%.
        """
        raw_number = "+1 514 911 1234"
        phone_hash = hash_phone_number(raw_number)
        result = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=raw_number,
        )

        self.assertTrue(result['is_spam'])
        self.assertTrue(result['is_impossible_routing'])
        self.assertTrue(result['is_unassigned_suspect'])
        self.assertEqual(result['calculated_score'], 100)
        self.assertEqual(result['category'], 'spoofed_unallocated')
        self.assertEqual(result['reputation_status'], 'confirmed_threat')
        self.assertTrue(any('code central NXX' in a for a in result['anomalies']))

    def test_fictitious_555_01xx_range_is_blocked(self):
        """
        La plage 555-0100 à 555-0199 est réservée au cinéma et tests télécom.
        Tout appel avec cet ID est une usurpation frauduleuse.
        """
        raw_number = "+1 819 555 0199"
        phone_hash = hash_phone_number(raw_number)
        result = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=raw_number,
        )

        self.assertTrue(result['is_spam'])
        self.assertTrue(result['is_impossible_routing'])
        self.assertTrue(result['is_unassigned_suspect'])
        self.assertGreaterEqual(result['calculated_score'], 95)
        self.assertEqual(result['category'], 'fictitious_number')
        self.assertTrue(any('555-01xx' in a for a in result['anomalies']))

    def test_unverified_voip_attestation_c_flags_unknown_number(self):
        """
        Un appel depuis une passerelle VoIP sans vérification d'identité
        (STIR/SHAKEN Attestation C) sur un numéro sans antécédent doit être suspecté.
        """
        raw_number = "+1 514 800 7821"
        phone_hash = hash_phone_number(raw_number)
        result = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=raw_number,
            attestation='C',
        )

        self.assertTrue(result['is_spam'])
        self.assertTrue(result['is_unassigned_suspect'])
        self.assertGreaterEqual(result['calculated_score'], 45)
        self.assertEqual(result['category'], 'unverified_voip')
        self.assertEqual(result['reputation_status'], 'suspected_spoof')
        self.assertTrue(any('STIR/SHAKEN niveau C' in a for a in result['anomalies']))

    def test_verified_attestation_a_lowers_risk_score(self):
        """
        Une attestation STIR/SHAKEN de niveau A (Full Attestation délivrée par l'opérateur)
        garantit l'authenticité et accorde un statut sain.
        """
        raw_number = "+1 514 800 5678"
        phone_hash = hash_phone_number(raw_number)
        result = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=raw_number,
            attestation='A',
        )

        self.assertFalse(result['is_spam'])
        self.assertFalse(result['is_unassigned_suspect'])
        self.assertLessEqual(result['calculated_score'], 20)
        self.assertEqual(result['reputation_status'], 'verified_safe')

    def test_neighbor_spoofing_detection(self):
        """
        Détection du Neighbor Spoofing : l'appelant forge le même indicatif régional
        et le même central téléphonique (NPA-NXX) que la victime pour tromper sa vigilance.
        """
        target_phone = "+1 514 823 1111"
        incoming_caller = "+1 514 823 9999"
        phone_hash = hash_phone_number(incoming_caller)

        result = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=incoming_caller,
            target_phone=target_phone,
        )

        self.assertTrue(result['is_neighbor_spoof'])
        self.assertTrue(result['is_unassigned_suspect'])
        self.assertTrue(result['is_spam'])
        self.assertGreaterEqual(result['calculated_score'], 75)
        self.assertEqual(result['category'], 'neighbor_spoof')
        self.assertTrue(any('Neighbor Spoofing' in a for a in result['anomalies']))

    def test_check_number_api_returns_structured_reputation_for_unassigned_number(self):
        """
        Vérifie que l'API GET /api/v1/check/<hash>/ renvoie les métadonnées de réputation
        et ne renvoie plus 'risk_score: 0' aveuglément pour un numéro impossible ou avec attestation C.
        """
        from django.contrib.auth.models import User
        user = User.objects.create_user(username='tester_spoof', password='password123')
        client = APIClient()
        client.force_authenticate(user=user)

        raw_number = "+1 514 911 0000"
        phone_hash = hash_phone_number(raw_number)
        url = reverse('check-number', kwargs={'phone_hash': phone_hash})

        response = client.get(f"{url}?phone_number={raw_number}&attestation=C")
        self.assertEqual(response.status_code, status.HTTP_200_OK)

        data = response.json()
        self.assertTrue(data['is_spam'])
        self.assertGreaterEqual(data['risk_score'], 80)
        self.assertTrue(data['is_unassigned_suspect'])
        self.assertEqual(data['reputation_status'], 'confirmed_threat')
        self.assertIsInstance(data['anomalies'], list)
        self.assertGreater(len(data['anomalies']), 0)
