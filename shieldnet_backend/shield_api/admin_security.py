"""
Protection anti-force brute de la page de connexion de l'administration Django (CWE-307).

Le formulaire de connexion de l'admin n'est pas couvert par les throttles DRF. Ce module
enveloppe la vue de connexion pour :
- compter les échecs par adresse IP et par identifiant (fenêtre glissante) ;
- verrouiller temporairement après le seuil, sans même évaluer le mot de passe ;
- réinitialiser les compteurs après une connexion réussie.

Les seuils sont configurables via ADMIN_LOGIN_MAX_FAILURES_PER_IP,
ADMIN_LOGIN_MAX_FAILURES_PER_USER et ADMIN_LOGIN_LOCKOUT_SECONDS.
"""
import functools
import hashlib
import logging

from django.conf import settings
from django.core.cache import cache
from django.http import HttpResponse

from .throttles import get_client_ip

security_logger = logging.getLogger('shieldnet.security')

_IP_PREFIX = 'admin_login_fail:ip:'
_USER_PREFIX = 'admin_login_fail:user:'


def _limits():
    return (
        int(getattr(settings, 'ADMIN_LOGIN_MAX_FAILURES_PER_IP', 3)),
        int(getattr(settings, 'ADMIN_LOGIN_MAX_FAILURES_PER_USER', 5)),
        int(getattr(settings, 'ADMIN_LOGIN_LOCKOUT_SECONDS', 900)),
    )


def _increment_counter(key: str, timeout: int) -> int:
    """Incrémente atomiquement un compteur dans le cache (évite les conditions de course)."""
    if cache.add(key, 1, timeout=timeout):
        return 1
    try:
        return int(cache.incr(key))
    except ValueError:
        cache.set(key, 1, timeout=timeout)
        return 1


def _user_key(username):
    # L'identifiant est haché pour ne pas stocker de donnée nominative en clair dans le cache.
    digest = hashlib.sha256(username.strip().lower().encode('utf-8')).hexdigest()
    return f"{_USER_PREFIX}{digest}"


