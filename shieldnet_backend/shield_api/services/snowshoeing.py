import re
from datetime import timedelta
from django.utils import timezone


class SnowshoeingClusterDetector:
    """
    Détecteur de dispersion de robocalls par sous-tranches contiguës de 100 numéros (/24 NPA-NXX-XX).
    Piège les campagnes 'Low & Slow' où les robots n'émettent qu'un seul appel par numéro
    à partir d'une tranche achetée en bloc (ex: 514-800-2100 à 2199).
    """
    @classmethod
    def evaluate_cluster(cls, raw_number: str) -> dict:
        if not raw_number:
            return {'is_snowshoeing': False, 'cluster_prefix': '', 'active_cluster_count': 0}
        digits = re.sub(r'\D', '', raw_number)
        if len(digits) == 10:
            digits = f"1{digits}"
        if not (len(digits) == 11 and digits.startswith('1')):
            return {'is_snowshoeing': False, 'cluster_prefix': '', 'active_cluster_count': 0}

        # Tranche de 100 numéros = les 9 premiers chiffres (+1 NPA NXX XX)
        npa = digits[1:4]
        nxx = digits[4:7]
        c_two = digits[7:9]
        search_pattern = f"+1 {npa} {nxx} {c_two}"

        from django.db.models import Q
        from shield_api.models import BlacklistedNumber
        twenty_four_hours_ago = timezone.now() - timedelta(hours=24)
        active_in_cluster = BlacklistedNumber.objects.filter(
            Q(masked_number__startswith=search_pattern) |
            Q(masked_number__startswith=f"+1{npa}{nxx}{c_two}") |
            Q(masked_number__startswith=f"+1 ({npa}) {nxx}-{c_two}") |
            Q(masked_number__startswith=f"+1 ({npa}) {nxx} {c_two}"),
            is_blocked=True,
            updated_at__gte=twenty_four_hours_ago,
        ).count()

        is_snowshoeing = active_in_cluster >= 2
        return {
            'is_snowshoeing': is_snowshoeing,
            'cluster_prefix': search_pattern,
            'active_cluster_count': active_in_cluster,
            'description': (
                f"Campagne Snowshoeing détectée : {active_in_cluster} numéros de la même tranche ({search_pattern}xx) ont déjà été bloqués en 24h."
                if is_snowshoeing else ""
            )
        }
