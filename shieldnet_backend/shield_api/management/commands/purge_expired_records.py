"""
Commande de Purge Légale Automatique (Loi 25 du Québec / RGPD Article 28).
Déchiquette irréversiblement les journaux et historiques de signalements
dépassant le délai légal de conservation (Standard : 30 jours).
"""

from datetime import timedelta
from django.core.management.base import BaseCommand
from django.utils import timezone
from shield_api.models import (
    AuditLog,
    AuditLogAction,
    AIDecisionProposal,
    AIProposalStatusChoices,
)


class Command(BaseCommand):
    help = "Purge automatisée conforme à la Loi 25 (QC) et au RGPD des données de plus de 30 jours."

    def add_arguments(self, parser):
        parser.add_argument(
            '--days',
            type=int,
            default=30,
            help="Nombre de jours de rétention légale maximale (Défaut : 30 jours sous Loi 25).",
        )
        parser.add_argument(
            '--dry-run',
            action='store_true',
            help="Simule l'exécution de la purge sans supprimer aucune donnée en base.",
        )

    def handle(self, *args, **options):
        days = options['days']
        dry_run = options['dry_run']
        cutoff_date = timezone.now() - timedelta(days=days)

        self.stdout.write(f"=== Purge Légale Loi 25 / RGPD (Rétention : {days} jours) ===")
        self.stdout.write(f"Date de coupure légale : {cutoff_date.isoformat()}")

        # 1. Purge des propositions d'arbitrage IA déjà clôturées (APPROVED ou REJECTED)
        closed_proposals_qs = AIDecisionProposal.objects.filter(
            status__in=[AIProposalStatusChoices.APPROVED, AIProposalStatusChoices.REJECTED],
            created_at__lt=cutoff_date,
        )
        proposals_count = closed_proposals_qs.count()

        # 2. Purge des journaux d'audit (Loi 25 / RGPD : rétention maximale 30 jours, incluant les adresses IP honeypot)
        routine_audit_qs = AuditLog.objects.filter(
            created_at__lt=cutoff_date
        ).exclude(
            action=AuditLogAction.PURGE_DATABASE
        )
        audit_count = routine_audit_qs.count()

        if dry_run:
            self.stdout.write(
                self.style.WARNING(
                    f" [SIMULATION DRY-RUN] Éléments à détruire :\n"
                    f"  - Propositions IA closes : {proposals_count}\n"
                    f"  - Journaux d'audit de routine : {audit_count}\n"
                    f"  Aucune modification n'a été appliquée."
                )
            )
            return

        # Exécution effective
        deleted_proposals, _ = closed_proposals_qs.delete()
        deleted_audits, _ = routine_audit_qs.delete()

        # 3. Purge des jetons JWT expirés en liste noire (rest_framework_simplejwt)
        flushed_tokens_status = "Non requis"
        try:
            from django.core.management import call_command
            call_command('flushexpiredtokens')
            flushed_tokens_status = "Exécuté avec succès"
        except Exception as e:
            flushed_tokens_status = f"Ignoré ({e})"

        # Enregistrement officiel de l'acte de purge conforme Loi 25
        details = (
            f"Purge légale Loi 25 exécutée. Seuil de rétention: {days} jours. "
            f"Détruits: {deleted_proposals} propositions IA résolues, {deleted_audits} journaux d'audit expirés. "
            f"Jetons JWT: {flushed_tokens_status}."
        )
        AuditLog.objects.create(
            user=None,
            action=AuditLogAction.PURGE_DATABASE,
            details=details,
            source='SYSTEM_CRON',
        )

        self.stdout.write(
            self.style.SUCCESS(
                f" [SUCCÈS] Purge légale achevée :\n"
                f"  - {deleted_proposals} propositions IA purgées\n"
                f"  - {deleted_audits} journaux d'audit purgés\n"
                f"  - Jetons JWT expirés : {flushed_tokens_status}\n"
                f"  - Certificat d'audit de purge enregistré avec succès."
            )
        )

