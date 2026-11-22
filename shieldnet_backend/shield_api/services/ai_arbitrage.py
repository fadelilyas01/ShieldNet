from django.db import transaction
from django.utils import timezone

from .crypto_utils import mask_phone_number
from .immunity import ImmunityService
from .spoof_detector import UnassignedAndSpoofDetector
from .snowshoeing import SnowshoeingClusterDetector


class AIArbitrageProposalEngine:
    """
    Moteur de décision souverain assisté par IA (Human-in-the-Loop).
    Analyse les anomalies heuristiques, sémantiques et de réseau, émet une recommandation
    décisionnelle justifiée et stocke une proposition en base de données dans l'attente
    de la validation par un opérateur humain.
    """
    @classmethod
    def analyze_and_propose(cls, phone_hash: str, raw_number: str = None, attestation: str = None):
        from shield_api.models import (
            AIDecisionProposal,
            BlacklistedNumber,
            SpamReport,
            SafeReport,
            AIProposalActionChoices,
            AIRiskLevelChoices,
            AIProposalStatusChoices,
        )

        # 0. Primauté de la décision souveraine humaine : si une proposition a déjà été approuvée ou rejetée, on ne la réinitialise JAMAIS
        existing_decided = AIDecisionProposal.objects.filter(
            phone_hash=phone_hash,
            status__in=[AIProposalStatusChoices.APPROVED, AIProposalStatusChoices.REJECTED]
        ).first()
        if existing_decided:
            return existing_decided

        # 1. Vérifier l'immunité
        is_immune, inst_name = ImmunityService.is_immune(phone_hash)
        if is_immune:
            proposal, _ = AIDecisionProposal.objects.update_or_create(
                phone_hash=phone_hash,
                status=AIProposalStatusChoices.PENDING,
                defaults={
                    'masked_number': mask_phone_number(raw_number) if raw_number else None,
                    'proposed_action': AIProposalActionChoices.IMMUNIZE_INSTITUTION,
                    'confidence_score': 0.99,
                    'risk_level': AIRiskLevelChoices.GREEN,
                    'reasoning_fr': f"Établissement officiel d'intérêt public reconnu ({inst_name}). Immunité vitale garantie contre les faux positifs.",
                    'detected_patterns': ['ImmuneRegistryMatch', 'HealthOrEmergencyService'],
                }
            )
            return proposal

        # 2. Analyse structurelle, STIR/SHAKEN et snowshoeing
        spoof_eval = UnassignedAndSpoofDetector.evaluate(
            phone_hash=phone_hash,
            raw_number=raw_number,
            attestation=attestation,
        )
        snow_eval = SnowshoeingClusterDetector.evaluate_cluster(raw_number)

        number_obj = BlacklistedNumber.objects.filter(phone_hash=phone_hash).first()
        reports = list(SpamReport.objects.filter(phone_hash=phone_hash).order_by('-created_at')[:10])
        safe_reports = list(SafeReport.objects.filter(phone_hash=phone_hash).order_by('-created_at')[:10])

        patterns = list(spoof_eval.get('anomalies', []))
        if snow_eval.get('is_snowshoeing', False):
            patterns.append(snow_eval['description'])

        # Logique de proposition d'arbitrage
        if spoof_eval.get('is_impossible_routing', False) or spoof_eval.get('is_unassigned_suspect', False):
            action = AIProposalActionChoices.BLOCK_PERMANENT
            confidence = 0.95
            risk_level = AIRiskLevelChoices.RED
            reasoning = (
                f"L'analyse technique confirme une tentative d'usurpation télécom ({spoof_eval.get('category')}). "
                f"Ce numéro ne correspond à aucune attribution légitime ou utilise une passerelle VoIP non certifiée. "
                f"Recommandation : Inscription immédiate en liste noire."
            )
        elif len(safe_reports) >= 2 and number_obj and number_obj.consensus_score >= 0.50:
            action = AIProposalActionChoices.WHITELIST_CONFIRMED
            confidence = 0.90
            risk_level = AIRiskLevelChoices.GREEN
            reasoning = (
                f"Quorum de réhabilitation citoyenne atteint avec {len(safe_reports)} avis favorables pondérés "
                f"(Consensus de {round(number_obj.consensus_score * 100)}%). "
                f"Recommandation : Blanchir et lever le blocage pour éliminer le faux positif."
            )
        elif snow_eval.get('is_snowshoeing', False):
            action = AIProposalActionChoices.BLOCK_PERMANENT
            confidence = 0.92
            risk_level = AIRiskLevelChoices.RED
            reasoning = (
                f"Détection d'une campagne de snowshoeing par bloc contigu : {snow_eval.get('active_cluster_count')} numéros "
                f"de la tranche {snow_eval.get('cluster_prefix')}xx ont été confirmés malveillants. "
                f"Recommandation : Bloquer préventivement ce numéro appartenant au même cluster."
            )
        elif len(reports) >= 3 or (number_obj and number_obj.risk_score >= 75):
            action = AIProposalActionChoices.BLOCK_PERMANENT
            confidence = 0.88
            risk_level = AIRiskLevelChoices.RED
            reasoning = (
                f"Convergence de {len(reports)} signalements citoyens avec un score de risque élevé ({number_obj.risk_score if number_obj else 75}%). "
                f"Recommandation : Confirmer l'inscription en liste noire."
            )
        else:
            action = AIProposalActionChoices.SUSPEND_MONITOR
            confidence = 0.65
            risk_level = AIRiskLevelChoices.YELLOW
            reasoning = (
                f"Signaux actuels insuffisants pour trancher avec certitude (score heuristique : {spoof_eval['calculated_score']}%). "
                f"Recommandation : Maintenir sous veille active sans bloquer pour préserver les faux positifs."
            )

        proposal, _ = AIDecisionProposal.objects.update_or_create(
            phone_hash=phone_hash,
            status=AIProposalStatusChoices.PENDING,
            defaults={
                'masked_number': (number_obj.masked_number if number_obj else None) or (mask_phone_number(raw_number) if raw_number else None),
                'proposed_action': action,
                'confidence_score': confidence,
                'risk_level': risk_level,
                'reasoning_fr': reasoning,
                'detected_patterns': patterns,
            }
        )
        return proposal

    @classmethod
    @transaction.atomic
    def apply_human_approval(cls, proposal_id, user, notes: str = '') -> bool:
        """
        Approbation formelle par un opérateur SOC de la recommandation IA.
        Applique l'action en base de données et consigne l'audit immuable.
        """
        from shield_api.models import (
            AIDecisionProposal,
            BlacklistedNumber,
            AuditLog,
            AuditLogAction,
            AIProposalActionChoices,
            AIProposalStatusChoices,
        )
        proposal = AIDecisionProposal.objects.select_for_update().filter(id=proposal_id).first()
        if not proposal or proposal.status != AIProposalStatusChoices.PENDING:
            return False

        proposal.status = AIProposalStatusChoices.APPROVED
        proposal.reviewed_by = user if (user and user.is_authenticated) else None
        proposal.reviewed_at = timezone.now()
        proposal.review_notes = notes
        proposal.save()

        # Application de la décision
        if proposal.proposed_action == AIProposalActionChoices.BLOCK_PERMANENT:
            num, _ = BlacklistedNumber.objects.get_or_create(
                phone_hash=proposal.phone_hash,
                defaults={'masked_number': proposal.masked_number, 'category': 'fraud'}
            )
            num.is_blocked = True
            num.is_whitelisted = False
            num.risk_score = max(num.risk_score, 85)
            num.save()
            action_code = AuditLogAction.AI_PROPOSAL_APPROVED
            details = f"Approbation IA : Blocage confirmé sur {proposal.masked_number or proposal.phone_hash[:10]}. Raison : {proposal.reasoning_fr}"

        elif proposal.proposed_action == AIProposalActionChoices.WHITELIST_CONFIRMED:
            num = BlacklistedNumber.objects.filter(phone_hash=proposal.phone_hash).first()
            if num:
                num.is_whitelisted = True
                num.is_blocked = False
                num.risk_score = 0
                num.whitelist_reason = 'ai_human_consensus'
                num.save()
            action_code = AuditLogAction.AI_PROPOSAL_APPROVED
            details = f"Approbation IA : Blanchiment validé sur {proposal.masked_number or proposal.phone_hash[:10]}. Raison : {proposal.reasoning_fr}"

        elif proposal.proposed_action == AIProposalActionChoices.IMMUNIZE_INSTITUTION:
            ImmunityService.register_institution(
                raw_number=proposal.masked_number or '',
                institution_name="Établissement Validé SOC",
                category='health',
                notes=proposal.reasoning_fr
            )
            action_code = AuditLogAction.IMMUNITY_REGISTERED
            details = f"Approbation IA : Immunité accordée sur {proposal.masked_number or proposal.phone_hash[:10]}."

        else:
            num = BlacklistedNumber.objects.filter(phone_hash=proposal.phone_hash).first()
            if num:
                num.is_blocked = False
                num.is_whitelisted = False
                num.save()
            action_code = AuditLogAction.AI_PROPOSAL_APPROVED
            details = f"Approbation IA : Maintien sous veille active sur {proposal.phone_hash[:10]}."

        log_source = 'WEB_ADMIN' if (user and getattr(user, 'is_superuser', False)) else 'WEB_MANAGER'
        AuditLog.objects.create(
            user=user if (user and user.is_authenticated) else None,
            action=action_code,
            details=details,
            target_hash=proposal.phone_hash,
            source=log_source
        )
        return True

    @classmethod
    @transaction.atomic
    def apply_human_rejection(cls, proposal_id, user, notes: str = '') -> bool:
        """
        Rejet formel par un opérateur SOC de la recommandation formulée par l'IA.
        Préserve la primauté du jugement humain.
        """
        from shield_api.models import AIDecisionProposal, AuditLog, AuditLogAction, AIProposalStatusChoices
        proposal = AIDecisionProposal.objects.select_for_update().filter(id=proposal_id).first()
        if not proposal or proposal.status != AIProposalStatusChoices.PENDING:
            return False

        proposal.status = AIProposalStatusChoices.REJECTED
        proposal.reviewed_by = user if (user and user.is_authenticated) else None
        proposal.reviewed_at = timezone.now()
        proposal.review_notes = notes
        proposal.save()

        log_source = 'WEB_ADMIN' if (user and getattr(user, 'is_superuser', False)) else 'WEB_MANAGER'
        AuditLog.objects.create(
            user=user if (user and user.is_authenticated) else None,
            action=AuditLogAction.AI_PROPOSAL_REJECTED,
            details=f"Rejet d'arbitrage IA par l'opérateur pour {proposal.masked_number or proposal.phone_hash[:10]}. Notes : {notes}",
            target_hash=proposal.phone_hash,
            source=log_source
        )
        return True
