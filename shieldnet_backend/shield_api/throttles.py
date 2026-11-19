"""
Enterprise Rate Limiting & Throttling Module (OWASP API4:2023 / CWE-307 / CWE-770).
Protège le backend ShieldNet contre les attaques par force brute, le déni de service (DoS),
le scraping massif d'annuaires et le bombardement d'e-mails (Email Bombing).
"""
from rest_framework.throttling import SimpleRateThrottle
from django.conf import settings
import ipaddress


def _parse_ip(ip_str):
    """Parse strictement une adresse IP ; renvoie None si la valeur est invalide."""
    if not ip_str:
        return None
    try:
        return ipaddress.ip_address(ip_str.strip())
    except ValueError:
        return None


def _is_trusted_proxy(ip_str):
    """
    Vérifie si une adresse IP appartient explicitement à la liste TRUSTED_PROXIES.
    Aucune confiance implicite n'est accordée aux plages privées : la liste est
    la seule source d'autorité (configurable par variable d'environnement).
    """
    ip = _parse_ip(ip_str)
    if ip is None:
        return False
    for tp in getattr(settings, 'TRUSTED_PROXIES', set()):
        try:
            if '/' in tp:
                if ip in ipaddress.ip_network(tp, strict=False):
                    return True
            elif ip == ipaddress.ip_address(tp):
                return True
        except ValueError:
            continue
    return False


def get_client_ip(request):
    """
    Extrait l'adresse IP cliente réelle sans permettre l'usurpation (CWE-290 / CWE-348).

    Règles :
    1. Si l'émetteur direct (REMOTE_ADDR) n'est pas un proxy de confiance, REMOTE_ADDR
       est la seule valeur retenue ; tous les en-têtes de délégation sont ignorés.
    2. CF-Connecting-IP n'est lu que si TRUST_CLOUDFLARE_HEADER est activé (application
       réellement servie derrière Cloudflare). Sinon, un client pourrait l'injecter et
       le proxy de la plateforme le transmettrait tel quel.
    3. X-Forwarded-For est parcouru de droite à gauche : la première adresse qui n'est
       pas un proxy de confiance est celle ajoutée par notre propre proxy. Les entrées
       de gauche sont fournies par le client et ne sont jamais utilisées.
    4. X-Real-IP est ignoré (en-tête non normalisé, transmis sans contrôle par certains proxies).
    """
    remote_addr = request.META.get('REMOTE_ADDR', '')
    remote_ip = _parse_ip(remote_addr)
    fallback = str(remote_ip) if remote_ip else '0.0.0.0'

    if not _is_trusted_proxy(remote_addr):
        return fallback

    if getattr(settings, 'TRUST_CLOUDFLARE_HEADER', False):
        cf_ip = _parse_ip(request.META.get('HTTP_CF_CONNECTING_IP', ''))
        if cf_ip is not None:
            return str(cf_ip)

    x_forwarded_for = request.META.get('HTTP_X_FORWARDED_FOR', '')
    if x_forwarded_for:
        for entry in reversed(x_forwarded_for.split(',')):
            candidate = _parse_ip(entry)
            if candidate is None:
                # Entrée malformée dans la chaîne : arrêt fail-secure sur REMOTE_ADDR
                return fallback
            if not _is_trusted_proxy(str(candidate)):
                return str(candidate)

    return fallback


class BaseSecurityThrottle(SimpleRateThrottle):
    """
    Classe de base pour le contrôle de débit unifié (Anonyme + Authentifié).
    En environnement de test unitaire (IS_TESTING), le throttle n'interrompt pas la suite.
    """
    def allow_request(self, request, view):
        if getattr(settings, 'IS_TESTING', False):
            return True
        return super().allow_request(request, view)

    def get_rate(self):
        """
        Récupère le taux depuis REST_FRAMEWORK['DEFAULT_THROTTLE_RATES']
        avec repli sur l'attribut de classe `rate`.
        """
        if getattr(self, 'scope', None) and self.scope in self.THROTTLE_RATES:
            return self.THROTTLE_RATES[self.scope]
        return getattr(self, 'rate', '60/minute')

    def get_ident(self, request):
        return get_client_ip(request)


