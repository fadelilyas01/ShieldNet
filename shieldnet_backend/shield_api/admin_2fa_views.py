"""
Vues d'Authentification à Deux Facteurs (2FA TOTP RFC 6238) pour la Console d'Administration Django.

Conforme au standard Zero-Vulnerability :
- Rate-limiting strict contre le brute-force des codes (CWE-307)
- Protection anti-CSRF
- Pas de fuite de secrets dans les logs (CWE-532)
- Vérification en temps constant (CWE-208)
- Codes de secours à usage unique (CWE-384)
"""
import logging
import time
from django.conf import settings
from django.contrib import messages
from django.contrib.auth.decorators import login_required
from django.core.cache import cache
from django.http import HttpResponseRedirect
from django.shortcuts import render, redirect
from django.urls import reverse
from django.utils.http import url_has_allowed_host_and_scheme
from django.views.decorators.http import require_http_methods

from .admin_security import throttle_operator_action
from .models import AuditLog, AuditLogAction
from .throttles import get_client_ip
from .totp import (
    generate_totp_secret,
    get_totp_uri,
    verify_totp_code,
    generate_backup_codes,
    verify_and_consume_backup_code,
)

security_logger = logging.getLogger('shieldnet.security')

_2FA_FAIL_PREFIX = 'admin_2fa_fail:'
_2FA_MAX_FAILURES = 5
_2FA_LOCKOUT_SECONDS = 300  # 5 minutes


def _record_audit_event(user, action, details):
    try:
        source = 'WEB_ADMIN' if (user and user.is_superuser) else 'WEB_MANAGER'
        AuditLog.objects.create(
            user=user,
            action=action,
            details=details,
            source=source,
        )
    except Exception as exc:
        security_logger.warning("Impossible de consigner l'événement d'audit 2FA: %s", exc)


def _admin_home_url():
    admin_slug = getattr(settings, 'DJANGO_ADMIN_URL', 'shield-ops-gateway').strip('/')
    if not admin_slug:
        admin_slug = 'shield-ops-gateway'
    return f"/{admin_slug}/"


def _safe_redirect_url(url, request):
    """
    Assure la redirection sécurisée vers une URL interne valide (CWE-601).
    Élimine les attaques Open Redirect (ex: ?next=https://evil.com ou //evil.com).
    """
    if url and url_has_allowed_host_and_scheme(
        url=url,
        allowed_hosts={request.get_host()},
        require_https=request.is_secure(),
    ):
        return url
    return _admin_home_url()


