from django.test import TestCase
from django.contrib.auth import get_user_model
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework import status
from shield_api.circuit_breaker import CircuitBreaker, CircuitBreakerOpenException
from shield_api.services import hash_phone_number

User = get_user_model()


class IdempotencyTestCase(TestCase):
    """
    Validation du mécanisme d'idempotence (Zero-Double-Submit & RFC 7231).
    Garantit que deux clics rapides ou retransmissions réseau ne créent pas de doublon en BDD.
    """

    def setUp(self):
        self.user = User.objects.create_user(
            username="resilient_user",
            password="StrongPassword2026!",
        )
        self.client = APIClient()
        self.client.force_authenticate(user=self.user)

    def test_idempotent_report_submission_returns_cached_hit(self):
        """Deux requêtes avec la même clé d'idempotence ne doivent exécuter la transaction qu'une seule fois."""
        url = reverse('submit-report')
        raw_number = "+1 514 888 7766"
        p_hash = hash_phone_number(raw_number)
        payload = {
            'phone_hash': p_hash,
            'category': 'fraud',
            'comment': 'Tentative de phishing bancaire',
        }
        idempotency_key = "test-uuid-idem-0001-2026"

        # Premier envoi : MISS (exécuté en base)
        res1 = self.client.post(
            url,
            payload,
            format='json',
            HTTP_IDEMPOTENCY_KEY=idempotency_key,
        )
        self.assertEqual(res1.status_code, status.HTTP_201_CREATED)
        self.assertEqual(res1.get('X-Idempotency'), 'MISS')

        res2 = self.client.post(
            url,
            payload,
            format='json',
            HTTP_IDEMPOTENCY_KEY=idempotency_key,
        )
        self.assertEqual(res2.status_code, status.HTTP_201_CREATED)
        self.assertEqual(res2.get('X-Idempotency'), 'HIT')
        self.assertEqual(res2.get('Idempotent-Replay'), 'true')
        self.assertEqual(res1.json(), res2.json())


class CircuitBreakerTestCase(TestCase):
    """
    Validation du patron Circuit Breaker (Fail-Secure & Zero-Thread-Starvation).
    """

    def test_circuit_breaker_trips_to_open_after_threshold(self):
        """Après un nombre d'échecs consécutifs atteignant le seuil, le disjoncteur s'ouvre."""
        cb = CircuitBreaker(
            name="test_service",
            failure_threshold=3,
            recovery_timeout=0.2,
        )

        def failing_db_call():
            raise ConnectionError("Supabase timeout")

        # 1er et 2ème échecs : encore CLOSED
        for _ in range(2):
            with self.assertRaises(ConnectionError):
                cb.call(failing_db_call)
            self.assertEqual(cb.state, CircuitBreaker.STATE_CLOSED)

        # 3ème échec : atteint le seuil -> bascule à OPEN
        with self.assertRaises(ConnectionError):
            cb.call(failing_db_call)
        self.assertEqual(cb.state, CircuitBreaker.STATE_OPEN)

        # 4ème appel : court-circuité immédiatement sans exécuter la fonction
        with self.assertRaises(CircuitBreakerOpenException):
            cb.call(failing_db_call)
