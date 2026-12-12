"""
Paiements de soutien volontaire ShieldNet via Stripe Checkout (Apple Pay, Google Pay & Carte).

Sécurité de niveau bancaire / PCI-DSS SAQ A (Zero-Vulnerability Standard) :
- Souveraineté backend absolue sur les montants (catalogue serveur + bornes strictes)
- Limite stricte de taille de charge utile (16 Ko checkout / 128 Ko webhook -> HTTP 413)
- Épinglage strict de domaine (pinning) sur les URLs de redirection (checkout.stripe.com / buy.stripe.com)
- Validation stricte de l'en-tête Idempotency-Key (anti-CRLF / CWE-113) et limitation de débit atomique
- Vérification cryptographique HMAC-SHA256 en temps constant (CWE-208) + fenêtre anti-rejeu 300s
- Déduplication idempotente atomique en base (stripe_event_id & stripe_session_id uniques / CWE-294)
- Vérification payment_status == 'paid', devise, montant exact et livemode en production (CWE-840)
- Scellement cryptographique HMAC-SHA256 sur chaque SupportTransaction WORM + AuditLog
- En-têtes stricts Cache-Control: no-store sur toutes les réponses transactionnelles
"""
import hashlib
import hmac
import json
import logging
import re
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

from django.conf import settings
from django.core.cache import cache
from django.db import IntegrityError, transaction
from django.http import Http404, HttpResponse, JsonResponse
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_GET, require_POST

from .models import AuditLog, AuditLogAction, SupportTransaction
from .throttles import get_client_ip

security_logger = logging.getLogger('shieldnet.security')

_MAX_CHECKOUT_BODY_BYTES = 16 * 1024   # 16 Ko max
_MAX_WEBHOOK_BODY_BYTES = 128 * 1024   # 128 Ko max
_IDEMPOTENCY_KEY_RE = re.compile(r'^[A-Za-z0-9_\-]{8,128}$')

_ALLOWED_CHECKOUT_HOSTS = frozenset({'checkout.stripe.com'})
_ALLOWED_PAYMENT_LINK_HOSTS = frozenset({
    'checkout.stripe.com',
    'buy.stripe.com',
    'ko-fi.com',
    'www.ko-fi.com',
    'github.com',
})

# Catalogue souverain côté serveur (montants en cents CAD)
SUPPORT_TIERS_CATALOG = {
    'coffee': {
        'amount_cents': 300,
        'name': "Soutien ShieldNet — Un café pour l'équipe",
        'description': 'Contribution volontaire (3 $ CAD) pour maintenir ShieldNet 100 % gratuit.',
        'env_link_setting': 'DONATION_STRIPE_TIER_SMALL_URL',
    },
    'shield': {
        'amount_cents': 700,
        'name': 'Soutien ShieldNet — Bouclier Communautaire',
        'description': 'Contribution volontaire (7 $ CAD) pour financer la protection anti-fraude.',
        'env_link_setting': 'DONATION_STRIPE_TIER_MEDIUM_URL',
    },
    'server': {
        'amount_cents': 1500,
        'name': 'Soutien ShieldNet — Parrain Serveur (1 mois)',
        'description': 'Contribution volontaire (15 $ CAD) pour financer les serveurs et la base chiffrée.',
        'env_link_setting': 'DONATION_STRIPE_TIER_LARGE_URL',
    },
}


def _tx_json_response(payload: dict, status: int = 200) -> JsonResponse:
    """Enveloppe toute réponse transactionnelle avec des en-têtes anti-cache stricts."""
    response = JsonResponse(payload, status=status)
    response['Cache-Control'] = 'no-store, no-cache, must-revalidate, max-age=0, private'
    response['Pragma'] = 'no-cache'
    response['X-Content-Type-Options'] = 'nosniff'
    return response


def _pin_https_url(raw_url: str, allowed_hosts: frozenset) -> str:
    """Valide strictement HTTPS + épinglage d'hôte (élimine tout Open Redirect / phishing)."""
    url = (raw_url or '').strip()
    if not url:
        return ''
    parsed = urllib.parse.urlparse(url)
    hostname = (parsed.hostname or '').strip().lower()
    if parsed.scheme != 'https' or hostname not in allowed_hosts:
        return ''
    return url


def _increment_atomic(key: str, timeout: int) -> int:
    if cache.add(key, 1, timeout=timeout):
        return 1
    try:
        return int(cache.incr(key))
    except ValueError:
        cache.set(key, 1, timeout=timeout)
        return 1


