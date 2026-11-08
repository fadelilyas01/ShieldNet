import hashlib
import json
import logging
from functools import wraps
from django.core.cache import cache
from rest_framework.response import Response
from rest_framework import status

logger = logging.getLogger('shieldnet.security')


def get_idempotency_cache_key(request) -> str:
    """Extrait ou calcule une clé d'idempotence unique pour la requête."""
    headers_map = getattr(request, 'headers', {})
    raw_key = (
        headers_map.get('Idempotency-Key') or
        headers_map.get('idempotency-key') or
        request.META.get('HTTP_IDEMPOTENCY_KEY') or
        request.META.get('HTTP_X_IDEMPOTENCY_KEY') or
        ''
    ).strip()

    if not raw_key:
        user_id = str(request.user.id) if getattr(request, 'user', None) and request.user.is_authenticated else 'anon'
        ip = request.META.get('REMOTE_ADDR', '0.0.0.0')
        body_sample = json.dumps(getattr(request, 'data', {}), sort_keys=True) if hasattr(request, 'data') else ''
        fingerprint = f"{user_id}:{ip}:{request.path}:{body_sample}"
        raw_key = hashlib.sha256(fingerprint.encode('utf-8')).hexdigest()

    return f"idempotency:{raw_key}"


class IdempotentAPIViewMixin:
    """
    Mixin DRF de haute résilience (Zero-Double-Submit & Stripe Pattern).
    Intercepte les requêtes réémises dès `dispatch()`, avant l'évaluation des throttles,
    pour ne pas pénaliser un mobile en retransmission réseau (429 Too Many Requests).
    """
    idempotency_ttl = 300  # 5 minutes de rétention

    def initial(self, request, *args, **kwargs):
        # Authentification préalable nécessaire pour calculer la clé utilisateur
        self.format_kwarg = self.get_format_suffix(**kwargs)
        self.perform_authentication(request)

        if request.method in ('POST', 'PUT', 'PATCH'):
            cache_key = get_idempotency_cache_key(request)
            cached_result = cache.get(cache_key)
            if cached_result:
                logger.info("[IdempotencyMixin] Court-circuit immédiat (HIT) pour %s", cache_key)
                resp = Response(cached_result['data'], status=cached_result['status'])
                resp['X-Idempotency'] = 'HIT'
                self.cached_idempotent_response = resp
                return

        super().initial(request, *args, **kwargs)

    def dispatch(self, request, *args, **kwargs):
        self.args = args
        self.kwargs = kwargs
        request = self.initialize_request(request, *args, **kwargs)
        self.request = request
        self.headers = self.default_response_headers

        try:
            self.initial(request, *args, **kwargs)
            if hasattr(self, 'cached_idempotent_response'):
                response = self.cached_idempotent_response
            else:
                if request.method.lower() in self.http_method_names:
                    handler = getattr(self, request.method.lower(), self.http_method_not_allowed)
                else:
                    handler = self.http_method_not_allowed
                response = handler(request, *args, **kwargs)

        except Exception as exc:
            response = self.handle_exception(exc)

        self.response = self.finalize_response(request, response, *args, **kwargs)

        # Mise en cache si c'est une création/mutation réussie
        if request.method in ('POST', 'PUT', 'PATCH') and 200 <= self.response.status_code < 300:
            if not getattr(self, 'cached_idempotent_response', None):
                cache_key = get_idempotency_cache_key(request)
                cache.set(
                    cache_key,
                    {
                        'status': self.response.status_code,
                        'data': self.response.data,
                    },
                    timeout=self.idempotency_ttl,
                )
                self.response['X-Idempotency'] = 'MISS'

        return self.response


def idempotent_mutation(ttl_seconds: int = 300):
    """Décorateur alternatif au mixin."""
    def decorator(view_func):
        @wraps(view_func)
        def wrapped_view(view_instance, request, *args, **kwargs):
            if request.method not in ('POST', 'PUT', 'PATCH'):
                return view_func(view_instance, request, *args, **kwargs)

            cache_key = get_idempotency_cache_key(request)
            cached_result = cache.get(cache_key)
            if cached_result:
                response = Response(cached_result['data'], status=cached_result['status'])
                response['X-Idempotency'] = 'HIT'
                return response

            response = view_func(view_instance, request, *args, **kwargs)
            if 200 <= response.status_code < 300:
                cache.set(cache_key, {'status': response.status_code, 'data': response.data}, timeout=ttl_seconds)
                response['X-Idempotency'] = 'MISS'

            return response
        return wrapped_view
    return decorator
