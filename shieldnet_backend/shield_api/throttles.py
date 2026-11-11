"""
Enterprise Rate Limiting & Throttling Module (OWASP API4:2023 / CWE-307 / CWE-770).
Protège le backend ShieldNet contre les attaques par force brute, le déni de service (DoS),
le scraping massif d'annuaires et le bombardement d'e-mails (Email Bombing).
"""
from rest_framework.throttling import SimpleRateThrottle
from django.conf import settings
import ipaddress


def _is_trusted_proxy(ip_str):
    """Vérifie si une adresse IP correspond à un proxy inverse de confiance."""
    if not ip_str:
        return False
    try:
        ip = ipaddress.ip_address(ip_str)
        if ip.is_loopback or ip.is_private:
            return True
        trusted_proxies = getattr(settings, 'TRUSTED_PROXIES', set())
        for tp in trusted_proxies:
            try:
                if '/' in tp:
                    if ip in ipaddress.ip_network(tp, strict=False):
                        return True
                elif ip == ipaddress.ip_address(tp):
                    return True
            except ValueError:
                continue
    except ValueError:
        return False
    return False


def get_client_ip(request):
    """
    Extrait l'adresse IP cliente réelle de manière rigoureuse (CWE-290 / CWE-345).
    Ne fait confiance aux en-têtes de délégation (CF-Connecting-IP, X-Real-IP, X-Forwarded-For)
    QUE SI l'émetteur direct (REMOTE_ADDR) est un proxy de confiance validé.
    À défaut, utilise strictement REMOTE_ADDR pour éliminer tout spoofing d'IP.
    """
    remote_addr = request.META.get('REMOTE_ADDR', '127.0.0.1')

    if _is_trusted_proxy(remote_addr):
        cf_ip = request.META.get('HTTP_CF_CONNECTING_IP')
        if cf_ip:
            candidate = cf_ip.strip()
            try:
                ipaddress.ip_address(candidate)
                return candidate
            except ValueError:
                pass

        x_real_ip = request.META.get('HTTP_X_REAL_IP')
        if x_real_ip:
            candidate = x_real_ip.strip()
            try:
                ipaddress.ip_address(candidate)
                return candidate
            except ValueError:
                pass

        x_forwarded_for = request.META.get('HTTP_X_FORWARDED_FOR')
        if x_forwarded_for:
            candidate = x_forwarded_for.split(',')[0].strip()
            try:
                ipaddress.ip_address(candidate)
                return candidate
            except ValueError:
                pass

    return remote_addr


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