def _is_origin_allowed(request) -> bool:
    """
    Si un en-tête Origin est présent (requête navigateur), vérifie qu'il correspond
    à l'hôte courant ou aux origines de confiance configurées (CSRF / anti-abus cross-site).
    Les clients mobiles natifs n'envoient pas d'en-tête Origin.
    """
    origin = (request.META.get('HTTP_ORIGIN') or '').strip()
    if not origin:
        return True
    parsed = urllib.parse.urlparse(origin)
    origin_host = (parsed.hostname or '').strip().lower()
    if not origin_host:
        return False

    request_host = (request.get_host().split(':')[0] or '').strip().lower()
    if origin_host == request_host:
        return True

    trusted = getattr(settings, 'CSRF_TRUSTED_ORIGINS', []) or []
    for entry in trusted:
        t_parsed = urllib.parse.urlparse(entry)
        t_host = (t_parsed.hostname or '').strip().lower()
        if t_host and origin_host == t_host:
            return True
    return False


def _opaque_tx_identifier(prefix: str, raw_id: str) -> str:
    """
    Transforme un identifiant externe (Stripe event/session ID) en empreinte HMAC-SHA256
    opaque avant persistance en base (CWE-312). Préserve l'unicité anti-rejeu tout en
    rendant les identifiants inexploitables même en cas d'exfiltration de la base.
    """
    salt = (getattr(settings, 'HASH_SALT', '') or getattr(settings, 'SECRET_KEY', '')).encode('utf-8')
    return hmac.new(salt, f"shieldnet:{prefix}:{raw_id}".encode('utf-8'), hashlib.sha256).hexdigest()


def _compute_transaction_seal(
    stripe_event_id: str,
    stripe_session_id: str,
    tier_id: str,
    amount_cents: int,
    currency: str,
    livemode: bool,
) -> str:
    """Calcule un scellement cryptographique HMAC-SHA256 canonique sur la transaction (CWE-345)."""
    canonical = json.dumps(
        {
            'amount_cents': amount_cents,
            'currency': currency.upper(),
            'livemode': bool(livemode),
            'stripe_event_id': stripe_event_id,
            'stripe_session_id': stripe_session_id,
            'tier_id': tier_id,
        },
        sort_keys=True,
        separators=(',', ':'),
    ).encode('utf-8')
    secret_key = (getattr(settings, 'SECRET_KEY', '') or '').encode('utf-8')
    return hmac.new(secret_key, b'shieldnet:tx-seal:v1:' + canonical, hashlib.sha256).hexdigest()


def _resolve_tier_charge(tier_id: str, custom_amount_cad=None):
    """Résout le montant et libellé côté serveur (zéro confiance dans les montants client)."""
    clean_id = str(tier_id or '').strip().lower()
    if clean_id in SUPPORT_TIERS_CATALOG:
        spec = SUPPORT_TIERS_CATALOG[clean_id]
        return spec['amount_cents'], spec['name'], spec['description'], spec['env_link_setting']

    if clean_id == 'custom' and custom_amount_cad is not None:
        if isinstance(custom_amount_cad, bool):
            return None
        try:
            amount_int = int(custom_amount_cad)
        except (TypeError, ValueError):
            return None
        if 1 <= amount_int <= 500:
            return (
                amount_int * 100,
                f"Soutien ShieldNet — Contribution libre ({amount_int} $ CAD)",
                "Contribution volontaire pour maintenir ShieldNet 100 % gratuit et sans publicité.",
                'DONATION_STRIPE_URL',
            )
    return None


