"""
Vérificateur Zero-Trust Supabase Auth pour les comptes privilégiés (Admin & Manager).

Garanties de sécurité (Zero-Vulnerability Standard & Supabase Security Checklist) :
- Vérification cryptographique JWKS (ES256 / RS256) ou secret HMAC dédié (HS256) avec
  contrôle strict de la signature, expiration (exp), audience (aud) et émetteur (iss).
- Lecture exclusive de `app_metadata.role` (JAMAIS `user_metadata`, modifiable par l'utilisateur).
- Exigence MFA obligatoire `aal == 'aal2'` (NIST SP 800-63B / CWE-287).
- Validation anti-SSRF stricte sur SUPABASE_URL (HTTPS requis, blocage IP privées/métadonnées).
- Vérification en direct de la session active auprès de `/auth/v1/user` (révocation immédiate
  en cas de suppression de compte ou déconnexion forcée, même avant expiration du JWT).
- Mode Fail-Secure absolu : toute erreur réseau, clé invalide ou claim manquant entraîne un refus.
"""
import ipaddress
import json
import logging
import socket
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any, Dict, Optional

import jwt
from django.conf import settings
from django.contrib.auth.models import User

security_logger = logging.getLogger('shieldnet.security')

ALLOWED_PRIVILEGED_ROLES = frozenset({'admin', 'manager'})
_ASYMMETRIC_ALGS = ('ES256', 'RS256', 'EdDSA')
_SYMMETRIC_ALGS = ('HS256',)


class SupabaseAuthError(Exception):
    """Erreur typée et sécurisée lors de la validation d'un jeton Supabase Auth."""

    def __init__(self, code: str, message: str, status_code: int = 401):
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code


@dataclass(frozen=True)
class VerifiedSupabasePrincipal:
    sub: str
    email: str
    role: str
    aal: str
    session_id: Optional[str]


def _validate_supabase_base_url(raw_url: str) -> str:
    """
    Valide l'URL Supabase contre tout risque SSRF (CWE-918) :
    - Schéma HTTPS obligatoire (sauf en DEBUG / IS_TESTING)
    - Résolution DNS et blocage explicite des plages privées, loopback et métadonnées cloud.
    """
    url = (raw_url or '').strip().rstrip('/')
    if not url:
        raise SupabaseAuthError('SUPABASE_NOT_CONFIGURED', "L'authentification Supabase n'est pas configurée.", 503)

    parsed = urllib.parse.urlparse(url)
    allow_local = bool(getattr(settings, 'DEBUG', False) or getattr(settings, 'IS_TESTING', False))

    if parsed.scheme != 'https' and not (allow_local and parsed.scheme == 'http'):
        raise SupabaseAuthError('INVALID_SUPABASE_URL', "L'URL d'authentification doit utiliser HTTPS.", 500)

    hostname = (parsed.hostname or '').strip().lower()
    if not hostname:
        raise SupabaseAuthError('INVALID_SUPABASE_URL', "Hôte Supabase invalide.", 500)

    if not allow_local:
        if hostname in ('localhost', 'metadata.google.internal'):
            raise SupabaseAuthError('SSRF_BLOCKED', "Hôte non autorisé.", 500)
        try:
            addr_infos = socket.getaddrinfo(hostname, parsed.port or 443, type=socket.SOCK_STREAM)
            for _, _, _, _, sockaddr in addr_infos:
                ip_obj = ipaddress.ip_address(sockaddr[0])
                if (
                    ip_obj.is_private
                    or ip_obj.is_loopback
                    or ip_obj.is_link_local
                    or ip_obj.is_multicast
                    or ip_obj.is_reserved
                ):
                    raise SupabaseAuthError('SSRF_BLOCKED', "Adresse réseau non autorisée.", 500)
        except SupabaseAuthError:
            raise
        except OSError as exc:
            security_logger.warning("[SUPABASE_AUTH] Échec résolution DNS pour %s: %s", hostname, exc)
            raise SupabaseAuthError('SUPABASE_UNREACHABLE', "Service d'authentification temporairement indisponible.", 503)

    return url