@login_required
def admin_2fa_verify_view(request):
    """
    Page de saisie du code 2FA TOTP ou d'un code de secours.
    Accessible uniquement après validation du mot de passe primaire.
    """
    user = request.user
    if not (user.is_staff or user.is_superuser):
        return redirect('/')

    profile = getattr(user, 'profile', None)
    if not profile or not profile.is_two_factor_enabled:
        # Si le 2FA n'est pas activé, rediriger vers la configuration ou l'accueil
        if getattr(settings, 'ADMIN_ENFORCE_2FA', False):
            return redirect('admin-2fa-setup')
        request.session['admin_2fa_verified_user_id'] = user.id
        next_url = _safe_redirect_url(request.GET.get('next'), request)
        return redirect(next_url)

    # Si déjà vérifié pour cette session
    if request.session.get('admin_2fa_verified_user_id') == user.id:
        next_url = _safe_redirect_url(request.GET.get('next'), request)
        return redirect(next_url)

    client_ip = get_client_ip(request)
    fail_key = f"{_2FA_FAIL_PREFIX}{user.id}"
    failures = cache.get(fail_key, 0)
    raw_next = request.POST.get('next') or request.GET.get('next')
    next_url = _safe_redirect_url(raw_next, request)

    if failures >= _2FA_MAX_FAILURES:
        security_logger.warning(
            "[ADMIN_2FA_LOCKED] Verrouillage temporaire 2FA pour l'utilisateur %s (ip=%s, echecs=%s)",
            user.username, client_ip, failures,
        )
        error_msg = "Trop de tentatives échouées. Par sécurité, l'accès est bloqué pendant 5 minutes."
        return render(request, 'admin/2fa_verify.html', {
            'locked': True,
            'error': error_msg,
            'user': user,
            'next': next_url,
        }, status=429)

    error = None
    if request.method == 'POST':
        code = str(request.POST.get('otp_code', '')).strip().upper()

        if not code:
            error = "Veuillez saisir votre code d'authentification à 6 chiffres ou un code de secours."
        else:
            # 1. Tentative de validation TOTP standard (avec anti-rejeu RFC 6238 §5.2)
            is_valid_totp = False
            if len(code) == 6 and code.isdigit():
                is_valid_totp = verify_totp_code(profile.two_factor_secret, code, user_id=user.id)

            if is_valid_totp:
                cache.delete(fail_key)
                # Rotation de clé de session lors de l'élévation 1FA -> 2FA (CWE-384)
                request.session.cycle_key()
                request.session['admin_2fa_verified_user_id'] = user.id
                request.session['admin_2fa_verified_at'] = int(time.time())
                security_logger.info(
                    "[ADMIN_2FA_SUCCESS] Validation 2FA TOTP réussie pour %s (ip=%s)",
                    user.username, client_ip,
                )
                return HttpResponseRedirect(next_url)

            # 2. Tentative avec code de secours (8 caractères)
            is_valid_backup, updated_codes = verify_and_consume_backup_code(
                code, profile.two_factor_backup_codes
            )
            if is_valid_backup:
                profile.two_factor_backup_codes = updated_codes
                profile.save(update_fields=['two_factor_backup_codes', 'updated_at'])
                cache.delete(fail_key)
                # Rotation de clé de session lors de l'élévation 1FA -> 2FA (CWE-384)
                request.session.cycle_key()
                request.session['admin_2fa_verified_user_id'] = user.id
                request.session['admin_2fa_verified_at'] = int(time.time())
                remaining = len(updated_codes)
                security_logger.warning(
                    "[ADMIN_2FA_BACKUP_USED] Code de secours utilisé par %s. Restants: %s (ip=%s)",
                    user.username, remaining, client_ip,
                )
                _record_audit_event(
                    user,
                    AuditLogAction.ADMIN_LOGIN_SUCCESS,
                    f"Validation 2FA via code de secours pour {user.username} (codes restants: {remaining}, ip={client_ip}).",
                )
                messages.warning(
                    request,
                    f"Code de secours consommé avec succès. Il vous reste {remaining} code(s) de secours.",
                )
                return HttpResponseRedirect(next_url)

            # Échec : incrémenter compteur
            failures += 1
            cache.set(fail_key, failures, timeout=_2FA_LOCKOUT_SECONDS)
            security_logger.warning(
                "[ADMIN_2FA_FAILED] Code 2FA incorrect pour %s (ip=%s, tentative=%s/%s)",
                user.username, client_ip, failures, _2FA_MAX_FAILURES,
            )
            error = f"Code invalide ou expiré. Tentative {failures}/{_2FA_MAX_FAILURES} avant verrouillage temporaire."

    return render(request, 'admin/2fa_verify.html', {
        'error': error,
        'user': user,
        'next': next_url,
        'has_backup_codes': bool(profile.two_factor_backup_codes),
    })


