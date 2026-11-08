import re
from datetime import timedelta
from django.utils import timezone
from ..models import BlacklistedNumber


class DatabaseSanitizerService:
    """
    Nettoyage et maintenance de la base de données.
    """

    @classmethod
    def purge_obsolete_and_unverified_junk(cls) -> int:
        """
        Supprime les signalements isolés non confirmés de plus de 30 jours.
        """
        thirty_days_ago = timezone.now() - timedelta(days=30)
        junk_numbers = BlacklistedNumber.objects.filter(
            reports_count=1,
            risk_score__lt=30,
            updated_at__lt=thirty_days_ago
        )
        count = junk_numbers.count()
        junk_numbers.delete()
        return count


class AutomatedSpamVerifier:
    """
    Évaluation heuristique automatique des numéros.
    """

    NANP_PATTERN = re.compile(r'^\+1[2-9]\d{2}[2-9]\d{6}$')

    @classmethod
    def evaluate_number(cls, phone_hash: str, raw_number: str = None, attestation: str = None) -> dict:
        score = 0
        anomalies = []

        if raw_number:
            cleaned = raw_number.strip()
            digits = re.sub(r'\D', '', cleaned)
            has_plus = cleaned.startswith('+')

            normalized = f"+{digits}" if has_plus else (f"+1{digits}" if len(digits) == 10 else f"+{digits}")

            if not normalized.startswith('+1'):
                score += 55
                anomalies.append("Origine géographique internationale hors Amérique du Nord (+1)")

            if not cls.NANP_PATTERN.match(normalized):
                score += 65
                anomalies.append("Structure de numéro générée ou non conforme au format NANP")

            national_part = digits[1:] if len(digits) == 11 else digits
            if re.search(r'(\d)\1{6,}', national_part) or national_part in ['1234567890', '9876543210']:
                score += 70
                anomalies.append("Séquence de chiffres générée artificiellement")

        attestation_clean = (attestation or '').strip().upper()
        if attestation_clean == 'A':
            score = max(0, score - 30)
        elif attestation_clean == 'C':
            score += 25
            anomalies.append("Attestation STIR/SHAKEN niveau C : Passerelle non authentifiée")

        return {
            'calculated_score': min(100, max(0, score)),
            'is_verified_spam': score >= 40 or len(anomalies) > 0,
            'anomalies': anomalies,
            'attestation': attestation_clean if attestation_clean in ('A', 'B', 'C') else None,
        }
