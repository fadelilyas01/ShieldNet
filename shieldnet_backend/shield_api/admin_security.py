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
        int(getattr(settings, 'ADMIN_LOGIN_MAX_FAILURES_PER_IP', 5)),
        int(getattr(settings, 'ADMIN_LOGIN_MAX_FAILURES_PER_USER', 10)),
        int(getattr(settings, 'ADMIN_LOGIN_LOCKOUT_SECONDS', 900)),
    )


def _user_key(username):
    # L'identifiant est haché pour ne pas stocker de donnée nominative en clair dans le cache.
    digest = hashlib.sha256(username.strip().lower().encode('utf-8')).hexdigest()
    return f"{_USER_PREFIX}{digest}"


def _locked_response():
    return HttpResponse(
        "<!doctype html><html lang='fr'><meta charset='utf-8'>"
        "<title>Connexion temporairement bloquée</title>"
        "<body style='font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem'>"
        "<h1>Connexion temporairement bloquée</h1>"
        "<p>Trop de tentatives de connexion ont échoué. Aucune donnée n'a été modifiée.</p>"
        "<p>Patientez 15 minutes avant de réessayer, ou contactez un autre administrateur.</p>"
        "</body></html>",
        status=429,
        content_type='text/html; charset=utf-8',
    )


def throttle_admin_login(login_view):
    """Décorateur à appliquer à admin.site.login."""

    @functools.wraps(login_view)
    def wrapped(request, *args, **kwargs):
        max_ip, max_user, lockout = _limits()
        client_ip = get_client_ip(request)
        ip_key = f"{_IP_PREFIX}{client_ip}"

        username = ''
        if request.method == 'POST':
            username = str(request.POST.get('username', ''))[:150]
        user_key = _user_key(username) if username else None

        ip_failures = cache.get(ip_key, 0)
        user_failures = cache.get(user_key, 0) if user_key else 0

        if ip_failures >= max_ip or user_failures >= max_user:
            security_logger.warning(
                "[ADMIN_LOGIN_LOCKED] Tentative bloquée (ip=%s, echecs_ip=%s, echecs_compte=%s)",
                client_ip, ip_failures, user_failures,
            )
            return _locked_response()

        response = login_view(request, *args, **kwargs)

        if request.method == 'POST':
            if response.status_code in (301, 302, 303):
                # Connexion réussie : remise à zéro des compteurs
                cache.delete(ip_key)
                if user_key:
                    cache.delete(user_key)
            elif response.status_code == 200:
                # Formulaire réaffiché = identifiants refusés
                cache.set(ip_key, ip_failures + 1, timeout=lockout)
                if user_key:
                    cache.set(user_key, user_failures + 1, timeout=lockout)
                security_logger.warning(
                    "[ADMIN_LOGIN_FAILED] Echec de connexion admin (ip=%s, tentative=%s/%s)",
                    client_ip, ip_failures + 1, max_ip,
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

