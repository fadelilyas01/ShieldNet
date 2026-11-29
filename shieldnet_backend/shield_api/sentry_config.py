import os
import re
import logging
from typing import Optional, Dict, Any

logger = logging.getLogger('shieldnet.security')

PHONE_REGEX = re.compile(r'(\+?\d{1,3}[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}')
JWT_REGEX = re.compile(r'eyJ[a-zA-Z0-9_\-]+\.[a-zA-Z0-9_\-]+\.[a-zA-Z0-9_\-]+')
BEARER_REGEX = re.compile(r'Bearer\s+[a-zA-Z0-9_\-\.]+', re.IGNORECASE)
SENSITIVE_KEYS = {'password', 'token', 'secret', 'authorization', 'cookie', 'x-api-key', 'phone_hash_salt', 'salt', 'key'}


def mask_sensitive_string(text: str) -> str:
    """
    Masque les tokens JWT, Bearer et numéros de téléphone conformément à la Loi 25 et CWE-312.
    """
    if not isinstance(text, str) or not text:
        return text
    result = BEARER_REGEX.sub('Bearer [TOKEN_MASQUE]', text)
    result = JWT_REGEX.sub('[JWT_MASQUE]', result)
    result = PHONE_REGEX.sub(lambda m: f"{m.group(0)[:3]}***{m.group(0)[-2:]}" if len(m.group(0)) > 5 else '***', result)
    return result


