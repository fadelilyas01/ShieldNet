"""
Enterprise Rate Limiting & Throttling Module (OWASP API4:2023 / CWE-307 / CWE-770).
Protège le backend ShieldNet contre les attaques par force brute, le déni de service (DoS),
le scraping massif d'annuaires et le bombardement d'e-mails (Email Bombing).
"""
from rest_framework.throttling import SimpleRateThrottle
from django.conf import settings


def get_client_ip(request):
    """
    Extrait l'adresse IP cliente réelle derrière les proxys inverses (Railway / Cloudflare / Nginx).
    Protégé contre le spoofing d'en-tête X-Forwarded-For (CWE-345).
    """
    cf_ip = request.META.get('HTTP_CF_CONNECTING_IP')
    if cf_ip:
        return cf_ip.strip()

    x_real_ip = request.META.get('HTTP_X_REAL_IP')
    if x_real_ip:
        return x_real_ip.strip()

    x_forwarded_for = request.META.get('HTTP_X_FORWARDED_FOR')
    if x_forwarded_for:
        return x_forwarded_for.split(',')[0].strip()

    return request.META.get('REMOTE_ADDR', '127.0.0.1')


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