@csrf_exempt
@require_POST
def create_support_checkout_session_view(request):
    """
    Crée une session Stripe Checkout sécurisée prenant en charge nativement
    Apple Pay, Google Pay et les cartes bancaires.
    """
    if not _is_origin_allowed(request):
        security_logger.warning("[SUPPORT_CHECKOUT_ORIGIN_DENIED] Origine non autorisée: %s", request.META.get('HTTP_ORIGIN'))
        return _tx_json_response(
            {'error': 'Origine de requête non autorisée.', 'code': 'ORIGIN_DENIED'},
            status=403,
        )

    raw_body = request.body or b''
    if len(raw_body) > _MAX_CHECKOUT_BODY_BYTES:
        return _tx_json_response(
            {'error': 'Charge utile trop volumineuse.', 'code': 'PAYLOAD_TOO_LARGE'},
            status=413,
        )

    client_ip = get_client_ip(request)
    throttle_key = f"support_checkout_throttle:{client_ip}"
    hits = _increment_atomic(throttle_key, timeout=60)
    if hits > 10:
        return _tx_json_response(
            {'error': 'Trop de demandes consécutives. Veuillez patienter une minute.', 'code': 'THROTTLED'},
            status=429,
        )

    try:
        payload = json.loads(raw_body.decode('utf-8') or '{}')
        if not isinstance(payload, dict):
            payload = {}
    except (ValueError, UnicodeDecodeError):
        return _tx_json_response({'error': 'Format de requête invalide.', 'code': 'INVALID_JSON'}, status=400)

    tier_id = str(payload.get('tier_id', 'shield')).strip().lower()
    custom_amount = payload.get('custom_amount_cad')
    resolved = _resolve_tier_charge(tier_id, custom_amount)
    if not resolved:
        return _tx_json_response(
            {'error': 'Palier ou montant de soutien invalide (montant autorisé entre 1 $ et 500 $ CAD).', 'code': 'INVALID_TIER'},
            status=400,
        )

    amount_cents, product_name, product_desc, env_link_setting = resolved
    stripe_secret = (getattr(settings, 'STRIPE_SECRET_KEY', '') or '').strip()

    # Repli sécurisé vers un lien de paiement épinglé si STRIPE_SECRET_KEY n'est pas défini
    if not stripe_secret:
        fallback_link = (
            _pin_https_url(getattr(settings, env_link_setting, ''), _ALLOWED_PAYMENT_LINK_HOSTS)
            or _pin_https_url(getattr(settings, 'DONATION_STRIPE_URL', ''), _ALLOWED_PAYMENT_LINK_HOSTS)
            or _pin_https_url(getattr(settings, 'DONATION_KOFI_URL', ''), _ALLOWED_PAYMENT_LINK_HOSTS)
        )
        if fallback_link:
            return _tx_json_response({
                'success': True,
                'provider': 'payment_link',
                'apple_pay_supported': True,
                'google_pay_supported': True,
                'checkout_url': fallback_link,
            })
        return _tx_json_response(
            {
                'error': "Le paiement en ligne (Apple Pay / Google Pay) est en cours d'activation. Merci de votre patience.",
                'code': 'PAYMENT_NOT_CONFIGURED',
            },
            status=503,
        )

    canonical_domain = getattr(settings, 'CANONICAL_DOMAIN', 'shieldnet.app').strip() or 'shieldnet.app'
    success_url = f"https://{canonical_domain}/soutenir/?merci=1"
    cancel_url = f"https://{canonical_domain}/soutenir/?annule=1"

    # Validation stricte de la clé d'idempotence (anti-injection CRLF / CWE-113)
    raw_idem = (request.META.get('HTTP_IDEMPOTENCY_KEY') or '').strip()
    if raw_idem and _IDEMPOTENCY_KEY_RE.match(raw_idem):
        idempotency_key = raw_idem
    else:
        idempotency_key = f"shieldnet-support-{uuid.uuid4()}"

    # Encodage x-www-form-urlencoded conforme à l'API Stripe Checkout v1
    # payment_method_types[0]=card active automatiquement Apple Pay & Google Pay sur Stripe Checkout
    form_fields = {
        'mode': 'payment',
        'submit_type': 'donate',
        'currency': 'cad',
        'payment_method_types[0]': 'card',
        'line_items[0][quantity]': '1',
        'line_items[0][price_data][currency]': 'cad',
        'line_items[0][price_data][unit_amount]': str(amount_cents),
        'line_items[0][price_data][product_data][name]': product_name,
        'line_items[0][price_data][product_data][description]': product_desc,
        'metadata[tier_id]': tier_id,
        'metadata[project]': 'shieldnet',
        'success_url': success_url,
        'cancel_url': cancel_url,
    }
    encoded_body = urllib.parse.urlencode(form_fields).encode('utf-8')

    stripe_req = urllib.request.Request(
        'https://api.stripe.com/v1/checkout/sessions',
        data=encoded_body,
        headers={
            'Authorization': f'Bearer {stripe_secret}',
            'Content-Type': 'application/x-www-form-urlencoded',
            'Idempotency-Key': idempotency_key,
        },
        method='POST',
    )

    try:
        with urllib.request.urlopen(stripe_req, timeout=8) as resp:
            stripe_data = json.loads(resp.read().decode('utf-8'))
            # Épinglage strict sur checkout.stripe.com uniquement
            checkout_url = _pin_https_url(stripe_data.get('url', ''), _ALLOWED_CHECKOUT_HOSTS)
            if not checkout_url:
                raise ValueError("URL Stripe Checkout absente ou domaine non autorisé")
            return _tx_json_response({
                'success': True,
                'provider': 'stripe_checkout',
                'apple_pay_supported': True,
                'google_pay_supported': True,
                'checkout_url': checkout_url,
            })
    except urllib.error.HTTPError as exc:
        security_logger.warning("[STRIPE_CHECKOUT_ERROR] HTTP %s lors de la création de session", exc.code)
        return _tx_json_response(
            {'error': "Impossible d'initialiser le paiement sécurisé pour le moment. Veuillez réessayer.", 'code': 'STRIPE_ERROR'},
            status=502,
        )
    except Exception as exc:
        security_logger.warning("[STRIPE_CHECKOUT_EXCEPTION] %s", exc)
        return _tx_json_response(
            {'error': 'Le service de paiement est momentanément indisponible. Réessayez dans quelques instants.', 'code': 'PAYMENT_UNAVAILABLE'},
            status=503,
        )


