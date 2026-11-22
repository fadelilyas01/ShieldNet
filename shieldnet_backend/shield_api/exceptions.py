import logging
import re
from rest_framework.views import exception_handler
from rest_framework.response import Response
from django.utils import timezone
from django.conf import settings

logger = logging.getLogger('shieldnet.security')

PATH_REGEX = re.compile(r'([A-Za-z]:\\[^\s"\'<>]+|/(?:home|app|usr|etc|var|tmp)/[^\s"\'<>]+)', re.IGNORECASE)
SENSITIVE_DB_REGEX = re.compile(r'(OperationalError|IntegrityError|psycopg2|sqlite3|SELECT\s+.*FROM|INSERT\s+INTO|UPDATE\s+.*SET)', re.IGNORECASE)


def _sanitize_error_detail(detail_str: str) -> str:
    """
    Supprime les chemins de fichiers locaux et les fragments d'erreurs de base de données
    pour éliminer toute divulgation d'informations techniques (CWE-209).
    """
    if not isinstance(detail_str, str):
        return str(detail_str)
    sanitized = PATH_REGEX.sub('[CHEMIN_INTERNE_MASQUE]', detail_str)
    if SENSITIVE_DB_REGEX.search(sanitized):
        return "Une erreur de validation ou de traitement des données est survenue."
    return sanitized


def shieldnet_exception_handler(exc, context):
    response = exception_handler(exc, context)
    request = context.get('request')
    path = request.path if request else ''

    if response is not None:
        status_code = response.status_code
        raw_detail = response.data.get('detail', str(response.data)) if isinstance(response.data, dict) else str(response.data)
        detail = _sanitize_error_detail(str(raw_detail))
        code_str = getattr(exc, 'default_code', 'error')
        if status_code == 401:
            code_str = 'unauthorized'
        elif status_code == 403:
            code_str = 'permission_denied'
        elif status_code == 404:
            code_str = 'not_found'
        elif status_code == 429:
            import time
            code_str = 'rate_limited'
            logger.warning(f"[RateLimit] Débit excessif détecté sur {path}")
            wait_seconds = getattr(exc, 'wait', None)
            if wait_seconds is not None:
                response['Retry-After'] = str(max(1, int(wait_seconds)))
                response['X-RateLimit-Reset'] = str(int(time.time() + wait_seconds))
            response['X-RateLimit-Remaining'] = '0'

        response.data = {
            'error': str(detail),
            'code': str(code_str),
            'detail': str(detail),
            'timestamp': timezone.now().isoformat(),
            'path': path
        }
    else:
        # Journalisation des incidents critiques (500)
        logger.error(f"[Critical 500] Erreur non gérée sur {path}: {exc}", exc_info=True)
        if not getattr(settings, 'DEBUG', False):
            response = Response({
                'error': 'Une erreur interne temporaire est survenue.',
                'code': 'internal_server_error',
                'detail': 'Erreur interne du serveur.',
                'timestamp': timezone.now().isoformat(),
                'path': path
            }, status=500)
    return response
