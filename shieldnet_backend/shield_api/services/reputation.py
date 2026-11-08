from datetime import timedelta
from django.utils import timezone
from django.db import transaction
from ..models import BlacklistedNumber, SpamReport
from .immunity import ImmunityService
from .consensus import FalsePositiveConsensusService
from .ai_arbitrage import AIArbitrageProposalEngine


class ReputationService:
    """
    Algorithme de calcul de réputation et modération anti-pollution.
    """
    
    CATEGORY_WEIGHTS = {
        'fraud': 35,
        'financial_scam': 40,
        'phishing': 35,
        'robocall': 25,
        'telemarketing': 20,
        'other': 15,
    }

    @classmethod
    @transaction.atomic
    def process_new_report(cls, phone_hash: str, category: str, masked_number: str = None, user = None, comment: str = None) -> SpamReport:
        """
        Traite un nouveau signalement et exécute les vérifications anti-pollution
        avec garantie d'intégrité transactionnelle ACID.
        """
        one_hour_ago = timezone.now() - timedelta(hours=1)
        if user and SpamReport.objects.filter(reporter=user, phone_hash=phone_hash, created_at__gte=one_hour_ago).exists():
            return SpamReport.objects.filter(reporter=user, phone_hash=phone_hash).first()

        if SpamReport.objects.filter(phone_hash=phone_hash).count() > 50:
            return SpamReport.objects.filter(phone_hash=phone_hash).first()

        report = SpamReport.objects.create(
            reporter=user,
            phone_hash=phone_hash,
            category=category,
            comment=comment,
        )

        # 1. Vérification d'Immunité Vitale Anti-Faux Positif (Santé / Urgences / Écoles)
        is_immune, inst_name = ImmunityService.is_immune(phone_hash)
        if is_immune:
            number_obj, _ = BlacklistedNumber.objects.select_for_update().get_or_create(
                phone_hash=phone_hash,
                defaults={
                    'category': category,
                    'masked_number': masked_number,
                    'reports_count': 1,
                    'risk_score': 0,
                    'is_blocked': False,
                    'is_whitelisted': True,
                    'whitelist_reason': 'immune_vital_institution',
                }
            )
            number_obj.is_blocked = False
            number_obj.is_whitelisted = True
            number_obj.risk_score = 0
            number_obj.whitelist_reason = 'immune_vital_institution'
            number_obj.reports_count += 1
            if masked_number and not number_obj.masked_number:
                number_obj.masked_number = masked_number
            number_obj.save()

            # Analyse IA immédiate pour alerter le SOC dans la file d'arbitrage
            AIArbitrageProposalEngine.analyze_and_propose(phone_hash=phone_hash, raw_number=masked_number)
            return report

        number_obj = BlacklistedNumber.objects.select_for_update().filter(phone_hash=phone_hash).first()
        if not number_obj:
            number_obj = BlacklistedNumber.objects.create(
                phone_hash=phone_hash,
                category=category,
                masked_number=masked_number,
                reports_count=1,
                risk_score=cls.CATEGORY_WEIGHTS.get(category, 20),
                is_blocked=True,
            )
            created = True
        else:
            created = False

        if not created:
            number_obj.reports_count += 1

            if number_obj.is_whitelisted and number_obj.whitelist_reason != 'auto_consensus':
                pass
            elif number_obj.is_whitelisted and number_obj.whitelist_reason == 'auto_consensus':
                FalsePositiveConsensusService.apply_consensus_decision(phone_hash)
            else:
                weight = cls.CATEGORY_WEIGHTS.get(category, 20)
                calculated_score = weight + (number_obj.reports_count * 15)
                number_obj.risk_score = min(100, calculated_score)
                number_obj.category = category
                
                if number_obj.risk_score >= 40:
                    number_obj.is_blocked = True

            if masked_number and not number_obj.masked_number:
                number_obj.masked_number = masked_number

            number_obj.save()

            FalsePositiveConsensusService.apply_consensus_decision(phone_hash)

        # 2. Déclenchement automatique de l'analyse d'arbitrage IA (Human-in-the-Loop)
        AIArbitrageProposalEngine.analyze_and_propose(phone_hash=phone_hash, raw_number=masked_number)

        return report
