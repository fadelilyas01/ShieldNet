"""
Passerelle SSO Zero-Trust Supabase Auth -> Console d'administration Django.

Échange un jeton JWT Supabase vérifié (JWKS + app_metadata.role + MFA aal2 + session active)
contre une session d'administration Django sécurisée (cookie HttpOnly, rotation de clé,
liaison User-Agent/IP et journalisation WORM dans AuditLog).
"""
import hashlib
import json
import logging
import time

from django.conf import settings
from django.contrib.auth import login
from django.http import JsonResponse
from django.views.decorators.http import require_POST

from .admin_security import throttle_operator_action
from .models import AuditLog, AuditLogAction
from .supabase_auth import (
    SupabaseAuthError,
    resolve_django_privileged_user,
    verify_supabase_privileged_token,
)
from .throttles import get_client_ip

security_logger = logging.getLogger('shieldnet.security')


def _extract_bearer_token(request) -> str:
    """Extrait le jeton depuis Authorization: Bearer ou le corps JSON (JAMAIS depuis l'URL)."""
    auth_header = (request.META.get('HTTP_AUTHORIZATION') or '').strip()
    if auth_header.lower().startswith('bearer '):
        return auth_header[7:].strip()

    try:
        payload = json.loads((request.body or b'{}').decode('utf-8'))
        if isinstance(payload, dict):
            return str(payload.get('access_token') or '').strip()
    except (ValueError, UnicodeDecodeError):
        pass
    return ''


@require_POST
@throttle_operator_action(max_requests=10, window_seconds=300, prefix='admin_supabase_sso')
def admin_supabase_exchange_view(request):
    """
    Valide un jeton Supabase Auth privilégié (Admin / Manager avec MFA AAL2)
    et établit une session Django Admin durcie.
    """
    client_ip = get_client_ip(request)
    token = _extract_bearer_token(request)
    if not token:
        return JsonResponse(
            {'error': "Jeton d'authentification manquant.", 'code': 'MISSING_TOKEN'},
            status=400,
        )

    try:
        principal = verify_supabase_privileged_token(token)
        user = resolve_django_privileged_user(principal)
    except SupabaseAuthError as exc:
        security_logger.warning(
            "[ADMIN_SUPABASE_SSO_DENIED] code=%s ip=%s",
            exc.code, client_ip,
        )
        return JsonResponse({'error': exc.message, 'code': exc.code}, status=exc.status_code)

    # Authentification Django + rotation immédiate de la clé de session (CWE-384)
    login(request, user, backend='django.contrib.auth.backends.ModelBackend')
    request.session.cycle_key()

    now = int(time.time())
    ua_raw = request.META.get('HTTP_USER_AGENT', '') or ''
    request.session['admin_session_ua_hash'] = hashlib.sha256(ua_raw.encode('utf-8')).hexdigest()
    request.session['admin_session_ip'] = client_ip
    request.session['admin_session_started_at'] = now
    request.session['admin_session_last_seen'] = now
    request.session['supabase_auth_sub'] = principal.sub
    request.session['supabase_auth_role'] = principal.role

    # Marquer le 2FA comme validé uniquement si Supabase a certifié AAL2 (MFA)
    if principal.aal == 'aal2':
        request.session['admin_2fa_verified_user_id'] = user.id
        request.session['admin_2fa_verified_at'] = now

    source = 'WEB_ADMIN' if user.is_superuser else 'WEB_MANAGER'
    try:
        AuditLog.objects.create(
            user=user,
            action=AuditLogAction.ADMIN_LOGIN_SUCCESS,
            details=(
                f"Connexion SSO Supabase Auth ({principal.role}, aal={principal.aal}) "
                f"réussie pour {user.username} (ip={client_ip})."
            ),
            source=source,
        )
    except Exception as exc:
        security_logger.warning("Impossible de consigner l'audit SSO Supabase: %s", exc)

    admin_slug = getattr(settings, 'DJANGO_ADMIN_URL', 'shield-ops-gateway').strip('/') or 'shield-ops-gateway'
    return JsonResponse({
        'success': True,
        'role': principal.role,
        'aal': principal.aal,
        'redirect_url': f"/{admin_slug}/",
    })