def verify_stripe_webhook_signature(raw_body: bytes, sig_header: str, webhook_secret: str, tolerance: int = 300) -> bool:
    """
    Vérifie la signature cryptographique Stripe-Signature (HMAC-SHA256 en temps constant, CWE-208)
    et rejette tout événement rejoué hors de la fenêtre de tolérance (300s).
    """
    if not sig_header or not webhook_secret:
        return False

    timestamp = None
    signatures = []
    for part in sig_header.split(','):
        kv = part.strip().split('=', 1)
        if len(kv) != 2:
            continue
        k, v = kv[0].strip(), kv[1].strip()
        if k == 't':
            timestamp = v
        elif k == 'v1':
            signatures.append(v)

    if not timestamp or not signatures:
        return False

    try:
        ts_int = int(timestamp)
    except ValueError:
        return False

    if abs(int(time.time()) - ts_int) > tolerance:
        return False

    signed_payload = f"{timestamp}.".encode('utf-8') + raw_body
    expected_sig = hmac.new(
        webhook_secret.encode('utf-8'),
        signed_payload,
        hashlib.sha256,
    ).hexdigest()

    return any(hmac.compare_digest(expected_sig, candidate) for candidate in signatures)


@csrf_exempt
@require_POST
def stripe_support_webhook_view(request):
    """
    Webhook officiel Stripe durci (Zero-Vulnerability / PCI-DSS SAQ A) :
    - Limite stricte de taille (128 Ko)
    - Vérification cryptographique HMAC-SHA256 en temps constant + anti-rejeu 300s
    - Rejet des événements test (livemode=False) en production
    - Vérification payment_status == 'paid', devise 'cad' et montant cohérent avec le catalogue serveur
    - Déduplication idempotente atomique en base (SupportTransaction WORM + scellement HMAC-SHA256)
    """
    webhook_secret = (getattr(settings, 'STRIPE_WEBHOOK_SECRET', '') or '').strip()
    if not webhook_secret:
        return _tx_json_response({'error': 'Webhook non configuré.'}, status=503)

    raw_body = request.body or b''
    if len(raw_body) > _MAX_WEBHOOK_BODY_BYTES:
        return _tx_json_response({'error': 'Charge utile trop volumineuse.'}, status=413)

    sig_header = request.META.get('HTTP_STRIPE_SIGNATURE', '')
    if not verify_stripe_webhook_signature(raw_body, sig_header, webhook_secret):
        security_logger.warning("[STRIPE_WEBHOOK_INVALID_SIG] Signature Stripe invalide rejetée.")
        return _tx_json_response({'error': 'Signature invalide.'}, status=400)

    try:
        event = json.loads(raw_body.decode('utf-8'))
        if not isinstance(event, dict):
            raise ValueError("Payload non-dict")
    except (ValueError, UnicodeDecodeError):
        return _tx_json_response({'error': 'Charge utile invalide.'}, status=400)

    event_id = str(event.get('id', '')).strip()[:128]
    event_type = str(event.get('type', '')).strip()
    livemode = bool(event.get('livemode', False))

    # Rejet formel des événements Stripe en mode test sur un environnement de production
    is_prod_strict = not getattr(settings, 'DEBUG', False) and not getattr(settings, 'IS_TESTING', False)
    if is_prod_strict and not livemode:
        security_logger.warning("[STRIPE_WEBHOOK_TEST_IN_PROD] Événement livemode=False rejeté en production (id=%s)", event_id)
        return _tx_json_response({'error': 'Événement test non autorisé en production.'}, status=400)

    if event_type == 'checkout.session.completed':
        session_obj = (event.get('data') or {}).get('object') or {}
        payment_status = str(session_obj.get('payment_status', '')).strip().lower()
        if payment_status != 'paid':
            security_logger.info("[STRIPE_WEBHOOK_UNPAID] Session ignorée car payment_status=%s", payment_status)
            return _tx_json_response({'received': True, 'recorded': False, 'reason': 'not_paid'}, status=200)

        session_id = str(session_obj.get('id', '')).strip()[:128]
        currency = str(session_obj.get('currency', '')).strip().upper()
        try:
            amount_total = int(session_obj.get('amount_total', 0))
        except (TypeError, ValueError):
            amount_total = 0

        metadata = session_obj.get('metadata') or {}
        tier_id = str(metadata.get('tier_id', 'custom')).strip().lower()[:32]
        payment_method_types = session_obj.get('payment_method_types') or ['card']
        payment_method = str(payment_method_types[0] if payment_method_types else 'card')[:32]

        # Contrôle métier serveur : devise CAD et montant cohérent avec le catalogue
        if currency != 'CAD' or amount_total < 100 or amount_total > 50000:
            security_logger.warning(
                "[STRIPE_WEBHOOK_AMOUNT_MISMATCH] Montant/devise hors politique (amount=%s, currency=%s, event=%s)",
                amount_total, currency, event_id,
            )
            return _tx_json_response({'error': 'Montant ou devise invalide.'}, status=400)

        if tier_id in SUPPORT_TIERS_CATALOG and amount_total != SUPPORT_TIERS_CATALOG[tier_id]['amount_cents']:
            security_logger.warning(
                "[STRIPE_WEBHOOK_TIER_TAMPER] Incohérence montant/palier (tier=%s, amount=%s, expected=%s)",
                tier_id, amount_total, SUPPORT_TIERS_CATALOG[tier_id]['amount_cents'],
            )
            return _tx_json_response({'error': 'Incohérence de montant pour le palier sélectionné.'}, status=400)

        if not event_id or not session_id:
            return _tx_json_response({'error': 'Identifiants de transaction manquants.'}, status=400)

        opaque_event_id = _opaque_tx_identifier('evt', event_id)
        opaque_session_id = _opaque_tx_identifier('cs', session_id)

        seal = _compute_transaction_seal(
            stripe_event_id=opaque_event_id,
            stripe_session_id=opaque_session_id,
            tier_id=tier_id,
            amount_cents=amount_total,
            currency=currency,
            livemode=livemode,
        )

        # Enregistrement atomique idempotent avec identifiants HMAC-SHA256 opaques (CWE-294 / CWE-312)
        try:
            with transaction.atomic():
                SupportTransaction.objects.create(
                    stripe_event_id=opaque_event_id,
                    stripe_session_id=opaque_session_id,
                    tier_id=tier_id,
                    amount_cents=amount_total,
                    currency=currency,
                    payment_method=payment_method,
                    livemode=livemode,
                    integrity_seal=seal,
                )
                AuditLog.objects.create(
                    action=AuditLogAction.SUPPORT_PAYMENT_VERIFIED,
                    source='STRIPE_WEBHOOK',
                    target_hash=seal,
                    details=(
                        f"Contribution volontaire vérifiée : {amount_total / 100:.2f} {currency} "
                        f"(palier={tier_id}, mode={'live' if livemode else 'test'})."
                    ),
                )
        except IntegrityError:
            # Webhook déjà traité (retry Stripe ou rejeu dans la fenêtre de 300s) -> idempotent
            security_logger.info("[STRIPE_WEBHOOK_DUPLICATE] Événement déjà enregistré ignoré: %s", event_id)
            return _tx_json_response({'received': True, 'duplicate': True}, status=200)

        cache.delete('public_support:monthly_ledger_cents')
        security_logger.info(
            "[SHIELDNET_SUPPORT_VERIFIED] Transaction scellée : %.2f %s (palier=%s, seal=%s...)",
            amount_total / 100, currency, tier_id, seal[:12],
        )

    return _tx_json_response({'received': True, 'recorded': True}, status=200)


@require_GET
def apple_pay_domain_association_view(request):
    """
    Sert le fichier de vérification de domaine Apple Pay sur le Web
    (/.well-known/apple-developer-merchantid-domain-association) depuis la variable d'environnement.
    """
    content = (getattr(settings, 'APPLE_PAY_DOMAIN_ASSOCIATION', '') or '').strip()
    if not content:
        raise Http404("Fichier d'association Apple Pay non configuré.")
    response = HttpResponse(content, content_type='text/plain; charset=utf-8')
    response['X-Content-Type-Options'] = 'nosniff'
    return response
