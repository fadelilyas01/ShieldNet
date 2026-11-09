import logging
from django.core.management.base import BaseCommand
from shield_api.middleware import EmbeddedWAFMiddleware

logger = logging.getLogger('shieldnet.security')


class Command(BaseCommand):
    help = "Verifie le statut de quarantaine WAF ou libere une adresse IP (EmbeddedWAFMiddleware)."

    def add_arguments(self, parser):
        parser.add_argument('ip', type=str, help="Adresse IP a verifier ou liberer de la quarantaine WAF.")
        parser.add_argument(
            '--status-only',
            action='store_true',
            help="Affiche uniquement le statut sans modifier l'etat de quarantaine.",
        )

    def handle(self, *args, **options):
        ip = options['ip'].strip()
        is_jailed = EmbeddedWAFMiddleware.is_ip_jailed(ip)
        strikes = EmbeddedWAFMiddleware.get_ip_strikes(ip)

        if options['status_only']:
            self.stdout.write(
                f"Statut WAF pour {ip} - En quarantaine: {is_jailed} | Strikes: {strikes}"
            )
            return

        if is_jailed or strikes > 0:
            EmbeddedWAFMiddleware.unjail_ip(ip)
            self.stdout.write(
                self.style.SUCCESS(f"IP {ip} retiree avec succes de la quarantaine WAF (strikes remis a 0).")
            )
        else:
            self.stdout.write(
                self.style.WARNING(f"IP {ip} n'est ni en quarantaine ni sous surveillance de strikes.")
            )