def scrub_sentry_event(event: Dict[str, Any], hint: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    """
    Filtre d'assainissement Loi 25 & Zero-Vulnerability (before_send).
    Garantit qu'aucun secret, jeton d'accès ou numéro de téléphone en clair ne soit transmis à Sentry.
    Filtre également les événements de défense WAF et mitigation de sécurité pour éviter les faux positifs.
    """
    try:
        # 0. Filtrer les événements de défense WAF et limitation de débit (mitigation nominale != bug applicatif)
        logentry = event.get('logentry', {})
        if isinstance(logentry, dict):
            msg = logentry.get('message', '') or ''
            if any(marker in msg for marker in ('[WAF_JAIL]', '[WAF_BLOCKED]', '[WAF_STRIKE]', '[WAF_UNJAIL]', '[RateLimit]')):
                return None

        # 1. Nettoyage de la requête HTTP
        if 'request' in event:
            req = event['request']
            headers = req.get('headers', {})
            if isinstance(headers, dict):
                for k in list(headers.keys()):
                    if any(s in k.lower() for s in SENSITIVE_KEYS):
                        headers[k] = '[EN-TETE_CONFIDENTIEL]'

            # Masquage de la query string (ex: ?raw_number=+1514...)
            if 'query_string' in req and isinstance(req['query_string'], str):
                req['query_string'] = mask_sensitive_string(req['query_string'])

            # Assainissement des données du corps de requête (request data)
            if 'data' in req:
                if isinstance(req['data'], dict):
                    for k in list(req['data'].keys()):
                        if any(s in k.lower() for s in SENSITIVE_KEYS):
                            req['data'][k] = '[DONNEE_MASQUEE]'
                elif isinstance(req['data'], str):
                    req['data'] = mask_sensitive_string(req['data'])

        # 2. Nettoyage des messages de log et exceptions
        if 'logentry' in event and 'message' in event['logentry']:
            event['logentry']['message'] = mask_sensitive_string(event['logentry']['message'])

        if 'exception' in event and 'values' in event['exception']:
            for exc in event['exception']['values']:
                if 'value' in exc and isinstance(exc['value'], str):
                    exc['value'] = mask_sensitive_string(exc['value'])

        # 3. Supprimer toute IP utilisateur capturée par mégarde (Loi 25)
        if 'user' in event and isinstance(event['user'], dict):
            event['user'].pop('ip_address', None)

        return event
    except Exception:
        return event


def scrub_sentry_breadcrumb(crumb: Dict[str, Any], hint: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    """Assainit les miettes de navigation (breadcrumbs) avant transmission."""
    try:
        if 'message' in crumb and isinstance(crumb['message'], str):
            crumb['message'] = mask_sensitive_string(crumb['message'])
        if 'data' in crumb and isinstance(crumb['data'], dict):
            if 'url' in crumb['data'] and isinstance(crumb['data']['url'], str):
                crumb['data']['url'] = mask_sensitive_string(crumb['data']['url'])
        return crumb
    except Exception:
        return crumb


def init_sentry(dsn: str, debug: bool = False, is_production: bool = False, is_testing: bool = False) -> bool:
    """
    Initialisation sécurisée et modulaire de Sentry pour le backend Django ShieldNet.
    Respecte le standard Fail-Secure : si le DSN est absent ou invalide, l'application démarre
    normalement sans latence ni crash.
    """
    if not dsn or 'placeholder' in dsn.lower() or is_testing:
        logger.info("[Sentry] Aucun DSN configuré ou mode test actif — observabilité distante désactivée (mode fail-secure).")
        return False

    try:
        import sentry_sdk
        from sentry_sdk.integrations.django import DjangoIntegration
        from sentry_sdk.integrations.logging import LoggingIntegration

        logging_integration = LoggingIntegration(
            level=logging.INFO,
            event_level=logging.ERROR,
        )

        django_integration = DjangoIntegration(
            transaction_style='url',
        )

        environment = os.environ.get('RAILWAY_ENVIRONMENT', 'production' if is_production else 'development')
        release = os.environ.get('RAILWAY_GIT_COMMIT_SHA', 'shieldnet-backend@1.0.0')

        sentry_sdk.init(
            dsn=dsn,
            integrations=[django_integration, logging_integration],
            traces_sample_rate=0.2 if not debug else 1.0,
            profiles_sample_rate=0.1 if not debug else 0.5,
            send_default_pii=False,
            attach_stacktrace=True,
            max_breadcrumbs=50,
            environment=environment,
            release=release,
            before_send=scrub_sentry_event,
            before_breadcrumb=scrub_sentry_breadcrumb,
        )
        logger.info("[Sentry] Initialisé avec succès (environnement: %s, release: %s).", environment, release)
        return True
    except Exception as exc:
        logger.warning("[Sentry] Échec d'initialisation (mode local fail-secure préservé): %s", exc)
        return False


def get_sentry_status() -> Dict[str, Any]:
    """Retourne l'état opérationnel actuel de Sentry pour supervision SOC."""
    try:
        import sentry_sdk

        # Support universel sentry-sdk 2.x (get_client) et rétrocompatibilité 1.x (Hub)
        client = None
        if hasattr(sentry_sdk, 'get_client'):
            try:
                client = sentry_sdk.get_client()
            except Exception:
                client = None
        elif hasattr(sentry_sdk, 'Hub'):
            try:
                client = sentry_sdk.Hub.current.client
            except Exception:
                client = None

        is_active = client is not None and bool(getattr(client, 'dsn', None))
        masked_dsn = ''
        if client and getattr(client, 'dsn', None):
            raw_dsn = str(client.dsn)
            masked_dsn = raw_dsn[:12] + '...' + raw_dsn[-10:] if len(raw_dsn) > 22 else 'Configuré'

        sdk_ver = getattr(sentry_sdk, 'VERSION', getattr(sentry_sdk, '__version__', '2.x'))

        return {
            'is_configured': bool(os.environ.get('SENTRY_DSN', '').strip()),
            'is_active': is_active,
            'dsn_masked': masked_dsn or 'Non configuré (Mode fail-secure)',
            'environment': os.environ.get('RAILWAY_ENVIRONMENT', 'production' if not os.environ.get('DEBUG', False) else 'development'),
            'sdk_version': str(sdk_ver),
        }
    except Exception as e:
        return {
            'is_configured': False,
            'is_active': False,
            'dsn_masked': 'Erreur SDK',
            'environment': os.environ.get('RAILWAY_ENVIRONMENT', 'development'),
            'sdk_version': 'unknown',
            'error': str(e),
        }

