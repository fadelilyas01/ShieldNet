import time
import logging
from functools import wraps
from typing import Callable, Any, Optional

logger = logging.getLogger('shieldnet.security')


class CircuitBreakerOpenException(Exception):
    """Exception levée lorsqu'un circuit breaker est à l'état OUVERT (Fail-Secure)."""
    pass


class CircuitBreaker:
    """
    Patron Circuit Breaker de niveau Ingénieur Senior (Résilience & Haute Disponibilité).
    Protège les workers WSGI / Gunicorn contre l'épuisement des threads lorsque la base
    de données ou un service tiers subit une défaillance réseau ou un timeout.

    États :
      - CLOSED : Fonctionnement nominal, tous les appels passent.
      - OPEN : Défaillance détectée, les requêtes sont court-circuitées immédiatement (< 1ms).
      - HALF_OPEN : Période de grâce pour tester la rémission du service.
    """

    STATE_CLOSED = "CLOSED"
    STATE_OPEN = "OPEN"
    STATE_HALF_OPEN = "HALF_OPEN"

    def __init__(
        self,
        name: str = "database",
        failure_threshold: int = 3,
        recovery_timeout: float = 10.0,
        expected_exceptions: tuple = (Exception,),
    ):
        self.name = name
        self.failure_threshold = failure_threshold
        self.recovery_timeout = recovery_timeout
        self.expected_exceptions = expected_exceptions

        self.state = self.STATE_CLOSED
        self.failure_count = 0
        self.last_state_change = time.time()

    def call(self, func: Callable, *args, **kwargs) -> Any:
        now = time.time()

        # Si le disjoncteur est OUVERT, vérifier si le délai de récupération est écoulé
        if self.state == self.STATE_OPEN:
            if now - self.last_state_change > self.recovery_timeout:
                logger.info("[CircuitBreaker:%s] Passage en état HALF_OPEN pour test de santé.", self.name)
                self.state = self.STATE_HALF_OPEN
                self.last_state_change = now
            else:
                logger.warning("[CircuitBreaker:%s] Appel rejeté en Fail-Secure (Circuit OUVERT).", self.name)
                raise CircuitBreakerOpenException(f"Service {self.name} temporairement indisponible (Circuit OPEN).")

        try:
            result = func(*args, **kwargs)
            # Succès : réinitialisation si on était en HALF_OPEN
            if self.state == self.STATE_HALF_OPEN:
                logger.info("[CircuitBreaker:%s] Rétablissement confirmé. Retour à l'état CLOSED.", self.name)
                self.state = self.STATE_CLOSED
                self.failure_count = 0
                self.last_state_change = now
            return result
        except self.expected_exceptions as exc:
            self.failure_count += 1
            logger.error("[CircuitBreaker:%s] Échec consécutif %d/%d : %s", self.name, self.failure_count, self.failure_threshold, exc)

            if self.failure_count >= self.failure_threshold or self.state == self.STATE_HALF_OPEN:
                self.state = self.STATE_OPEN
                self.last_state_change = now
                logger.critical("[CircuitBreaker:%s] Seuil de tolérance atteint ! Circuit OUVERT pour %.1fs.", self.name, self.recovery_timeout)

            raise exc

    def __call__(self, func: Callable) -> Callable:
        @wraps(func)
        def wrapper(*args, **kwargs):
            return self.call(func, *args, **kwargs)
        return wrapper


# Instance globale partagée pour la base de données
db_circuit_breaker = CircuitBreaker(
    name="supabase_postgres",
    failure_threshold=4,
    recovery_timeout=8.0,
)

