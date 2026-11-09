from .crypto_utils import hash_phone_number, mask_phone_number


class ImmunityService:
    """
    Service de gestion de l'immunité télécom absolue pour les hôpitaux,
    cliniques, écoles, services d'urgence et lignes de crise.
    Garantit zéro faux positif sur les services vitaux.
    """
    @classmethod
    def is_immune(cls, phone_hash: str) -> tuple[bool, str]:
        from shield_api.models import ImmuneNumberRegistry
        entry = ImmuneNumberRegistry.objects.filter(phone_hash=phone_hash, is_active=True).first()
        if entry:
            return True, entry.institution_name
        return False, ''

    @classmethod
    def get_immune_map(cls, phone_hashes: list[str]) -> dict[str, str]:
        """
        Vérification groupée en une seule requête SQL pour éliminer les requêtes N+1.
        Retourne un dictionnaire {phone_hash: institution_name}.
        """
        from shield_api.models import ImmuneNumberRegistry
        if not phone_hashes:
            return {}
        return dict(
            ImmuneNumberRegistry.objects.filter(phone_hash__in=phone_hashes, is_active=True)
            .values_list('phone_hash', 'institution_name')
        )

    @classmethod
    def register_institution(
        cls,
        raw_number: str,
        institution_name: str,
        category: str = 'health',
        notes: str = ''
    ):
        from shield_api.models import ImmuneNumberRegistry
        phone_hash = hash_phone_number(raw_number)
        masked = mask_phone_number(raw_number)
        entry, _ = ImmuneNumberRegistry.objects.update_or_create(
            phone_hash=phone_hash,
            defaults={
                'institution_name': institution_name,
                'category': category,
                'masked_number': masked,
                'notes': notes,
                'is_active': True,
            }
        )
        return entry

    @classmethod
    def seed_default_institutions(cls):
        """Initialise les lignes d'urgence et de santé d'intérêt public."""
        defaults = [
            ('+1 811', 'Info-Santé & Info-Social Québec (811)', 'health'),
            ('+1 911', 'Centrale d\'Urgences Vitales (911)', 'emergency'),
            ('+1 988', 'Ligne Nationale de Prévention du Suicide (988)', 'health'),
            ('+1 514 345 4931', 'CHU Sainte-Justine - Centre Hospitalier Universitaire', 'health'),
            ('+1 514 934 1934', 'Centre Universitaire de Santé McGill (CUSM)', 'health'),
            ('+1 418 525 4444', 'CHU de Québec - Université Laval', 'health'),
            ('+1 819 777 3871', 'CISSS de l\'Outaouais - Hôpital de Hull', 'health'),
            ('+1 514 280 2222', 'Service de Police de la Ville de Montréal (SPVM)', 'emergency'),
            ('+1 800 463 5060', 'Sûreté du Québec (SQ - Ligne d\'Information)', 'emergency'),
            ('+1 514 872 0311', 'Ville de Montréal - Accès Montréal (311)', 'public_service'),
        ]
        count = 0
        for num, name, cat in defaults:
            cls.register_institution(num, name, cat, notes="Seeded core vital institution")
            count += 1
        return count