@login_required
@throttle_operator_action(max_requests=20, window_seconds=300, prefix='admin_2fa_setup')
def admin_2fa_setup_view(request):
    """
    Page de configuration du 2FA TOTP pour un administrateur.
    Affiche la clé secrète, l'URI otpauth, et génère les codes de secours à la confirmation.
    Sécurité critique (CWE-287) :
    - Si le 2FA est déjà activé et que la session n'est pas encore vérifiée en 2FA,
      bloque immédiatement et redirige vers la validation 2FA (interdit tout écrasement).
    - Si le 2FA est déjà activé sur une session vérifiée, interdit l'écrasement silencieux :
      l'administrateur doit d'abord le désactiver avec mot de passe + code TOTP actuel.
    """
    user = request.user
    if not (user.is_staff or user.is_superuser):
        return redirect('/')

    profile = getattr(user, 'profile', None)
    if not profile:
        from .models import UserProfile
        profile, _ = UserProfile.objects.get_or_create(user=user)

    # Défense en profondeur contre le contournement 2FA par écrasement de secret (CWE-287)
    if profile.is_two_factor_enabled and request.session.get('admin_2fa_verified_user_id') != user.id:
        security_logger.warning(
            "[ADMIN_2FA_SETUP_BYPASS_BLOCKED] Tentative d'accès non vérifié à /2fa/setup/ par %s (ip=%s)",
            user.username, get_client_ip(request),
        )
        return redirect('admin-2fa-verify')

    raw_next = request.POST.get('next') or request.GET.get('next')
    next_url = _safe_redirect_url(raw_next, request)
    staged_secret_key = f"staged_2fa_secret:{user.id}"
    staged_codes_key = f"staged_2fa_codes:{user.id}"

    # Récupérer ou générer un secret temporaire pour la session de configuration
    staged_secret = cache.get(staged_secret_key)
    plain_backup_codes = cache.get(f"{staged_codes_key}:plain")
    hashed_backup_codes = cache.get(f"{staged_codes_key}:hashed")

    if not staged_secret or not plain_backup_codes:
        staged_secret = generate_totp_secret()
        plain_backup_codes, hashed_backup_codes = generate_backup_codes(count=8)
        cache.set(staged_secret_key, staged_secret, timeout=900)
        cache.set(f"{staged_codes_key}:plain", plain_backup_codes, timeout=900)
        cache.set(f"{staged_codes_key}:hashed", hashed_backup_codes, timeout=900)

    totp_uri = get_totp_uri(staged_secret, user.username)
    error = None
    setup_complete = False

    if request.method == 'POST':
        action = request.POST.get('action')
        if action == 'confirm':
            if profile.is_two_factor_enabled:
                error = "La double authentification est déjà active sur ce compte. Désactivez-la d'abord avec votre mot de passe et code actuel avant de la reconfigurer."
            else:
                code = str(request.POST.get('otp_code', '')).strip()
                if verify_totp_code(staged_secret, code, user_id=user.id):
                    profile.enable_two_factor(staged_secret, hashed_backup_codes)
                    request.session.cycle_key()
                    request.session['admin_2fa_verified_user_id'] = user.id
                    request.session['admin_2fa_verified_at'] = int(time.time())
                    cache.delete(staged_secret_key)
                    cache.delete(f"{staged_codes_key}:plain")
                    cache.delete(f"{staged_codes_key}:hashed")
                    client_ip = get_client_ip(request)
                    security_logger.info("[ADMIN_2FA_ENABLED] 2FA activé avec succès pour %s (ip=%s)", user.username, client_ip)
                    _record_audit_event(
                        user,
                        AuditLogAction.ADMIN_2FA_ENABLED,
                        f"Double authentification TOTP activée pour {user.username} (ip={client_ip}).",
                    )
                    setup_complete = True
                else:
                    error = "Le code de confirmation est invalide. Vérifiez l'heure de votre appareil et réessayez."

    return render(request, 'admin/2fa_setup.html', {
        'secret': staged_secret,
        'totp_uri': totp_uri,
        'plain_backup_codes': plain_backup_codes,
        'error': error,
        'setup_complete': setup_complete,
        'is_already_enabled': profile.is_two_factor_enabled,
        'next': next_url,
        'admin_home': _admin_home_url(),
    })


@login_required
@require_http_methods(["POST"])
@throttle_operator_action(max_requests=5, window_seconds=300, prefix='admin_2fa_disable')
def admin_2fa_disable_view(request):
    """
    Désactive le 2FA après vérification stricte de la session 2FA, du mot de passe et d'un code TOTP.
    Protégé par rate-limiting anti-brute force (CWE-307) et consigné dans AuditLog (CWE-778).
    """
    user = request.user
    if not (user.is_staff or user.is_superuser):
        return redirect('/')

    profile = getattr(user, 'profile', None)
    if not profile or not profile.is_two_factor_enabled:
        return redirect(_admin_home_url())

    if request.session.get('admin_2fa_verified_user_id') != user.id:
        return redirect('admin-2fa-verify')

    password = request.POST.get('password', '')
    code = request.POST.get('otp_code', '').strip()

    if not user.check_password(password):
        messages.error(request, "Mot de passe administrateur incorrect.")
        return redirect('admin-2fa-setup')

    if not verify_totp_code(profile.two_factor_secret, code, user_id=user.id):
        messages.error(request, "Code de validation 2FA incorrect.")
        return redirect('admin-2fa-setup')

    client_ip = get_client_ip(request)
    profile.disable_two_factor()
    request.session.pop('admin_2fa_verified_user_id', None)
    request.session.pop('admin_2fa_verified_at', None)
    security_logger.warning("[ADMIN_2FA_DISABLED] 2FA désactivé pour %s (ip=%s)", user.username, client_ip)
    _record_audit_event(
        user,
        AuditLogAction.ADMIN_2FA_DISABLED,
        f"Double authentification TOTP désactivée pour {user.username} (ip={client_ip}).",
    )
    messages.success(request, "La double authentification a été désactivée.")
    return redirect(_admin_home_url())
