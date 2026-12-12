import urllib.parse
from django.conf import settings
from django.core.cache import cache
from django.shortcuts import render
from django.http import JsonResponse
from django.views.decorators.http import require_GET


def _sanitize_https_url(raw_url: str) -> str:
    """Valide strictement qu'un lien externe de don utilise HTTPS (anti-XSS / anti-open-redirect)."""
    url = (raw_url or '').strip()
    if not url:
        return ''
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != 'https' or not parsed.netloc:
        return ''
    return url


def _get_support_transparency_data() -> dict:
    """Agrège les métriques publiques de transparence financière et les paliers de soutien."""
    goal = max(1, int(getattr(settings, 'DONATION_MONTHLY_GOAL_CAD', 60)))
    baseline_raised = max(0, int(getattr(settings, 'DONATION_MONTHLY_RAISED_CAD', 0)))
    baseline_supporters = max(0, int(getattr(settings, 'DONATION_SUPPORTERS_COUNT', 0)))

    # Somme en direct des transactions vérifiées du mois courant dans le registre WORM SupportTransaction
    monthly_ledger_stats = cache.get('public_support:monthly_ledger_cents')
    if monthly_ledger_stats is None:
        try:
            from django.db.models import Sum
            from django.utils import timezone
            from .models import SupportTransaction
            month_start = timezone.now().replace(day=1, hour=0, minute=0, second=0, microsecond=0)
            qs = SupportTransaction.objects.filter(created_at__gte=month_start)
            if not getattr(settings, 'DEBUG', False) and not getattr(settings, 'IS_TESTING', False):
                qs = qs.filter(livemode=True)
            total_cents = qs.aggregate(total=Sum('amount_cents'))['total'] or 0
            tx_count = qs.count()
            monthly_ledger_stats = (int(total_cents), int(tx_count))
        except Exception:
            monthly_ledger_stats = (0, 0)
        cache.set('public_support:monthly_ledger_cents', monthly_ledger_stats, timeout=300)

    ledger_cents, ledger_count = monthly_ledger_stats
    raised = baseline_raised + (ledger_cents // 100)
    pct = min(100, round((raised / goal) * 100))
    supporters = baseline_supporters + ledger_count

    blocked_count = cache.get('public_support:blocked_count')
    if blocked_count is None:
        try:
            from .models import BlacklistedNumber
            blocked_count = BlacklistedNumber.objects.filter(is_blocked=True).count()
        except Exception:
            blocked_count = 0
        cache.set('public_support:blocked_count', blocked_count, timeout=300)

    stripe_default = _sanitize_https_url(getattr(settings, 'DONATION_STRIPE_URL', ''))
    kofi_url = _sanitize_https_url(getattr(settings, 'DONATION_KOFI_URL', ''))
    github_url = _sanitize_https_url(getattr(settings, 'DONATION_GITHUB_SPONSORS_URL', ''))
    fallback_url = stripe_default or kofi_url or github_url

    tiers = [
        {
            'id': 'coffee',
            'amount_cad': 3,
            'label_fr': 'Un café pour l\'équipe',
            'label_en': 'Buy the team a coffee',
            'impact_fr': 'Couvre ~1 jour de filtrage collaboratif et d\'hébergement API.',
            'impact_en': 'Covers ~1 day of collaborative call filtering and API hosting.',
            'url': _sanitize_https_url(getattr(settings, 'DONATION_STRIPE_TIER_SMALL_URL', '')) or fallback_url,
            'highlighted': False,
        },
        {
            'id': 'shield',
            'amount_cad': 7,
            'label_fr': 'Bouclier Communautaire',
            'label_en': 'Community Shield',
            'impact_fr': 'Finance les mises à jour anti-fraude et la protection de dizaines d\'aînés.',
            'impact_en': 'Funds anti-fraud updates and protects dozens of families & seniors.',
            'url': _sanitize_https_url(getattr(settings, 'DONATION_STRIPE_TIER_MEDIUM_URL', '')) or fallback_url,
            'highlighted': True,
        },
        {
            'id': 'server',
            'amount_cad': 15,
            'label_fr': 'Parrain Serveur (1 mois)',
            'label_en': 'Server Sponsor (1 month)',
            'impact_fr': 'Finance un quart des coûts mensuels serveurs, base chiffrée et pare-feu.',
            'impact_en': 'Funds a quarter of monthly cloud servers, encrypted DB and firewall costs.',
            'url': _sanitize_https_url(getattr(settings, 'DONATION_STRIPE_TIER_LARGE_URL', '')) or fallback_url,
            'highlighted': False,
        },
    ]

    channels = []
    if stripe_default:
        channels.append({'id': 'stripe', 'name': 'Stripe Checkout (Carte / Apple Pay / Google Pay)', 'url': stripe_default})
    if kofi_url:
        channels.append({'id': 'kofi', 'name': 'Ko-fi (Contribution libre)', 'url': kofi_url})
    if github_url:
        channels.append({'id': 'github', 'name': 'GitHub Sponsors (Soutien Open Source)', 'url': github_url})

    canonical_domain = getattr(settings, 'CANONICAL_DOMAIN', 'shieldnet.app').strip() or 'shieldnet.app'
    support_email = getattr(settings, 'SUPPORT_EMAIL', 'support@shieldnet.app').strip() or 'support@shieldnet.app'

    stripe_secret_configured = bool((getattr(settings, 'STRIPE_SECRET_KEY', '') or '').strip())
    has_payment = bool(fallback_url or stripe_secret_configured)

    return {
        'currency': 'CAD',
        'monthly_goal_cad': goal,
        'monthly_raised_cad': raised,
        'funding_pct': pct,
        'supporters_count': supporters,
        'blocked_numbers_count': blocked_count,
        'tiers': tiers,
        'channels': channels,
        'has_configured_payment': has_payment,
        'checkout_api_enabled': stripe_secret_configured or bool(stripe_default),
        'apple_pay_supported': True,
        'google_pay_supported': True,
        'support_page_url': f"https://{canonical_domain}/soutenir/",
        'share_url': f"https://{canonical_domain}/",
        'support_email': support_email,
        'cost_breakdown': [
            {'label_fr': 'Serveurs Cloud & Base Anti-Spam', 'label_en': 'Cloud Servers & Anti-Spam DB', 'pct': 55},
            {'label_fr': 'Sécurité, Chiffrement & Surveillance', 'label_en': 'Security, Encryption & Monitoring', 'pct': 25},
            {'label_fr': 'Maintenance, Mises à jour iOS & Android', 'label_en': 'Maintenance, iOS & Android Updates', 'pct': 20},
        ],
    }


def help_center_view(request):
    """
    Centre d'assistance et FAQ public ShieldNet.
    Accessible sans authentification par l'application mobile et les abonnés.
    """
    return render(request, 'public/help_center.html', {
        'page_title': "Centre d'Assistance & FAQ"
    })


def support_mission_view(request):
    """
    Page publique de soutien volontaire et de transparence financière ShieldNet.
    Permet aux citoyens de financer les serveurs afin que l'application reste 100 % gratuite,
    sans publicité ni revente de données.
    """
    data = _get_support_transparency_data()
    return render(request, 'public/support.html', {
        'page_title': 'Soutenir ShieldNet — 100 % Gratuit & Indépendant',
        'support': data,
    })


@require_GET
def support_transparency_api_view(request):
    """
    Endpoint JSON public en lecture seule consommé par l'application Flutter
    pour afficher la jauge de transparence mensuelle et les liens HTTPS officiels.
    """
    data = _get_support_transparency_data()
    response = JsonResponse(data, status=200)
    response['Cache-Control'] = 'public, max-age=300'
    return response


def app_launch_view(request):
    """
    Page de redirection automatique et manuelle pour ouvrir l'application ShieldNet.
    Supporte les deep links shieldnet:// depuis les courriels ou navigateurs.
    """
    return render(request, 'public/app_open.html')


def custom_404_view(request, exception=None):
    """
    Gestionnaire officiel des erreurs 404 (Web & API REST).
    - API & Appels programmatiques : Réponse JSON normalisée.
    - Navigateurs Web : Page HTML ergonomique avec liens d'orientation.
    """
    accept_header = request.headers.get('Accept', '')
    is_api = request.path.startswith('/api/') or 'application/json' in accept_header

    if is_api:
        return JsonResponse({
            'error': 'Ressource introuvable.',
            'code': 'RESOURCE_NOT_FOUND',
            'path': request.path
        }, status=404)

    return render(request, 'public/404.html', {
        'page_title': 'Page Introuvable (404) — ShieldNet',
        'requested_path': request.path,
    }, status=404)
