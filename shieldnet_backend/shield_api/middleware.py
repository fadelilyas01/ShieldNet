import uuid
import json
import logging
import contextvars
import re
import urllib.parse
from django.conf import settings
from django.core.cache import cache
from django.http import HttpResponse, HttpResponseForbidden, HttpResponseNotFound, JsonResponse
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

    # Injections patterns (Path traversal, extreme XSS / SQLi fragments)
    SUSPICIOUS_QUERY_PATTERNS = re.compile(
        r'(\.\./|\.\.\\|%2e%2e|<script|javascript:|union\s+select|exec\s*\(|waitfor\s+delay)',
        re.IGNORECASE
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

        # 4. Query String Injection Inspection (with URL decoding)
        raw_query = request.META.get('QUERY_STRING', '')
        if raw_query:
            decoded_query = urllib.parse.unquote_plus(raw_query)
            if self.SUSPICIOUS_QUERY_PATTERNS.search(decoded_query) or self.SUSPICIOUS_QUERY_PATTERNS.search(raw_query):
                self._record_strike(client_ip, reason="Suspicious payload in query string")
                return HttpResponseForbidden(
                    json.dumps({
                        "error": "Paramètres non autorisés détectés.",
                        "code": "WAF_INJECTION_DETECTED"
                    }),
                    content_type="application/json"
                )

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