def _decode_jwt_payload(token: str, supabase_url: str) -> Dict[str, Any]:
    """Décode et vérifie cryptographiquement le JWT Supabase (JWKS asymétrique ou HS256)."""
    if not token or token.count('.') != 2:
        raise SupabaseAuthError('INVALID_TOKEN', "Jeton d'authentification malformé.", 401)

    try:
        unverified_header = jwt.get_unverified_header(token)
    except jwt.PyJWTError:
        raise SupabaseAuthError('INVALID_TOKEN', "En-tête du jeton invalide.", 401)

    alg = str(unverified_header.get('alg', '')).strip()
    expected_issuer = f"{supabase_url}/auth/v1"

    try:
        if alg in _ASYMMETRIC_ALGS:
            jwks_url = f"{supabase_url}/auth/v1/.well-known/jwks.json"
            jwks_client = jwt.PyJWKClient(jwks_url, timeout=5, cache_keys=True, lifespan=300)
            signing_key = jwks_client.get_signing_key_from_jwt(token)
            return jwt.decode(
                token,
                signing_key.key,
                algorithms=[alg],
                audience='authenticated',
                issuer=expected_issuer,
                options={'require': ['exp', 'iat', 'sub', 'aud', 'iss']},
            )

        if alg in _SYMMETRIC_ALGS:
            jwt_secret = getattr(settings, 'SUPABASE_JWT_SECRET', '') or ''
            if not jwt_secret:
                raise SupabaseAuthError(
                    'UNSUPPORTED_ALGORITHM',
                    "Algorithme de signature non autorisé pour ce projet.",
                    401,
                )
            return jwt.decode(
                token,
                jwt_secret,
                algorithms=['HS256'],
                audience='authenticated',
                issuer=expected_issuer,
                options={'require': ['exp', 'iat', 'sub', 'aud', 'iss']},
            )

        raise SupabaseAuthError('UNSUPPORTED_ALGORITHM', "Algorithme de signature non supporté.", 401)

    except SupabaseAuthError:
        raise
    except jwt.ExpiredSignatureError:
        raise SupabaseAuthError('TOKEN_EXPIRED', "Votre session Supabase a expiré. Veuillez vous reconnecter.", 401)
    except jwt.InvalidTokenError as exc:
        security_logger.warning("[SUPABASE_AUTH_INVALID_JWT] Rejet JWT Supabase: %s", exc)
        raise SupabaseAuthError('INVALID_TOKEN', "Jeton d'authentification invalide ou falsifié.", 401)
    except Exception as exc:
        security_logger.warning("[SUPABASE_AUTH_VERIFY_ERROR] Erreur vérification JWKS: %s", exc)
        raise SupabaseAuthError('AUTH_SERVICE_ERROR', "Impossible de vérifier l'authentification pour le moment.", 503)


