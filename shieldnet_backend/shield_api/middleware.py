import uuid
import json
import hashlib
import ipaddress
import logging
import contextvars
import re
import time
import urllib.parse
from django.conf import settings
from django.contrib.auth import logout
from django.core.cache import cache
from django.http import HttpResponse, HttpResponseForbidden, HttpResponseNotFound
from django.utils.deprecation import MiddlewareMixin
from shield_api.throttles import get_client_ip

logger = logging.getLogger('shieldnet.middleware')
security_logger = logging.getLogger('shieldnet.security')

# Context variable to hold the correlation ID per async/sync execution thread
_correlation_id_ctx = contextvars.ContextVar('correlation_id', default='-')


def get_current_correlation_id():
    """Returns the current request's correlation ID or '-'."""
    return _correlation_id_ctx.get()


class CorrelationIdLogFilter(logging.Filter):
    """
    Logging filter that injects the current request correlation ID into log records.
    """
    def filter(self, record):
        record.request_id = get_current_correlation_id()
        return True


class EmbeddedWAFMiddleware(MiddlewareMixin):
    """
    Embedded In-App Web Application Firewall (Zero-Cost Defense-in-Depth).
    Protects against automated bot scanners, path traversal, exploit probes,
    and malicious injection payloads directly at the application boundary.
    """

    JAIL_PREFIX = 'waf:jail:'
    STRIKE_PREFIX = 'waf:strike:'
    JAIL_DURATION_SECONDS = 1800  # 30 minutes quarantine
    STRIKE_EXPIRY_SECONDS = 300   # 5 minutes strike window
    MAX_STRIKES_BEFORE_JAIL = 3

    # High-confidence exploit scanner probes that trigger an immediate jail or strike
    PROBE_PATTERNS = (
        '/.env', '/.git', '/.aws', '/.ssh', '/.vscode', '/.ds_store',
        '/wp-admin', '/wp-login', '/xmlrpc.php', '/phpmyadmin',
        '/eval-stdin.php', '/cgi-bin', '/actuator', '/solr',
        '/telescope', '/vendor/phpunit', '/debug/default/view',
        'web.config', '/config.json', '/credentials'
    )

    # Automated vulnerability scanners / exploit tool User-Agents
    MALICIOUS_USER_AGENTS = (
        'sqlmap', 'nikto', 'masscan', 'nuclei', 'dirbuster',
        'acunetix', 'gobuster', 'wpscan', 'zgrab', 'nmap',
        'fuzzdb', 'havij', 'pangolin', 'hydra'
    )

    # Signatures haute confiance : Path Traversal, XSS, SQLi (classique & blind), SSTI, JNDI
    SUSPICIOUS_QUERY_PATTERNS = re.compile(
        r'(\.\./|\.\.\\|%2e%2e|%00|\x00|'
        r'<script|javascript:|onerror\s*=|onload\s*=|'
        r'union\s+(?:all\s+)?select|'
        r'information_schema\.|pg_sleep\s*\(|benchmark\s*\(|sleep\s*\(\s*\d|'
        r'waitfor\s+delay|xp_cmdshell|load_file\s*\(|into\s+outfile|'
        r"'\s+or\s+'?1'?\s*=\s*'?1|"
        r'\$\{jndi:)',
        re.IGNORECASE
    )

    # Signatures haute confiance pour les corps POST/PUT/PATCH (zéro faux positif sur mots de passe)
    SUSPICIOUS_BODY_PATTERNS = re.compile(
        r'(\x00|<script\b|javascript:|'
        r'union\s+(?:all\s+)?select\b|'
        r'information_schema\.|pg_sleep\s*\(|benchmark\s*\(|waitfor\s+delay|'
        r'xp_cmdshell|load_file\s*\(|into\s+outfile|'
        r"'\s+or\s+'?1'?\s*=\s*'?1\s*(?:--|#)|"
        r'\$\{jndi:)',
        re.IGNORECASE
    )

    # Routes de webhooks signés cryptographiquement (le corps brut est vérifié par HMAC)
    BODY_INSPECT_EXEMPT_PREFIXES = (
        '/api/v1/support/webhook/',
    )

    def process_request(self, request):
        # Allow testing mode bypass unless testing the WAF specifically
        if getattr(settings, 'IS_TESTING', False) and not getattr(request, '_test_waf', False):
            return None

        client_ip = get_client_ip(request)

        # 1. IP Quarantine / Jail Check
        jail_key = f"{self.JAIL_PREFIX}{client_ip}"
        if cache.get(jail_key):
            security_logger.warning(
                f"[WAF_BLOCKED] Rejet requete IP bannie : {client_ip} sur {request.path}"
            )
            return HttpResponseForbidden(
                json.dumps({
                    "error": "Accès temporairement suspendu par le pare-feu applicatif.",
                    "code": "WAF_IP_BLOCKED"
                }),
                content_type="application/json"
            )

        # 2. Malicious User-Agent Inspection
        user_agent = request.META.get('HTTP_USER_AGENT', '').lower()
        if user_agent and any(scanner in user_agent for scanner in self.MALICIOUS_USER_AGENTS):
            self._record_strike(client_ip, reason=f"Malicious User-Agent: {user_agent[:40]}", immediate_jail=True)
            return HttpResponseForbidden(
                json.dumps({
                    "error": "Requête bloquée par la politique de sécurité.",
                    "code": "WAF_AGENT_BLOCKED"
                }),
                content_type="application/json"
            )

        # 3. Trapping Exploit Probes (Sensitive non-existent path hunting)
        path_lower = request.path.lower()
        if any(probe in path_lower for probe in self.PROBE_PATTERNS):
            immediate = any(p in path_lower for p in ('/.env', '/.git', 'eval-stdin.php', '/.aws'))
            self._record_strike(client_ip, reason=f"Probe trap: {path_lower[:50]}", immediate_jail=immediate)
            return HttpResponseNotFound(
                json.dumps({
                    "error": "Ressource introuvable.",
                    "code": "RESOURCE_NOT_FOUND"
                }),
                content_type="application/json"
            )

        # 4. Query String & Double-Encoding / Null-Byte Inspection
        raw_query = request.META.get('QUERY_STRING', '')
        if raw_query:
            decoded_once = urllib.parse.unquote_plus(raw_query)
            decoded_twice = urllib.parse.unquote_plus(decoded_once)
            if (
                self.SUSPICIOUS_QUERY_PATTERNS.search(raw_query)
                or self.SUSPICIOUS_QUERY_PATTERNS.search(decoded_once)
                or self.SUSPICIOUS_QUERY_PATTERNS.search(decoded_twice)
            ):
                self._record_strike(client_ip, reason="Suspicious SQLi/XSS payload in query string")
                return HttpResponseForbidden(
                    json.dumps({
                        "error": "Paramètres non autorisés détectés.",
                        "code": "WAF_INJECTION_DETECTED"
                    }),
                    content_type="application/json"
                )

        # 5. Request Body Inspection (POST / PUT / PATCH) contre SQLi, XSS, JNDI & Null-Byte
        if (
            request.method in ('POST', 'PUT', 'PATCH')
            and not any(request.path.startswith(p) for p in self.BODY_INSPECT_EXEMPT_PREFIXES)
        ):
            raw_body = request.body or b''
            if 0 < len(raw_body) <= 65536:
                try:
                    body_text = raw_body.decode('utf-8', errors='ignore')
                    if self.SUSPICIOUS_BODY_PATTERNS.search(body_text):
                        self._record_strike(client_ip, reason=f"Suspicious SQLi/XSS payload in body on {request.path[:40]}")
                        return HttpResponseForbidden(
                            json.dumps({
                                "error": "Contenu non autorisé détecté par le pare-feu applicatif.",
                                "code": "WAF_INJECTION_DETECTED"
                            }),
                            content_type="application/json"
                        )
                except Exception:
                    pass

        return None

    def _record_strike(self, client_ip, reason, immediate_jail=False):
        """Increments strikes for an offensive IP and jails it if threshold reached."""
        strike_key = f"{self.STRIKE_PREFIX}{client_ip}"
        strikes = cache.get(strike_key, 0) + 1
        cache.set(strike_key, strikes, timeout=self.STRIKE_EXPIRY_SECONDS)

        security_logger.warning(
            f"[WAF_STRIKE] IP {client_ip} a reçu un avertissement ({strikes}/{self.MAX_STRIKES_BEFORE_JAIL}). Raison: {reason}"
        )

        if immediate_jail or strikes >= self.MAX_STRIKES_BEFORE_JAIL:
            jail_key = f"{self.JAIL_PREFIX}{client_ip}"
            cache.set(jail_key, True, timeout=self.JAIL_DURATION_SECONDS)
            security_logger.warning(
                f"[WAF_JAIL] IP {client_ip} mise en quarantaine pour {self.JAIL_DURATION_SECONDS // 60} minutes. Raison: {reason}"
            )

    @classmethod
    def is_ip_jailed(cls, client_ip: str) -> bool:
        """Verifie si une adresse IP est actuellement sous quarantaine WAF."""
        return bool(cache.get(f"{cls.JAIL_PREFIX}{client_ip}"))

    @classmethod
    def get_ip_strikes(cls, client_ip: str) -> int:
        """Retourne le nombre d'avertissements (strikes) actifs pour une IP."""
        return int(cache.get(f"{cls.STRIKE_PREFIX}{client_ip}", 0))

    @classmethod
    def unjail_ip(cls, client_ip: str) -> bool:
        """
        Retire manuellement ou programmatiquement une IP de la quarantaine WAF.
        Efface le verrou de quarantaine et le compteur de strikes associe.
        Retourne True si l'IP etait effectivement en quarantaine, False sinon.
        """
        jail_key = f"{cls.JAIL_PREFIX}{client_ip}"
        strike_key = f"{cls.STRIKE_PREFIX}{client_ip}"
        was_jailed = bool(cache.get(jail_key))
        cache.delete(jail_key)
        cache.delete(strike_key)
        if was_jailed:
            security_logger.info(f"[WAF_UNJAIL] IP {client_ip} liberee de quarantaine WAF.")
        return was_jailed


