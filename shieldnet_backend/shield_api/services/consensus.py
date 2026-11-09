from datetime import timedelta
from django.utils import timezone
from django.db import transaction
from ..models import BlacklistedNumber, SpamReport, SafeReport
from .sanitizer import AutomatedSpamVerifier


class FalsePositiveConsensusService:
    """
    Gestion du consensus communautaire et réhabilitation des faux positifs.
    Compare les signalements de spam aux avis légitimes déposés par les utilisateurs
    et réhabilite automatiquement un numéro si le quorum et le ratio pondéré sont atteints.
    """
    QUORUM_MINIMUM_DEFAULT = 4
    CONSENSUS_THRESHOLD_DEFAULT = 0.60

    REASON_WEIGHTS = {
        'medical': 2.0,
        'delivery': 1.6,
        'service': 1.4,
        'personal': 1.3,
        'mistake': 1.2,
        'other': 1.0,
    }

    SPAM_CATEGORY_WEIGHTS = {
        'fraud': 1.5,
        'financial_scam': 1.6,
        'phishing': 1.5,
        'robocall': 1.1,
        'telemarketing': 0.9,
        'other': 0.8,
    }

    @classmethod
    def calculate_reporter_weight(cls, user, ip_address=None) -> float:
        """
        Pondère la fiabilité du rapporteur :
        - Administrateur/Staff : 5.0 (Autorité SOC)
        - Compte citoyen vérifié (> 24h d'ancienneté) : 1.5
        - Compte récent en période probatoire (< 24h) : 0.7
        - Signalement anonyme : 0.5 (Prévention du bourrage automatisé)
        """
        if not user:
            return 0.5
        if getattr(user, 'is_staff', False) or getattr(user, 'is_superuser', False):
            return 5.0
        date_joined = getattr(user, 'date_joined', None)
        if date_joined and (timezone.now() - date_joined) < timedelta(hours=24):
            return 0.7
        return 1.5

    @classmethod
    def evaluate_consensus(cls, phone_hash: str) -> dict:
        number_obj = BlacklistedNumber.objects.filter(phone_hash=phone_hash).first()
        spam_reports = list(SpamReport.objects.filter(phone_hash=phone_hash).select_related('reporter'))
        safe_reports = list(SafeReport.objects.filter(phone_hash=phone_hash).select_related('reporter'))

        from ..ai_engine import TemporalDecayService, NLPSemanticAnalyzer

        # Dédoublonnage d'indépendance par IP pour les signalements anonymes
        seen_spam_ips = set()
        m_spam = 0.0
        spam_comments = []
        for s in spam_reports:
            ip = getattr(s, 'ip_address', None)
            if not s.reporter and ip:
                if ip in seen_spam_ips:
                    continue
                seen_spam_ips.add(ip)

            w_cat = cls.SPAM_CATEGORY_WEIGHTS.get(s.category, 1.0)
            w_user = cls.calculate_reporter_weight(s.reporter)
            w_decay = TemporalDecayService.calculate_decay_weight(s.created_at)
            m_spam += (w_cat * w_user * w_decay)
            if s.comment:
                spam_comments.append(s.comment)

        seen_safe_ips = set()
        m_safe = 0.0
        safe_comments = []
        distinct_safe_reporters = set()
        for r in safe_reports:
            if r.reporter_id:
                distinct_safe_reporters.add(r.reporter_id)
            elif r.ip_address:
                if r.ip_address in seen_safe_ips:
                    continue
                seen_safe_ips.add(r.ip_address)
            else:
                seen_safe_ips.add(str(r.id))

            w_reason = cls.REASON_WEIGHTS.get(r.reason, 1.0)
            w_user = cls.calculate_reporter_weight(r.reporter, r.ip_address)
            w_decay = TemporalDecayService.calculate_decay_weight(r.created_at)
            m_safe += (w_reason * w_user * w_decay)
            if r.comment:
                safe_comments.append(r.comment)

        nlp_res = NLPSemanticAnalyzer.analyze(spam_comments=spam_comments, safe_comments=safe_comments)

        raw_num = number_obj.masked_number if number_obj else None
        eval_algo = AutomatedSpamVerifier.evaluate_number(phone_hash, raw_num)
        alpha = 0.7 if eval_algo.get('is_verified_spam', False) else 1.25

        if nlp_res.get('is_impersonation', False):
            beta_nlp = 0.5
        elif nlp_res.get('legitimacy_score', 0) > 15:
            beta_nlp = min(1.35, 1.0 + (nlp_res['legitimacy_score'] / 300.0))
        else:
            beta_nlp = 1.0

        weighted_safe = m_safe * alpha * beta_nlp
        total_mass = weighted_safe + m_spam

        consensus_ratio = (weighted_safe / total_mass) if total_mass > 0 else 0.0
        unique_safe_count = len(distinct_safe_reporters) + len(seen_safe_ips)

        has_admin_safe = any(
            r.reporter and (r.reporter.is_staff or r.reporter.is_superuser)
            for r in safe_reports
        )
        quorum_met = (unique_safe_count >= cls.QUORUM_MINIMUM_DEFAULT) or has_admin_safe
        ratio_met = consensus_ratio >= cls.CONSENSUS_THRESHOLD_DEFAULT
        mass_met = weighted_safe >= m_spam

        is_false_positive = quorum_met and ratio_met and mass_met

        return {
            'phone_hash': phone_hash,
            'spam_count': len(spam_reports),
            'safe_count': unique_safe_count,
            'm_spam': round(m_spam, 2),
            'm_safe': round(m_safe, 2),
            'alpha': alpha,
            'beta_nlp': round(beta_nlp, 2),
            'consensus_ratio': round(consensus_ratio, 3),
            'quorum_met': quorum_met,
            'is_false_positive': is_false_positive,
            'details': (
                f"Consensus légitime atteint ({round(consensus_ratio * 100, 1)}%) avec {unique_safe_count} avis."
                if is_false_positive else
                f"Consensus insuffisant ({round(consensus_ratio * 100, 1)}% favorable, {unique_safe_count}/{cls.QUORUM_MINIMUM_DEFAULT} avis requis)."
            )
        }

    @classmethod
    @transaction.atomic
    def apply_consensus_decision(cls, phone_hash: str) -> bool:
        analysis = cls.evaluate_consensus(phone_hash)
        number_obj = BlacklistedNumber.objects.select_for_update().filter(phone_hash=phone_hash).first()
        if not number_obj:
            return False

        number_obj.safe_reports_count = analysis['safe_count']
        number_obj.consensus_score = analysis['consensus_ratio']

        if number_obj.is_whitelisted and number_obj.whitelist_reason != 'auto_consensus':
            number_obj.save()
            return False

        if analysis['is_false_positive']:
            # Décision à fort impact : Si le numéro a un historique de spam significatif (>= 6 signalements ou score >= 65),
            # le blanchiment automatique est bloqué et orienté vers une validation humaine SOC obligatoire.
            if number_obj.reports_count >= 6 or number_obj.risk_score >= 65:
                from ..models import (
                    AIDecisionProposal,
                    AIProposalStatusChoices,
                    AIProposalActionChoices,
                    AIRiskLevelChoices,
                )
                AIDecisionProposal.objects.get_or_create(
                    phone_hash=phone_hash,
                    status=AIProposalStatusChoices.PENDING,
                    defaults={
                        'proposed_action': AIProposalActionChoices.WHITELIST_CONFIRMED,
                        'confidence_score': round(analysis['consensus_ratio'], 2),
                        'risk_level': AIRiskLevelChoices.GREEN,
                        'reasoning_fr': (
                            f"Consensus communautaire validé ({round(analysis['consensus_ratio'] * 100, 1)}% avec {analysis['safe_count']} avis), "
                            f"mais validation humaine SOC requise en raison d'un passif important ({number_obj.reports_count} signalements, score {number_obj.risk_score})."
                        ),
                        'detected_patterns': ["high_impact_prior_spam", "community_safe_consensus"],
                    }
                )
                number_obj.save()
                return False

            number_obj.is_whitelisted = True
            number_obj.is_blocked = False
            number_obj.risk_score = 0
            number_obj.whitelist_reason = 'auto_consensus'
            number_obj.save()
            return True
        else:
            if number_obj.whitelist_reason == 'auto_consensus' and analysis['consensus_ratio'] < 0.40:
                number_obj.is_whitelisted = False
                number_obj.is_blocked = True
                number_obj.whitelist_reason = ''
                number_obj.risk_score = min(100, int(analysis['m_spam'] * 15))
                number_obj.save()
            else:
                number_obj.save()
            return False

    @classmethod
    @transaction.atomic
    def register_safe_feedback(
        cls,
        phone_hash: str,
        reason: str = 'service',
        comment: str = '',
        user=None,
        ip_address=None,
        masked_number: str = None
    ) -> tuple[SafeReport, bool]:
        if user and user.is_authenticated:
            existing = SafeReport.objects.filter(reporter=user, phone_hash=phone_hash).first()
            if existing:
                existing.reason = reason
                if comment:
                    existing.comment = comment
                existing.save()
                auto_whitelisted = cls.apply_consensus_decision(phone_hash)
                return existing, auto_whitelisted

        if ip_address:
            two_hours_ago = timezone.now() - timedelta(hours=2)
            existing_ip = SafeReport.objects.filter(
                phone_hash=phone_hash,
                ip_address=ip_address,
                created_at__gte=two_hours_ago
            ).first()
            if existing_ip:
                auto_whitelisted = cls.apply_consensus_decision(phone_hash)
                return existing_ip, auto_whitelisted

        report = SafeReport.objects.create(
            reporter=user if (user and user.is_authenticated) else None,
            phone_hash=phone_hash,
            reason=reason,
            comment=comment,
            ip_address=ip_address,
        )

        number_obj, _ = BlacklistedNumber.objects.get_or_create(
            phone_hash=phone_hash,
            defaults={
                'masked_number': masked_number,
                'category': 'other',
                'risk_score': 0,
                'reports_count': 0,
                'is_blocked': False,
                'is_whitelisted': False,
            }
        )
        if masked_number and not number_obj.masked_number:
            number_obj.masked_number = masked_number

        auto_whitelisted = cls.apply_consensus_decision(phone_hash)

        # Déclenchement de l'arbitrage IA
        from .ai_arbitrage import AIArbitrageProposalEngine
        AIArbitrageProposalEngine.analyze_and_propose(phone_hash=phone_hash, raw_number=masked_number)

        return report, auto_whitelisted

    @classmethod
    def run_consensus_audit(cls) -> dict:
        candidates = BlacklistedNumber.objects.filter(safe_reports_count__gte=1)
        auto_whitelisted_hashes = []

        for num in candidates:
            if cls.apply_consensus_decision(num.phone_hash):
                auto_whitelisted_hashes.append(num.phone_hash)

        return {
            'candidates_audited': candidates.count(),
            'auto_whitelisted_count': len(auto_whitelisted_hashes),
            'auto_whitelisted_hashes': auto_whitelisted_hashes,
        }