class SensitiveAuthThrottle(BaseSecurityThrottle):
    """
    Protection anti-brute force sur l'authentification (Login, OAuth, Password Change).
    Cadencé à 10 tentatives / minute par IP ou par utilisateur.
    """
    scope = 'sensitive_auth'
    rate = '10/minute'

    def get_cache_key(self, request, view):
        if request.user and request.user.is_authenticated:
            ident = f"user_{request.user.pk}"
        else:
            ident = f"ip_{self.get_ident(request)}"
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class SensitiveOtpThrottle(BaseSecurityThrottle):
    """
    Protection anti-bombardement d'e-mails et brute-force de codes OTP.
    Cadencé à 5 requêtes / minute.
    """
    scope = 'sensitive_otp'
    rate = '5/minute'

    def get_cache_key(self, request, view):
        email = ''
        if hasattr(request, 'data') and isinstance(request.data, dict):
            email = str(request.data.get('email', '')).strip().lower()

        if email:
            ident = f"email_{email}"
        elif request.user and request.user.is_authenticated:
            ident = f"user_{request.user.pk}"
        else:
            ident = f"ip_{self.get_ident(request)}"
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class SensitiveRegisterThrottle(BaseSecurityThrottle):
    """
    Protection contre la création massive de comptes automatisés (Sybil / Botnet Attack).
    Cadencé à 5 inscriptions / minute par IP.
    """
    scope = 'sensitive_register'
    rate = '5/minute'

    def get_cache_key(self, request, view):
        return self.cache_format % {'scope': self.scope, 'ident': f"ip_{self.get_ident(request)}"}


class StrictReportSubmissionThrottle(BaseSecurityThrottle):
    """
    Limiteur de débit strict anti-pollution de la réputation :
    Max 15 signalements / heure par utilisateur ou par IP.
    """
    scope = 'strict_report'
    rate = '15/hour'

    def get_cache_key(self, request, view):
        if request.user and request.user.is_authenticated:
            ident = f"user_{request.user.pk}"
        else:
            ident = f"ip_{self.get_ident(request)}"
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class PhoneCheckThrottle(BaseSecurityThrottle):
    """
    Protection anti-scraping / moissonnage d'annuaire téléphonique :
    Max 60 vérifications / minute.
    """
    scope = 'phone_check'
    rate = '60/minute'

    def get_cache_key(self, request, view):
        if request.user and request.user.is_authenticated:
            ident = f"user_{request.user.pk}"
        else:
            ident = f"ip_{self.get_ident(request)}"
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class BatchPhoneCheckThrottle(BaseSecurityThrottle):
    """
    Protection contre l'exfiltration groupée :
    Max 10 requêtes de lot / minute (soit 1 000 numéros max par minute).
    """
    scope = 'batch_phone_check'
    rate = '10/minute'

    def get_cache_key(self, request, view):
        if request.user and request.user.is_authenticated:
            ident = f"user_{request.user.pk}"
        else:
            ident = f"ip_{self.get_ident(request)}"
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class AIDiagnosticThrottle(BaseSecurityThrottle):
    """
    Protection des ressources de calcul d'intelligence artificielle :
    Max 10 diagnostics / minute par utilisateur ou par IP.
    """
    scope = 'ai_diagnose'
    rate = '10/minute'

    def get_cache_key(self, request, view):
        if request.user and request.user.is_authenticated:
            ident = f"user_{request.user.pk}"
        else:
            ident = f"ip_{self.get_ident(request)}"
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class HoneypotThrottle(BaseSecurityThrottle):
    """
    Protection contre le déni de service et saturation de la table AuditLog par le piège honeypot :
    Max 10 requêtes / minute par IP.
    """
    scope = 'honeypot'
    rate = '10/minute'

    def get_cache_key(self, request, view):
        return self.cache_format % {'scope': self.scope, 'ident': f"ip_{self.get_ident(request)}"}


class AdminLoginThrottle(BaseSecurityThrottle):
    """
    Protection anti-brute force stricte sur l'interface d'administration Django :
    Max 5 tentatives / minute par IP.
    """
    scope = 'admin_login'
    rate = '5/minute'

    def get_cache_key(self, request, view):
        return self.cache_format % {'scope': self.scope, 'ident': f"ip_{self.get_ident(request)}"}