class CorrelationIdMiddleware(MiddlewareMixin):
    """
    Enterprise-Grade Distributed Tracing Middleware (CWE-778).
    Attaches an X-Request-ID to every incoming request, propagates it across
    backend logs, and returns it in the HTTP response headers.
    """

    def process_request(self, request):
        request_id = request.headers.get('X-Request-ID') or request.headers.get('X-Correlation-ID')
        if not request_id or len(request_id) > 64:
            request_id = str(uuid.uuid4())
        
        request.correlation_id = request_id
        _correlation_id_ctx.set(request_id)

    def process_response(self, request, response):
        corr_id = getattr(request, 'correlation_id', None) or get_current_correlation_id()
        if corr_id and corr_id != '-':
            response['X-Request-ID'] = corr_id
            response['X-Correlation-ID'] = corr_id
        return response


class IdempotencyMiddleware(MiddlewareMixin):
    """
    Idempotency Middleware compliant with RFC 9421 / IETF Idempotency-Key spec.
    Prevents duplicate mutations (e.g. duplicate scam reports or blacklist entries)
    during network retries from mobile clients over unstable 4G/5G connections.
    """

    IDEMPOTENCY_HEADER = 'HTTP_IDEMPOTENCY_KEY'
    IDEMPOTENCY_HEADER_ALT = 'HTTP_X_IDEMPOTENCY_KEY'
    CACHE_PREFIX = 'idempotency:'
    CACHE_TIMEOUT_SECONDS = 86400  # 24 hours retention

    def process_request(self, request):
        if request.method not in ('POST', 'PUT', 'PATCH'):
            return None

        idempotency_key = (
            request.META.get(self.IDEMPOTENCY_HEADER) or 
            request.META.get(self.IDEMPOTENCY_HEADER_ALT)
        )
        if not idempotency_key:
            return None

        # Sanitize key length to avoid cache key exhaustion
        idempotency_key = idempotency_key.strip()
        if len(idempotency_key) > 128:
            return None

        request._idempotency_key = idempotency_key
        cache_key = f"{self.CACHE_PREFIX}{idempotency_key}"

        cached_entry = cache.get(cache_key)
        if cached_entry:
            logger.info(
                f"[IDEMPOTENCY] Cache HIT for key {idempotency_key} on {request.path}"
            )
            response = HttpResponse(
                content=cached_entry.get('content', b''),
                status=cached_entry.get('status', 200),
                content_type=cached_entry.get('content_type', 'application/json'),
            )
            response['X-Cache-Lookup'] = 'HIT'
            response['Idempotent-Replay'] = 'true'
            response['X-Idempotency'] = 'HIT'
            for header, value in cached_entry.get('headers', {}).items():
                response[header] = value
            return response

        return None

    def process_response(self, request, response):
        idempotency_key = getattr(request, '_idempotency_key', None)
        if not idempotency_key:
            return response

        # Only cache successful or client-side responses (2xx or 4xx idempotent results, never 5xx)
        if 200 <= response.status_code < 500:
            cache_key = f"{self.CACHE_PREFIX}{idempotency_key}"
            
            # Avoid re-caching if this response was itself a replay
            if response.get('Idempotent-Replay') != 'true':
                cached_data = {
                    'status': response.status_code,
                    'content': response.content,
                    'content_type': response.get('Content-Type', 'application/json'),
                    'headers': {
                        'Content-Type': response.get('Content-Type', 'application/json'),
                    }
                }
                cache.set(cache_key, cached_data, timeout=self.CACHE_TIMEOUT_SECONDS)
                response['X-Cache-Lookup'] = 'MISS'
                response['Idempotent-Saved'] = 'true'
                response['X-Idempotency'] = 'MISS'

        return response