def _locked_response(lockout_seconds: int = 900):
    minutes = max(1, lockout_seconds // 60)
    response = HttpResponse(
        "<!doctype html><html lang='fr'><meta charset='utf-8'>"
        "<title>Connexion temporairement bloquée</title>"
        "<body style='font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem'>"
        "<h1>Connexion temporairement bloquée</h1>"
        "<p>Trop de tentatives de connexion ont échoué. Aucune donnée n'a été modifiée.</p>"
        f"<p>Patientez {minutes} minutes avant de réessayer, ou contactez un autre administrateur.</p>"
        "</body></html>",
        status=429,
        content_type='text/html; charset=utf-8',
    )
    response['Retry-After'] = str(lockout_seconds)
    return response


def _record_login_audit(user, action, details):
    try:
        from .models import AuditLog
        is_auth = bool(user and getattr(user, 'is_authenticated', False))
        source = 'WEB_ADMIN' if (is_auth and user.is_superuser) else ('WEB_MANAGER' if is_auth else 'WEB_SECURITY')
        AuditLog.objects.create(
            user=user if is_auth else None,
            action=action,
            details=details,
            source=source,
        )
    except Exception as exc:
        security_logger.warning("Impossible de consigner l'audit de connexion admin: %s", exc)


def throttle_admin_login(login_view):
    """Décorateur à appliquer à admin.site.login."""

    @functools.wraps(login_view)
    def wrapped(request, *args, **kwargs):
        from .models import AuditLogAction
        max_ip, max_user, lockout = _limits()
        client_ip = get_client_ip(request)
        ip_key = f"{_IP_PREFIX}{client_ip}"

        username = ''
        if request.method == 'POST':
            username = str(request.POST.get('username', ''))[:150]
        user_key = _user_key(username) if username else None

        ip_failures = int(cache.get(ip_key, 0))
        user_failures = int(cache.get(user_key, 0)) if user_key else 0

        if ip_failures >= max_ip or user_failures >= max_user:
            security_logger.warning(
                "[ADMIN_LOGIN_LOCKED] Tentative bloquée (ip=%s, echecs_ip=%s, echecs_compte=%s)",
                client_ip, ip_failures, user_failures,
            )
            audit_flag_key = f"admin_login_locked_audit:{client_ip}"
            if cache.add(audit_flag_key, True, timeout=lockout):
                _record_login_audit(
                    None,
                    AuditLogAction.ADMIN_LOGIN_LOCKED,
                    f"Verrouillage anti-force brute sur la console admin (ip={client_ip}, echecs_ip={ip_failures}, echecs_compte={user_failures}).",
                )
                from .security_alerts import dispatch_security_alert
                dispatch_security_alert(
                    'ADMIN_LOGIN_LOCKED',
                    f"Verrouillage anti-force brute console admin (ip={client_ip}, echecs={ip_failures}).",
                    severity='HIGH',
                )
            return _locked_response(lockout)

        response = login_view(request, *args, **kwargs)

        if request.method == 'POST':
            if response.status_code in (301, 302, 303):
                # Connexion réussie : remise à zéro des compteurs et journalisation WORM
                cache.delete(ip_key)
                if user_key:
                    cache.delete(user_key)
                authed_user = getattr(request, 'user', None)
                if authed_user and authed_user.is_authenticated:
                    _record_login_audit(
                        authed_user,
                        AuditLogAction.ADMIN_LOGIN_SUCCESS,
                        f"Connexion primaire réussie sur la console admin pour {authed_user.username} (ip={client_ip}).",
                    )
            elif response.status_code == 200:
                # Formulaire réaffiché = identifiants refusés (incrément atomique)
                new_ip_failures = _increment_counter(ip_key, lockout)
                if user_key:
                    _increment_counter(user_key, lockout)
                security_logger.warning(
                    "[ADMIN_LOGIN_FAILED] Echec de connexion admin (ip=%s, tentative=%s/%s)",
                    client_ip, new_ip_failures, max_ip,
                )
        return response

    return wrapped


def throttle_operator_action(max_requests=60, window_seconds=60, prefix='op_action'):
    """
    Limiteur de débit glissant pour les actions de modération et d'exportation Web (CWE-770).
    Empêche les abus automatisés, le déni de service et les prises de contrôle par script.
    """
    def decorator(view_func):
        @functools.wraps(view_func)
        def wrapped(request, *args, **kwargs):
            if getattr(settings, 'IS_TESTING', False) and not getattr(request, '_test_throttle', False):
                return view_func(request, *args, **kwargs)

            client_ip = get_client_ip(request)
            user_id = request.user.id if getattr(request, 'user', None) and request.user.is_authenticated else 'anon'
            throttle_key = f"throttle:{prefix}:{user_id}:{client_ip}"

            current_count = cache.get(throttle_key, 0)
            if current_count >= max_requests:
                security_logger.warning(
                    "[OPERATOR_THROTTLED] Action Web bloquée par limitation de débit (user=%s, ip=%s, prefix=%s, count=%s/%s)",
                    user_id, client_ip, prefix, current_count, max_requests
                )
                from django.http import JsonResponse
                if request.headers.get('x-requested-with') == 'XMLHttpRequest' or 'json' in request.headers.get('accept', '').lower():
                    return JsonResponse(
                        {'error': "Trop d'actions consécutives. Veuillez patienter avant de réessayer.", 'code': 'THROTTLED'},
                        status=429
                    )
                return HttpResponse(
                    "<!doctype html><html lang='fr'><meta charset='utf-8'>"
                    "<title>Débit excessif d'actions</title>"
                    "<body style='font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem'>"
                    "<h1>Fréquence d'actions trop élevée</h1>"
                    "<p>Vous effectuez trop d'opérations en peu de temps. Par sécurité, veuillez patienter une minute.</p>"
                    "</body></html>",
                    status=429,
                    content_type='text/html; charset=utf-8'
                )

            cache.set(throttle_key, current_count + 1, timeout=window_seconds)
            return view_func(request, *args, **kwargs)

        return wrapped
    return decorator