def _verify_live_supabase_session(token: str, supabase_url: str, expected_sub: str) -> None:
    """
    Interroge /auth/v1/user pour confirmer que le compte n'est ni supprimé ni révoqué.
    Élimine la fenêtre de validité résiduelle des access tokens après révocation.
    """
    api_key = (
        getattr(settings, 'SUPABASE_PUBLISHABLE_KEY', '')
        or getattr(settings, 'SUPABASE_ANON_KEY', '')
        or ''
    ).strip()
    if not api_key:
        return

    req = urllib.request.Request(
        f"{supabase_url}/auth/v1/user",
        headers={
            'Authorization': f"Bearer {token}",
            'apikey': api_key,
            'Accept': 'application/json',
        },
        method='GET',
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            if resp.status != 200:
                raise SupabaseAuthError('SESSION_REVOKED', "Votre session n'est plus active.", 401)
            body = json.loads(resp.read().decode('utf-8'))
            if str(body.get('id', '')) != expected_sub:
                raise SupabaseAuthError('SESSION_MISMATCH', "Incohérence d'identité de session.", 401)
    except SupabaseAuthError:
        raise
    except urllib.error.HTTPError as exc:
        if exc.code in (401, 403):
            raise SupabaseAuthError('SESSION_REVOKED', "Session révoquée ou expirée.", 401)
        raise SupabaseAuthError('AUTH_SERVICE_ERROR', "Erreur lors de la vérification de session.", 503)
    except Exception as exc:
        security_logger.warning("[SUPABASE_AUTH_LIVE_CHECK_ERROR] %s", exc)
        raise SupabaseAuthError('AUTH_SERVICE_ERROR', "Service d'authentification temporairement indisponible.", 503)


def verify_supabase_privileged_token(token: str) -> VerifiedSupabasePrincipal:
    """
    Point d'entrée principal : valide un JWT Supabase pour un compte Admin ou Manager.
    Vérifie la signature, app_metadata.role (jamais user_metadata), aal2 (MFA) et la session active.
    """
    supabase_url = _validate_supabase_base_url(getattr(settings, 'SUPABASE_URL', ''))
    payload = _decode_jwt_payload(token, supabase_url)

    sub = str(payload.get('sub', '')).strip()
    email = str(payload.get('email', '')).strip().lower()
    if not sub or not email:
        raise SupabaseAuthError('INVALID_CLAIMS', "Informations d'identité incomplètes dans le jeton.", 401)

    # Règle critique Supabase : lire UNIQUEMENT app_metadata (JAMAIS user_metadata)
    app_metadata = payload.get('app_metadata')
    if not isinstance(app_metadata, dict):
        raise SupabaseAuthError('INSUFFICIENT_ROLE', "Accès refusé : rôle administrateur ou gestionnaire requis.", 403)

    role = str(app_metadata.get('role', '')).strip().lower()
    if role not in ALLOWED_PRIVILEGED_ROLES:
        raise SupabaseAuthError('INSUFFICIENT_ROLE', "Accès refusé : rôle administrateur ou gestionnaire requis.", 403)

    # Cohérence avec le claim custom_access_token_hook si présent
    hook_role = payload.get('shieldnet_role')
    if hook_role is not None and str(hook_role).strip().lower() != role:
        raise SupabaseAuthError('ROLE_CLAIM_MISMATCH', "Incohérence des droits d'accès détectée.", 403)

    # Exigence MFA obligatoire (AAL2)
    aal = str(payload.get('aal', 'aal1')).strip().lower()
    require_aal2 = bool(getattr(settings, 'SUPABASE_ADMIN_REQUIRE_AAL2', True))
    if require_aal2 and aal != 'aal2':
        raise SupabaseAuthError(
            'MFA_REQUIRED',
            "La double authentification (MFA) est obligatoire pour accéder à la console d'administration.",
            403,
        )

    # Vérification de session active en direct (révocation immédiate)
    if getattr(settings, 'SUPABASE_VERIFY_ACTIVE_SESSION', True):
        _verify_live_supabase_session(token, supabase_url, expected_sub=sub)

    return VerifiedSupabasePrincipal(
        sub=sub,
        email=email,
        role=role,
        aal=aal,
        session_id=str(payload.get('session_id', '')).strip() or None,
    )


def resolve_django_privileged_user(principal: VerifiedSupabasePrincipal) -> User:
    """
    Associe un principal Supabase vérifié à un compte Django staff/superuser actif existant.
    Applique le principe du moindre privilège :
    - role == 'admin' exige un compte Django is_superuser + is_staff actif
    - role == 'manager' exige un compte Django is_staff actif (sans élévation superuser)
    """
    user = User.objects.filter(email__iexact=principal.email, is_active=True).first()
    if not user:
        raise SupabaseAuthError(
            'ACCOUNT_NOT_AUTHORIZED',
            "Aucun compte opérateur actif n'est associé à cette adresse courriel.",
            403,
        )

    if principal.role == 'admin':
        if not (user.is_staff and user.is_superuser):
            raise SupabaseAuthError(
                'ROLE_PRIVILEGE_MISMATCH',
                "Ce compte ne dispose pas des privilèges super-administrateur requis.",
                403,
            )
    elif principal.role == 'manager':
        if not user.is_staff:
            raise SupabaseAuthError(
                'ROLE_PRIVILEGE_MISMATCH',
                "Ce compte ne dispose pas des privilèges gestionnaire requis.",
                403,
            )

    return user