class AdminTwoFactorMiddleware(MiddlewareMixin):
    """
    Contrôle d'accès Zero-Trust complet pour la console d'administration Django :
    1. Filtrage IP strict par liste blanche CIDR optionnelle (ADMIN_ALLOWED_IPS / CWE-284).
    2. Liaison contextuelle de session (empreinte User-Agent + IP optionnelle / CWE-384) :
       révoque immédiatement la session en cas de détection de vol de cookie.
    3. Expiration absolue et d'inactivité dédiée aux sessions admin (CWE-613).
    4. Double Authentification TOTP obligatoire (CWE-287 & NIST SP 800-63B) avec blocage
       strict de tout accès non vérifié à /2fa/setup/ si le 2FA est déjà actif.
    5. En-têtes anti-cache (Cache-Control: no-store), anti-indexation (X-Robots-Tag)
       et isolation Cross-Origin (COOP/CORP) sur toutes les réponses admin (CWE-525).
    """

    @staticmethod
    def _admin_slug():
        slug = getattr(settings, 'DJANGO_ADMIN_URL', 'shield-ops-gateway').strip('/')
        return slug or 'shield-ops-gateway'

    @staticmethod
    def _is_ip_allowed(client_ip: str, allowed_entries) -> bool:
        """Validation IP typée stricte via le module standard ipaddress (zéro filtrage textuel)."""
        if not allowed_entries:
            return True
        try:
            addr = ipaddress.ip_address(client_ip)
        except ValueError:
            return False
        for entry in allowed_entries:
            cleaned = str(entry).strip()
            if not cleaned:
                continue
            try:
                if '/' in cleaned:
                    if addr in ipaddress.ip_network(cleaned, strict=False):
                        return True
                else:
                    if addr == ipaddress.ip_address(cleaned):
                        return True
            except ValueError:
                continue
        return False

    @staticmethod
    def _record_security_audit(user, action, details):
        try:
            from shield_api.models import AuditLog
            AuditLog.objects.create(
                user=user if (user and user.is_authenticated) else None,
                action=action,
                details=details,
                source='WEB_ADMIN' if (user and user.is_authenticated and user.is_superuser) else 'WEB_SECURITY',
            )
        except Exception as exc:
            security_logger.warning("Impossible de consigner l'événement de sécurité admin: %s", exc)

    def process_request(self, request):
        admin_slug = self._admin_slug()
        admin_prefix = f"/{admin_slug}/"
        if not request.path.startswith(admin_prefix):
            return None

        client_ip = get_client_ip(request)

        # 1. Filtrage IP par liste blanche CIDR (si configuré via ADMIN_ALLOWED_IPS)
        allowed_ips = getattr(settings, 'ADMIN_ALLOWED_IPS', None)
        if allowed_ips and not self._is_ip_allowed(client_ip, allowed_ips):
            security_logger.warning(
                "[ADMIN_IP_DENIED] Accès console admin refusé pour IP non autorisée : %s sur %s",
                client_ip, request.path,
            )
            audit_throttle_key = f"admin_ip_denied_audit:{client_ip}"
            if cache.add(audit_throttle_key, True, timeout=300):
                from shield_api.models import AuditLogAction
                self._record_security_audit(
                    getattr(request, 'user', None),
                    AuditLogAction.ADMIN_IP_DENIED,
                    f"Tentative d'accès console admin bloquée depuis IP non autorisée ({client_ip}) sur {request.path[:120]}.",
                )
            return HttpResponseForbidden(
                "<!doctype html><html lang='fr'><meta charset='utf-8'>"
                "<title>Accès non autorisé</title>"
                "<body style='font-family:system-ui,sans-serif;max-width:32rem;margin:4rem auto;padding:0 1rem'>"
                "<h1>Accès restreint</h1>"
                "<p>Votre adresse réseau n'est pas autorisée à accéder à la console d'administration.</p>"
                "<p>Connectez-vous via le réseau d'administration autorisé ou contactez un super-administrateur.</p>"
                "</body></html>",
                content_type='text/html; charset=utf-8',
            )

        # Chemins toujours exemptés (connexion initiale, déconnexion, échange SSO Supabase, ressources i18n)
        always_exempt = (
            f"/{admin_slug}/login/",
            f"/{admin_slug}/logout/",
            f"/{admin_slug}/auth/supabase/exchange/",
            f"/{admin_slug}/jsi18n/",
        )
        if any(request.path.startswith(p) for p in always_exempt):
            return None

        user = getattr(request, 'user', None)
        if not user or not user.is_authenticated:
            return None

        if user.is_staff or user.is_superuser:
            from django.shortcuts import redirect
            from django.urls import reverse
            from shield_api.models import AuditLogAction

            now = int(time.time())

            # 2. Liaison contextuelle de session (User-Agent + IP optionnelle) — Anti-Session Hijacking (CWE-384)
            ua_raw = request.META.get('HTTP_USER_AGENT', '') or ''
            ua_hash = hashlib.sha256(ua_raw.encode('utf-8')).hexdigest()
            stored_ua_hash = request.session.get('admin_session_ua_hash')
            stored_ip = request.session.get('admin_session_ip')
            bind_ip = getattr(settings, 'ADMIN_SESSION_BIND_IP', False)

            if stored_ua_hash is None:
                request.session['admin_session_ua_hash'] = ua_hash
                request.session['admin_session_ip'] = client_ip
                request.session['admin_session_started_at'] = now
                request.session['admin_session_last_seen'] = now
            else:
                ua_mismatch = stored_ua_hash != ua_hash
                ip_mismatch = bool(bind_ip and stored_ip and stored_ip != client_ip)
                if ua_mismatch or ip_mismatch:
                    reason = "changement de navigateur (User-Agent)" if ua_mismatch else f"changement d'adresse IP ({stored_ip} -> {client_ip})"
                    security_logger.warning(
                        "[ADMIN_SESSION_HIJACK_DETECTED] Révocation immédiate de la session de %s : %s",
                        user.username, reason,
                    )
                    self._record_security_audit(
                        user,
                        AuditLogAction.ADMIN_SESSION_REVOKED,
                        f"Session administrateur révoquée automatiquement pour {user.username} ({reason}).",
                    )
                    from shield_api.security_alerts import dispatch_security_alert
                    dispatch_security_alert(
                        'ADMIN_SESSION_HIJACK_DETECTED',
                        f"Session admin révoquée automatiquement pour {user.username} ({reason}).",
                        severity='CRITICAL',
                    )
                    logout(request)
                    return redirect(f"/{admin_slug}/login/?security_logout=1")

                # 3. Expiration d'inactivité et durée de vie absolue maximale (CWE-613)
                idle_timeout = int(getattr(settings, 'ADMIN_SESSION_IDLE_TIMEOUT_SECONDS', 1800))
                max_age = int(getattr(settings, 'ADMIN_SESSION_MAX_AGE_SECONDS', 28800))
                started_at = int(request.session.get('admin_session_started_at', now))
                last_seen = int(request.session.get('admin_session_last_seen', now))

                if (now - last_seen) > idle_timeout or (now - started_at) > max_age:
                    security_logger.info(
                        "[ADMIN_SESSION_EXPIRED] Session expirée pour %s (inactivité=%ss, durée=%ss)",
                        user.username, now - last_seen, now - started_at,
                    )
                    logout(request)
                    return redirect(f"/{admin_slug}/login/?session_expired=1")

                request.session['admin_session_last_seen'] = now

            # 4. Vérification 2FA TOTP (avec protection stricte de /2fa/setup/ contre tout écrasement)
            if request.path.startswith(f"/{admin_slug}/2fa/verify/"):
                return None

            profile = getattr(user, 'profile', None)
            is_2fa_enabled = bool(profile and profile.is_two_factor_enabled)
            enforce_all = getattr(settings, 'ADMIN_ENFORCE_2FA', False)

            if is_2fa_enabled:
                verified_user_id = request.session.get('admin_2fa_verified_user_id')
                if verified_user_id != user.id:
                    try:
                        verify_url = reverse('admin-2fa-verify')
                    except Exception:
                        verify_url = f"/{admin_slug}/2fa/verify/"
                    return redirect(f"{verify_url}?next={urllib.parse.quote(request.get_full_path())}")
            elif enforce_all:
                if request.path.startswith(f"/{admin_slug}/2fa/setup/"):
                    return None
                try:
                    setup_url = reverse('admin-2fa-setup')
                except Exception:
                    setup_url = f"/{admin_slug}/2fa/setup/"
                return redirect(f"{setup_url}?next={urllib.parse.quote(request.get_full_path())}")

        return None

    def process_response(self, request, response):
        """
        Injecte des en-têtes stricts anti-cache, anti-indexation et d'isolation
        Cross-Origin sur toutes les pages de la console d'administration (CWE-525).
        """
        admin_slug = self._admin_slug()
        if request.path.startswith(f"/{admin_slug}/"):
            response['Cache-Control'] = 'no-store, no-cache, must-revalidate, max-age=0, private'
            response['Pragma'] = 'no-cache'
            response['Expires'] = '0'
            response['X-Robots-Tag'] = 'noindex, nofollow, noarchive'
            response['Cross-Origin-Opener-Policy'] = 'same-origin'
            response['Cross-Origin-Resource-Policy'] = 'same-origin'
        return response

