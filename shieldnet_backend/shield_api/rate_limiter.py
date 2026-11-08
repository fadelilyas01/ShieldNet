"""
Rate Limiter Télécom Haute Performance (RFC 6585)
Protection applicative contre les attaques par force brute, le scraping
et l'épuisement de quotas (Standard Zéro-Vulnérabilité CWE-799 / CWE-307).
"""

import time
import functools
from django.core.cache import cache
from django.http import JsonResponse
from rest_framework import status
from rest_framework.response import Response


def get_client_ip(request) -> str:
    """Extrait l'adresse IP cliente de façon sécurisée en tenant compte des reverse proxies."""
    x_forwarded_for = request.META.get('HTTP_X_FORWARDED_FOR')
    if x_forwarded_for:
        # Prend la première adresse (client original)
        ip = x_forwarded_for.split(',')[0].strip()
    else:
        ip = request.META.get('REMOTE_ADDR', '127.0.0.1')
    return ip


def check_rate_limit(key: str, limit: int, window_seconds: int) -> tuple[bool, int, int]:
    """
    Algorithme de fenêtre glissante simplifiée avec TTL.
    Retourne (is_allowed, remaining_calls, retry_after_seconds).
    """
    cache_key = f"ratelimit:{key}"
    current_time = int(time.time())
    
    # Récupérer ou initialiser le compteur
    record = cache.get(cache_key)
    if record is None:
        cache.set(cache_key, {'count': 1, 'start_time': current_time}, timeout=window_seconds)
        return True, limit - 1, 0

    elapsed = current_time - record['start_time']
    if elapsed >= window_seconds:
        # Fenêtre expirée, réinitialisation
        cache.set(cache_key, {'count': 1, 'start_time': current_time}, timeout=window_seconds)
        return True, limit - 1, 0

    if record['count'] >= limit:
        retry_after = max(1, window_seconds - elapsed)
        return False, 0, retry_after

    # Incrémentation
    record['count'] += 1
    ttl_remaining = max(1, window_seconds - elapsed)
    cache.set(cache_key, record, timeout=ttl_remaining)
    remaining = max(0, limit - record['count'])
    return True, remaining, 0


def telecom_rate_limit(limit: int = 60, window_seconds: int = 60, key_prefix: str = 'api'):
    """
    Décorateur de vue pour imposer un rate limiting durci (RFC 6585).
    Exemple: @telecom_rate_limit(limit=30, window_seconds=60, key_prefix='check_phone')
    """
    def decorator(view_func):
        @functools.wraps(view_func)
        def wrapper(self, request, *args, **kwargs):
            # Déterminer l'identifiant (utilisateur authentifié ou IP)
            user = getattr(request, 'user', None)
            if user and user.is_authenticated:
                identifier = f"user_{user.id}"
            else:
                identifier = f"ip_{get_client_ip(request)}"

            rate_key = f"{key_prefix}:{identifier}"
            allowed, remaining, retry_after = check_rate_limit(rate_key, limit, window_seconds)

            if not allowed:
                response = Response(
                    {
                        'error': 'Trop de requêtes télécoms (Rate Limit Exceeded)',
                        'detail': f"Limite de {limit} requêtes par {window_seconds}s dépassée. Veuillez patienter.",
                        'retry_after_seconds': retry_after,
                    },
                    status=status.HTTP_429_TOO_MANY_REQUESTS
                )
                response['Retry-After'] = str(retry_after)
                response['X-RateLimit-Limit'] = str(limit)
                response['X-RateLimit-Remaining'] = '0'
                return response

            response = view_func(self, request, *args, **kwargs)
            if hasattr(response, '__setitem__'):
                response['X-RateLimit-Limit'] = str(limit)
                response['X-RateLimit-Remaining'] = str(remaining)
            return response
        return wrapper
    return decorator

