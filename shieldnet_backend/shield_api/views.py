import hashlib
import hmac
import json
import logging
import re
import secrets

from django.contrib.auth.models import User
from django.core.cache import cache
from django.db import IntegrityError, models
from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver
from django.http import HttpResponse
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from drf_spectacular.utils import extend_schema
from rest_framework import permissions, status
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.exceptions import InvalidToken, TokenError
from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken, OutstandingToken


def revoke_all_refresh_tokens_for_user(user):
    """
    Place en liste noire tous les jetons de rafraîchissement encore actifs d'un utilisateur.
    Utilisé lors d'un changement de mot de passe pour fermer toutes les sessions existantes.
    Renvoie le nombre de jetons révoqués.
    """
    revoked = 0
    for outstanding in OutstandingToken.objects.filter(user=user):
        _, created = BlacklistedToken.objects.get_or_create(token=outstanding)
        if created:
            revoked += 1
    return revoked

from .ai_engine import ShieldNetAIEngine
from .models import (
    AuditLog,
    AuditLogAction,
    BlacklistedNumber,
    SafeReport,
    SpamReport,
    UserProfile,
    AIDecisionProposal,
    AIProposalStatusChoices,
)
from .permissions import (
    HasAPIKeyOrAuthenticated,
    IsAdminOnlyUser,
    IsAdminStaffUser,
    IsManagerOrAdminUser,
)
from .serializers import (
    AuditLogSerializer,
    BatchCheckRequestSerializer,
    BlacklistedNumberSerializer,
    CheckNumberResponseSerializer,
    EmailLoginSerializer,
    GoogleLoginSerializer,
    AppleLoginSerializer,
    PasswordChangeSerializer,
    PasswordSetSerializer,
    SafeReportCreateSerializer,
    SpamReportCreateSerializer,
    UserRegisterSerializer,
    UserSerializer,
)
from .services import (
    DatabaseSanitizerService,
    FalsePositiveConsensusService,
    ReputationService,
    UnassignedAndSpoofDetector,
    ImmunityService,
    SnowshoeingClusterDetector,
    AIArbitrageProposalEngine,
    hash_phone_number,
    mask_phone_number,
    mask_email,
    get_canonical_email,
)
from .idempotency import IdempotentAPIViewMixin


def verify_google_id_token(id_token):
    """
    Vérifie cryptographiquement un jeton Google ID Token auprès des serveurs OAuth2 de Google.
    Valide l'authenticité du jeton, l'émetteur certifié (accounts.google.com), la date d'expiration
    et l'audience (GOOGLE_CLIENT_ID / mobile client ID).
    """
    if not id_token or not isinstance(id_token, str):
        return None
    import urllib.parse
    from django.conf import settings
    encoded_token = urllib.parse.quote(str(id_token).strip())
    url = f"https://oauth2.googleapis.com/tokeninfo?id_token={encoded_token}"
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'ShieldNet-Security/1.0'})
        with urllib.request.urlopen(req, timeout=5) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            if not isinstance(data, dict) or 'error' in data or 'error_description' in data:
                return None

            # Vérification de l'émetteur officiel Google (CWE-345)
            iss = str(data.get('iss') or '').strip()
            if iss not in ('accounts.google.com', 'https://accounts.google.com'):
                logger = logging.getLogger('shieldnet.security')
                logger.warning(f"Rejet Google OAuth : émetteur invalide '{iss}'")
                return None

            expected_aud = getattr(settings, 'GOOGLE_CLIENT_ID', '').strip()
            is_testing = getattr(settings, 'IS_TESTING', False)

            # Protection CWE-287 / Confused Deputy :
            # Accepte le client ID Web ou Android (aud ou azp / Authorized Party)
            allowed_auds = [a.strip() for a in expected_aud.split(',') if a.strip()] if expected_aud else [
                '840167295752-blo33h1dmitmo5loks63b7cjrp4ljshj.apps.googleusercontent.com',
                '840167295752-sf7bjb8hofoaqa4323r1g3j9bgdn6bil.apps.googleusercontent.com',
            ]
            token_aud = str(data.get('aud') or '').strip()
            token_azp = str(data.get('azp') or '').strip()

            if token_aud not in allowed_auds and token_azp not in allowed_auds and not is_testing:
                logger = logging.getLogger('shieldnet.security')
                logger.warning(f"Tentative de connexion Google OAuth Confused Deputy: aud={token_aud}, azp={token_azp} non autorisés.")
                return None

            return data
    except Exception as e:
        logger = logging.getLogger('shieldnet.security')
        logger.warning(f"Erreur vérification Google ID token: {e}")
        return None


def verify_apple_identity_token(identity_token):
    """
    Vérifie cryptographiquement un jeton Apple identityToken auprès des serveurs d'Apple (JWKS).
    Valide la signature RS256, l'émetteur (iss == https://appleid.apple.com), l'expiration
    et l'audience (APPLE_CLIENT_ID / Bundle ID).
    """
    if not identity_token or not isinstance(identity_token, str):
        return None
    import jwt
    from django.conf import settings
    try:
        jwks_client = jwt.PyJWKClient("https://appleid.apple.com/auth/keys", cache_jwk_set=True, lifespan=86400)
        signing_key = jwks_client.get_signing_key_from_jwt(identity_token)

        expected_aud = getattr(settings, 'APPLE_CLIENT_ID', '').strip()

        unverified_claims = jwt.decode(identity_token, options={"verify_signature": False})
        iss = unverified_claims.get('iss')
        if iss != 'https://appleid.apple.com':
            logger = logging.getLogger('shieldnet.security')
            logger.warning(f"Rejet Apple Sign-in : émetteur frauduleux '{iss}'")
            return None

        if expected_aud:
            allowed_auds = [a.strip() for a in expected_aud.split(',') if a.strip()]
            payload = jwt.decode(
                identity_token,
                signing_key.key,
                algorithms=["RS256"],
                audience=allowed_auds,
                issuer="https://appleid.apple.com",
            )
        else:
            payload = jwt.decode(
                identity_token,
                signing_key.key,
                algorithms=["RS256"],
                options={"verify_aud": False},
                issuer="https://appleid.apple.com",
            )

        return payload
    except Exception as e:
        logger = logging.getLogger('shieldnet.security')
        logger.warning(f"Échec validation cryptographique du jeton Apple: {e}")
        return None

from .throttles import (
    StrictReportSubmissionThrottle,
    SensitiveAuthThrottle,
    SensitiveOtpThrottle,
    SensitiveRegisterThrottle,
    PhoneCheckThrottle,
    BatchPhoneCheckThrottle,
    AIDiagnosticThrottle,
)


class IsStaffOrPrometheusToken(permissions.BasePermission):
    """
    Permet l'acces aux metriques Prometheus :
    - Aux administrateurs SOC (is_staff / is_superuser)
    - Aux collecteurs d'observabilite munis de l'en-tete X-Prometheus-Token
    - Bloque tout acces anonyme en production ou si un jeton/auth est configure.
    """
    def has_permission(self, request, view):
        from django.conf import settings
        # 1. Staff ou superuser authentifie
        if request.user and (request.user.is_staff or request.user.is_superuser):
            return True

        # 2. Jeton de collecte dedie X-Prometheus-Token
        configured_token = getattr(settings, 'PROMETHEUS_METRICS_TOKEN', None) or getattr(settings, 'PROMETHEUS_TOKEN', None)
        if configured_token:
            provided_token = request.headers.get('X-Prometheus-Token') or request.META.get('HTTP_X_PROMETHEUS_TOKEN')
            if provided_token and hmac.compare_digest(str(provided_token), str(configured_token)):
                return True
            return False

        # 3. En production ou si authentification explicitement requise
        require_auth = getattr(settings, 'PROMETHEUS_METRICS_REQUIRE_AUTH', not getattr(settings, 'DEBUG', True))
        is_testing = getattr(settings, 'IS_TESTING', False)
        if require_auth and not is_testing:
            return False

        return True

class BlacklistDownloadView(APIView):
    """
    GET /api/v1/blacklist/
    Supporte :
    - La liste classique (compatibilité tests & anciens clients)
    - La synchronisation incrémentale (Delta Sync via ?since=<ISO-8601>)
    - La réconciliation des faux positifs (renvoie les numéros 'removed' à purger)
    - Le cache HTTP conditionnel via ETag / If-None-Match (HTTP 304 Not Modified, RFC 7232)
    """
    permission_classes = [HasAPIKeyOrAuthenticated]

    def get(self, request, *args, **kwargs):
        since_param = request.query_params.get('since')
        delta_mode = since_param is not None or request.query_params.get('delta') == 'true'

        now_iso = timezone.now().isoformat()
        active_qs = BlacklistedNumber.objects.filter(is_blocked=True, is_whitelisted=False, risk_score__gte=30)

        if delta_mode and since_param:
            clean_since = since_param.strip()
            if '+' not in clean_since and ' ' in clean_since:
                parts = clean_since.rsplit(' ', 1)
                if len(parts) == 2 and (':' in parts[1] or len(parts[1]) in (2, 4)):
                    clean_since = f"{parts[0]}+{parts[1]}"
                elif 'T' in clean_since:
                    clean_since = clean_since.replace(' ', '+')
            since_dt = parse_datetime(clean_since)
            if since_dt and timezone.is_naive(since_dt):
                since_dt = timezone.make_aware(since_dt, timezone.get_current_timezone())
            if since_dt:
                updated_active = active_qs.filter(updated_at__gte=since_dt)
                # Numéros supprimés, blanchis ou désactivés depuis 'since'
                removed_hashes = list(BlacklistedNumber.objects.filter(
                    models.Q(is_whitelisted=True) | models.Q(is_blocked=False) | models.Q(risk_score__lt=30),
                    updated_at__gte=since_dt
                ).values_list('phone_hash', flat=True))

                # Calcul ETag pour Delta Sync (RFC 7232)
                agg = updated_active.aggregate(max_up=models.Max('updated_at'), cnt=models.Count('id'))
                max_up_iso = agg['max_up'].isoformat() if agg['max_up'] else 'none'
                etag_raw = f"delta:{clean_since}:{max_up_iso}:{agg['cnt']}:{len(removed_hashes)}"
                etag = f'"{hashlib.sha256(etag_raw.encode()).hexdigest()[:16]}"'

                if request.headers.get('If-None-Match') == etag:
                    response = HttpResponse(status=status.HTTP_304_NOT_MODIFIED)
                    response['ETag'] = etag
                    return response

                serializer = BlacklistedNumberSerializer(updated_active, many=True)
                response = Response({
                    'active': serializer.data,
                    'removed': removed_hashes,
                    'sync_timestamp': now_iso,
                    'is_delta': True,
                })
                response['ETag'] = etag
                return response

        if delta_mode:
            agg = active_qs.aggregate(max_up=models.Max('updated_at'), cnt=models.Count('id'))
            max_up_iso = agg['max_up'].isoformat() if agg['max_up'] else 'none'
            etag_raw = f"delta_full:{max_up_iso}:{agg['cnt']}"
            etag = f'"{hashlib.sha256(etag_raw.encode()).hexdigest()[:16]}"'

            if request.headers.get('If-None-Match') == etag:
                response = HttpResponse(status=status.HTTP_304_NOT_MODIFIED)
                response['ETag'] = etag
                return response

            serializer = BlacklistedNumberSerializer(active_qs, many=True)
            response = Response({
                'active': serializer.data,
                'removed': [],
                'sync_timestamp': now_iso,
                'is_delta': False,
            })
            response['ETag'] = etag
            return response

        # Mode liste classique
        agg = active_qs.aggregate(max_up=models.Max('updated_at'), cnt=models.Count('id'))
        max_up_iso = agg['max_up'].isoformat() if agg['max_up'] else 'none'
        etag_raw = f"classic:{max_up_iso}:{agg['cnt']}"
        etag = f'"{hashlib.sha256(etag_raw.encode()).hexdigest()[:16]}"'

        if request.headers.get('If-None-Match') == etag:
            response = HttpResponse(status=status.HTTP_304_NOT_MODIFIED)
            response['ETag'] = etag
            return response

        serializer = BlacklistedNumberSerializer(active_qs, many=True)
        response = Response(serializer.data)
        response['ETag'] = etag
        return response


class SubmitReportView(IdempotentAPIViewMixin, APIView):
    """
    POST /api/v1/reports/
    Soumet un nouveau signalement avec protection stricte anti-pollution BDD.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]
    throttle_classes = [StrictReportSubmissionThrottle, UserRateThrottle]

    @extend_schema(request=SpamReportCreateSerializer, responses={201: BlacklistedNumberSerializer})
    def post(self, request):
        serializer = SpamReportCreateSerializer(data=request.data)
        if serializer.is_valid():
            data = serializer.validated_data
            user = request.user if request.user.is_authenticated else None
            phone_hash = data['phone_hash']

            # Contrainte de consensualité : Un compte ne peut pas soumettre plusieurs signalements pour le même numéro
            if user and SpamReport.objects.filter(reporter=user, phone_hash=phone_hash).exists():
                return Response(
                    {'detail': 'Vous avez déjà soumis un signalement pour ce numéro.'},
                    status=status.HTTP_409_CONFLICT
                )

            try:
                _ = ReputationService.process_new_report(
                    phone_hash=phone_hash,
                    category=data['category'],
                    masked_number=data.get('masked_number'),
                    user=user,
                    comment=data.get('comment'),
                )
            except IntegrityError:
                return Response(
                    {'detail': 'Un signalement identique a déjà été enregistré pour votre compte.'},
                    status=status.HTTP_409_CONFLICT
                )

            number_obj = BlacklistedNumber.objects.get(phone_hash=phone_hash)
            return Response(
                BlacklistedNumberSerializer(number_obj).data,
                status=status.HTTP_201_CREATED
            )
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

class SubmitSafeReportView(IdempotentAPIViewMixin, APIView):
    """
    POST /api/v1/reports/safe/
    Soumet un avis favorable ou une contestation de faux positif.
    Déclenche instantanément l'algorithme de consensualité et réhabilite
    automatiquement le numéro si le consensus légitime est validé.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]
    throttle_classes = [StrictReportSubmissionThrottle, UserRateThrottle]

    @extend_schema(request=SafeReportCreateSerializer)
    def post(self, request):
        serializer = SafeReportCreateSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        data = serializer.validated_data
        user = request.user if request.user.is_authenticated else None
        phone_hash = data['phone_hash']
        ip_addr = request.META.get('REMOTE_ADDR')

        # Contrainte de consensualité : Un compte ne peut pas soumettre plusieurs contestations pour le même numéro
        if user and SafeReport.objects.filter(reporter=user, phone_hash=phone_hash).exists():
            return Response(
                {'detail': 'Vous avez déjà soumis un avis favorable pour ce numéro.'},
                status=status.HTTP_409_CONFLICT
            )

        try:
            report, auto_whitelisted = FalsePositiveConsensusService.register_safe_feedback(
                phone_hash=phone_hash,
                reason=data.get('reason', 'service'),
                comment=data.get('comment', ''),
                user=user,
                ip_address=ip_addr,
                masked_number=data.get('masked_number'),
            )
        except IntegrityError:
            return Response(
                {'detail': 'Un avis favorable a déjà été consigné par votre compte pour ce numéro.'},
                status=status.HTTP_409_CONFLICT
            )

        analysis = FalsePositiveConsensusService.evaluate_consensus(data['phone_hash'])
        number_obj = BlacklistedNumber.objects.filter(phone_hash=data['phone_hash']).first()

        detail_msg = (
            "Consensus atteint ! Numéro identifié comme faux positif et réhabilité automatiquement."
            if auto_whitelisted else
            "Avis légitime enregistré. En attente de confirmation par consensus communautaire."
        )

        return Response({
            'detail': detail_msg,
            'phone_hash': data['phone_hash'],
            'safe_reports_count': analysis['safe_count'],
            'spam_reports_count': analysis['spam_count'],
            'consensus_score': analysis['consensus_ratio'],
            'auto_whitelisted': auto_whitelisted,
            'is_whitelisted': number_obj.is_whitelisted if number_obj else False,
            'is_blocked': number_obj.is_blocked if number_obj else False,
            'whitelist_reason': number_obj.whitelist_reason if number_obj else '',
        }, status=status.HTTP_201_CREATED)

class ConsensusStatusView(APIView):
    """
    GET /api/v1/consensus/<str:phone_hash>/
    Expose en temps réel l'évaluation détaillée de consensualité et de faux positif pour un numéro.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]

    def get(self, request, phone_hash):
        analysis = FalsePositiveConsensusService.evaluate_consensus(phone_hash)
        number_obj = BlacklistedNumber.objects.filter(phone_hash=phone_hash).first()
        return Response({
            'phone_hash': phone_hash,
            'spam_count': analysis['spam_count'],
            'safe_count': analysis['safe_count'],
            'consensus_ratio': analysis['consensus_ratio'],
            'quorum_met': analysis['quorum_met'],
            'is_false_positive': analysis['is_false_positive'],
            'is_whitelisted': number_obj.is_whitelisted if number_obj else False,
            'is_blocked': number_obj.is_blocked if number_obj else False,
            'whitelist_reason': number_obj.whitelist_reason if number_obj else '',
            'details': analysis['details'],
        })

class CheckNumberView(APIView):
    """
    GET /api/v1/check/<phone_hash>/
    Vérifie le score de risque, la consensualité et le statut d'un numéro d'après son empreinte SHA-256.
    Supporte les paramètres optionnels :
      ?attestation=A|B|C (norme STIR/SHAKEN)
      ?phone_number=<raw_number> (pour l'analyse heuristique des numéros non répertoriés)
      ?target_phone=<user_phone> (pour la détection de l'usurpation de proximité / Neighbor Spoofing)
    """
    permission_classes = [HasAPIKeyOrAuthenticated]
    throttle_classes = [PhoneCheckThrottle]

    @extend_schema(responses={200: CheckNumberResponseSerializer})
    def get(self, request, phone_hash):
        attestation = request.query_params.get('attestation', '').strip()[:1].upper()
        raw_number = request.query_params.get('phone_number', '').strip()[:32]
        target_phone = request.query_params.get('target_phone', '').strip()[:32]
        return self._execute_check(request, phone_hash, attestation, raw_number, target_phone)

    @extend_schema(responses={200: CheckNumberResponseSerializer})
    def post(self, request, phone_hash=None):
        data = request.data if isinstance(request.data, dict) else {}
        effective_hash = phone_hash or data.get('phone_hash', '').strip().lower()
        if not effective_hash or len(effective_hash) != 64:
            return Response(
                {'detail': "Une empreinte 'phone_hash' SHA-256 valide de 64 caractères hexadécimaux est requise dans le corps de la requête."},
                status=status.HTTP_400_BAD_REQUEST
            )
        attestation = str(data.get('attestation', '')).strip()[:1].upper()
        raw_number = str(data.get('phone_number', '')).strip()[:32]
        target_phone = str(data.get('target_phone', '')).strip()[:32]
        return self._execute_check(request, effective_hash, attestation, raw_number, target_phone)

    def _execute_check(self, request, phone_hash, attestation, raw_number, target_phone):

        safe_raw = re.sub(r'\D', '', raw_number)
        safe_target = re.sub(r'\D', '', target_phone)
        cache_key = f"fast_check_{phone_hash}_{attestation}_{safe_raw}_{safe_target}"
        cached_res = cache.get(cache_key)
        if cached_res is not None:
            return Response(cached_res)

        # 1. Vérification d'immunité vitale prioritaire (Santé / Urgences / Écoles)
        is_immune, immune_name = ImmunityService.is_immune(phone_hash)
        if is_immune:
            res_data = {
                'is_spam': False,
                'risk_score': 0,
                'category': 'vital_institution',
                'reports_count': 0,
                'safe_reports_count': 100,
                'consensus_score': 1.0,
                'is_whitelisted': True,
                'whitelist_reason': 'immune_registry',
                'reputation_status': 'confirmed_safe',
                'action_recommendation': 'ALLOW',
                'is_immune': True,
                'snowshoeing_detected': False,
                'is_unassigned_suspect': False,
                'attestation': attestation if attestation in ('A', 'B', 'C') else None,
                'anomalies': [],
            }
            cache.set(cache_key, res_data, timeout=300)
            return Response(res_data)

        # 2. Détection du Snowshoeing par bloc contigu
        snow_eval = SnowshoeingClusterDetector.evaluate_cluster(raw_number) if raw_number else {'is_snowshoeing': False}

        try:
            number = BlacklistedNumber.objects.get(phone_hash=phone_hash)
            # Un numéro est considéré comme spam s'il est bloqué ET non blanchi
            is_spam = number.is_blocked and not number.is_whitelisted
            risk_score = number.risk_score

            # Ajustement dynamique basé sur l'attestation cryptographique STIR/SHAKEN
            if attestation == 'A' and risk_score < 70 and not number.is_blocked:
                risk_score = max(0, risk_score - 20)
            elif attestation == 'C' and is_spam:
                risk_score = min(100, risk_score + 10)

            # Majoration si dans un cluster snowshoeing actif
            if snow_eval.get('is_snowshoeing', False) and is_spam:
                risk_score = min(100, risk_score + 15)

            reputation_status = 'confirmed_threat' if is_spam else ('confirmed_safe' if number.is_whitelisted else 'monitored')

            if risk_score <= 25:
                action_recommendation = 'ALLOW'
            elif risk_score <= 49:
                action_recommendation = 'INFORM'
            elif risk_score <= 79:
                action_recommendation = 'SCREEN'
            else:
                action_recommendation = 'BLOCK'

            anomalies = []
            if snow_eval.get('is_snowshoeing', False):
                anomalies.append(snow_eval['description'])

            res_data = {
                'is_spam': is_spam,
                'risk_score': risk_score,
                'category': number.category,
                'reports_count': number.reports_count,
                'safe_reports_count': number.safe_reports_count,
                'consensus_score': number.consensus_score,
                'is_whitelisted': number.is_whitelisted,
                'whitelist_reason': number.whitelist_reason,
                'reputation_status': reputation_status,
                'action_recommendation': action_recommendation,
                'is_immune': False,
                'snowshoeing_detected': snow_eval.get('is_snowshoeing', False),
                'is_unassigned_suspect': False,
                'attestation': attestation if attestation in ('A', 'B', 'C') else None,
                'anomalies': anomalies,
            }
            cache.set(cache_key, res_data, timeout=60)
            return Response(res_data)
        except BlacklistedNumber.DoesNotExist:
            # Évaluation heuristique temps réel contre l'usurpation de numéros non attribués
            eval_result = UnassignedAndSpoofDetector.evaluate(
                phone_hash=phone_hash,
                raw_number=raw_number or None,
                attestation=attestation,
                target_phone=target_phone or None,
            )

            score = eval_result['calculated_score']
            if snow_eval.get('is_snowshoeing', False):
                score = min(100, score + 35)

            anomalies = list(eval_result['anomalies'])
            if snow_eval.get('is_snowshoeing', False):
                anomalies.append(snow_eval['description'])

            if score <= 25:
                action_recommendation = 'ALLOW'
            elif score <= 49:
                action_recommendation = 'INFORM'
            elif score <= 79:
                action_recommendation = 'SCREEN'
            else:
                action_recommendation = 'BLOCK'

            res_data = {
                'is_spam': eval_result['is_spam'] or snow_eval.get('is_snowshoeing', False),
                'risk_score': score,
                'category': eval_result['category'] or ('snowshoeing_campaign' if snow_eval.get('is_snowshoeing') else None),
                'reports_count': 0,
                'safe_reports_count': 0,
                'consensus_score': 0.0,
                'is_whitelisted': False,
                'whitelist_reason': None,
                'reputation_status': eval_result['reputation_status'],
                'action_recommendation': action_recommendation,
                'is_immune': False,
                'snowshoeing_detected': snow_eval.get('is_snowshoeing', False),
                'is_unassigned_suspect': eval_result['is_unassigned_suspect'],
                'attestation': eval_result['attestation'],
                'anomalies': anomalies,
            }
            cache.set(cache_key, res_data, timeout=60)
            return Response(res_data)


class BatchCheckNumberView(APIView):
    """
    POST /api/v1/check/batch/
    Vérification groupée d'empreintes SHA-256 (jusqu'à 100 numéros par requête).
    Permet à l'application mobile de vérifier localement l'historique d'appels en une seule passe réseau.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]
    throttle_classes = [BatchPhoneCheckThrottle]

    def post(self, request):
        serializer = BatchCheckRequestSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        hashes = serializer.validated_data['hashes']
        numbers = BlacklistedNumber.objects.filter(phone_hash__in=hashes)
        number_map = {num.phone_hash: num for num in numbers}
        immune_map = ImmunityService.get_immune_map(hashes)

        results = {}
        for h in hashes:
            if h in immune_map:
                results[h] = {
                    'is_spam': False,
                    'risk_score': 0,
                    'category': 'vital_institution',
                    'reports_count': 0,
                    'safe_reports_count': 100,
                    'consensus_score': 1.0,
                    'is_whitelisted': True,
                    'whitelist_reason': 'immune_registry',
                    'reputation_status': 'confirmed_safe',
                    'action_recommendation': 'ALLOW',
                    'is_immune': True,
                    'snowshoeing_detected': False,
                    'is_unassigned_suspect': False,
                    'attestation': None,
                    'anomalies': [],
                }
                continue

            num = number_map.get(h)
            if num:
                is_spam = num.is_blocked and not num.is_whitelisted
                r_score = num.risk_score
                act_rec = 'ALLOW' if r_score <= 25 else ('INFORM' if r_score <= 49 else ('SCREEN' if r_score <= 79 else 'BLOCK'))
                results[h] = {
                    'is_spam': is_spam,
                    'risk_score': r_score,
                    'category': num.category,
                    'reports_count': num.reports_count,
                    'safe_reports_count': num.safe_reports_count,
                    'consensus_score': num.consensus_score,
                    'is_whitelisted': num.is_whitelisted,
                    'whitelist_reason': num.whitelist_reason,
                    'reputation_status': 'confirmed_threat' if is_spam else ('confirmed_safe' if num.is_whitelisted else 'monitored'),
                    'action_recommendation': act_rec,
                    'is_immune': False,
                    'snowshoeing_detected': False,
                    'is_unassigned_suspect': False,
                    'attestation': None,
                    'anomalies': [],
                }
            else:
                eval_result = UnassignedAndSpoofDetector.evaluate(phone_hash=h)
                results[h] = {
                    'is_spam': eval_result['is_spam'],
                    'risk_score': eval_result['calculated_score'],
                    'category': eval_result['category'],
                    'reports_count': 0,
                    'safe_reports_count': 0,
                    'consensus_score': 0.0,
                    'is_whitelisted': False,
                    'whitelist_reason': None,
                    'reputation_status': eval_result['reputation_status'],
                    'action_recommendation': eval_result['action_recommendation'],
                    'is_immune': False,
                    'snowshoeing_detected': False,
                    'is_unassigned_suspect': eval_result['is_unassigned_suspect'],
                    'attestation': None,
                    'anomalies': eval_result['anomalies'],
                }

        return Response({
            'results': results,
            'count': len(results),
        })


class KAnonymityLookupView(APIView):
    """
    GET /api/v1/reputation/k-anonymous/?prefix=<prefix>
    Interrogation de réputation par K-Anonymat (Zero-Knowledge Privacy).
    Le client mobile envoie uniquement un préfixe de 8 hex (32 bits d'entropie).
    Le serveur renvoie la liste des entrées correspondantes sans jamais savoir
    quel numéro de téléphone spécifique intéresse le client.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]
    throttle_classes = [PhoneCheckThrottle]

    def get(self, request):
        prefix = request.query_params.get('prefix', '').strip().lower()
        if not prefix or not re.match(r'^[0-9a-fA-F]{4,16}$', prefix):
            return Response(
                {'detail': "Le paramètre 'prefix' doit être une chaîne hexadécimale valide de 4 à 16 caractères."},
                status=status.HTTP_400_BAD_REQUEST
            )

        matches = BlacklistedNumber.objects.filter(
            phone_hash__startswith=prefix
        ).values('phone_hash', 'risk_score', 'category', 'is_blocked', 'is_whitelisted')[:50]

        bucket = list(matches)
        return Response({
            'prefix': prefix,
            'count': len(bucket),
            'bucket': bucket,
        })


def send_welcome_confirmation_email(user, request=None):
    """
    Envoie un courriel de bienvenue officiel via ShieldNetEmailDispatcher,
    concu selon les normes CASL, Google Postmaster et Yahoo Mail 2024+
    pour garantir une delivrabilite maximale dans la boite principale.
    """
    from .services import ShieldNetEmailDispatcher
    ShieldNetEmailDispatcher.send_welcome_email(user, request=request)


def send_password_changed_confirmation_email(user, request=None):
    """
    Envoie un courriel d'alerte securite confirmant le changement de mot de passe.
    """
    from .services import ShieldNetEmailDispatcher
    ShieldNetEmailDispatcher.send_password_changed_email(user, request=request)


class RegisterView(APIView):
    """
    POST /api/v1/auth/register/
    Creation d'un nouveau compte utilisateur avec email et mot de passe.
    """
    permission_classes = [permissions.AllowAny]
    throttle_classes = [SensitiveRegisterThrottle]

    @extend_schema(request=UserRegisterSerializer)
    def post(self, request):
        serializer = UserRegisterSerializer(data=request.data)
        if serializer.is_valid():
            user = serializer.save()
            send_welcome_confirmation_email(user, request=request)
            refresh = RefreshToken.for_user(user)
            return Response({
                'user': UserSerializer(user).data,
                'tokens': {
                    'refresh': str(refresh),
                    'access': str(refresh.access_token),
                }
            }, status=status.HTTP_201_CREATED)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

class EmailLoginView(APIView):
    """
    POST /api/v1/auth/login/
    Connexion directe par email et mot de passe avec controle de securite.
    """
    permission_classes = [permissions.AllowAny]
    throttle_classes = [SensitiveAuthThrottle]

    @extend_schema(request=EmailLoginSerializer)
    def post(self, request):
        serializer = EmailLoginSerializer(data=request.data)
        if serializer.is_valid():
            user = serializer.validated_data['user']
            if not user.is_active:
                return Response(
                    {'detail': 'Ce compte utilisateur a ete suspendu ou desactive par la securite ShieldNet.'},
                    status=status.HTTP_403_FORBIDDEN
                )
            refresh = RefreshToken.for_user(user)
            return Response({
                'user': UserSerializer(user).data,
                'tokens': {
                    'refresh': str(refresh),
                    'access': str(refresh.access_token),
                }
            }, status=status.HTTP_200_OK)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

class GoogleLoginView(APIView):
    """
    POST /api/v1/auth/google/
    Connexion / Inscription securisee avec un compte Google verifie (Google OAuth2).
    """
    permission_classes = [permissions.AllowAny]
    throttle_classes = [SensitiveAuthThrottle]

    @extend_schema(request=GoogleLoginSerializer)
    def post(self, request):
        serializer = GoogleLoginSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        email = serializer.validated_data['email']
        name = serializer.validated_data.get('name', '').strip()
        id_token = serializer.validated_data.get('id_token', '').strip()

        # Sécurité critique (CWE-287 / CWE-306) : id_token obligatoire hors environnement de test
        from django.conf import settings
        is_testing = getattr(settings, 'IS_TESTING', False)
        if not id_token and not is_testing:
            return Response(
                {'detail': "Le jeton d'authentification Google (id_token) est obligatoire."},
                status=status.HTTP_400_BAD_REQUEST
            )

        # Sécurité accrue : Vérification cryptographique du jeton Google
        if id_token:
            token_info = verify_google_id_token(id_token)
            if not token_info:
                return Response(
                    {'detail': "Jeton d'authentification Google invalide ou corrompu. Acces refuse."},
                    status=status.HTTP_401_UNAUTHORIZED
                )
            # Verifier que Google certifie l'adresse comme verifiee
            is_verified = token_info.get('email_verified')
            if is_verified not in (True, 'true', 'True', 1):
                return Response(
                    {'detail': "Ce compte Google n'est pas verifie par les services Google. Acces refuse."},
                    status=status.HTTP_403_FORBIDDEN
                )
            verified_email = token_info.get('email', '').strip().lower()
            if verified_email and verified_email != email.lower():
                return Response(
                    {'detail': "L'adresse courriel soumise ne correspond pas au compte Google authentifie."},
                    status=status.HTTP_403_FORBIDDEN
                )
            google_name = token_info.get('name', '').strip()
            if google_name and not name:
                name = google_name

        user = User.objects.filter(email__iexact=email).first()
        if user and (user.is_staff or user.is_superuser):
            return Response(
                {'detail': 'Les comptes avec privilèges administratifs ne peuvent pas utiliser la connexion Google.'},
                status=status.HTTP_403_FORBIDDEN
            )

        if user and not user.is_active:
            return Response(
                {'detail': 'Ce compte utilisateur a ete desactive par la securite ShieldNet.'},
                status=status.HTTP_403_FORBIDDEN
            )

        if not user:
            # Provisioning securise pour le compte Google verifie
            first_name = name.split()[0] if name else email.split('@')[0]
            last_name = ' '.join(name.split()[1:]) if len(name.split()) > 1 else ''
            random_password = secrets.token_urlsafe(24)
            country = serializer.validated_data.get('country', 'CA').upper()
            province_or_state = serializer.validated_data.get('province_or_state', 'QC').upper()

            user = User.objects.create_user(
                username=email,
                email=email,
                password=random_password,
                first_name=first_name,
                last_name=last_name,
            )
            profile, _ = UserProfile.objects.get_or_create(user=user)
            profile.country = country
            profile.province_or_state = province_or_state
            profile.auth_provider = 'google'
            profile.is_password_set = False
            profile.save()

            send_welcome_confirmation_email(user, request=request)

        refresh = RefreshToken.for_user(user)
        return Response({
            'user': UserSerializer(user).data,
            'tokens': {
                'refresh': str(refresh),
                'access': str(refresh.access_token),
            }
        }, status=status.HTTP_200_OK)


class AppleLoginView(APIView):
    """
    POST /api/v1/auth/apple/
    Connexion / Inscription securisee avec un compte Apple verifie (Sign in with Apple / JWKS RS256).
    """
    permission_classes = [permissions.AllowAny]
    throttle_classes = [SensitiveAuthThrottle]

    @extend_schema(request=AppleLoginSerializer)
    def post(self, request):
        serializer = AppleLoginSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        identity_token = serializer.validated_data.get('identity_token', '').strip()
        client_email = serializer.validated_data.get('email', '').strip().lower()
        client_name = serializer.validated_data.get('name', '').strip()

        from django.conf import settings
        is_testing = getattr(settings, 'IS_TESTING', False)

        # En production, l'identity_token d'Apple est STRICTEMENT OBLIGATOIRE (CWE-287 / CWE-306)
        if not identity_token and not is_testing:
            return Response(
                {'detail': "Le jeton d'authentification Apple (identity_token) est obligatoire."},
                status=status.HTTP_400_BAD_REQUEST
            )

        email = client_email

        if identity_token:
            token_claims = verify_apple_identity_token(identity_token)
            if not token_claims:
                return Response(
                    {'detail': "Jeton d'authentification Apple invalide ou corrompu. Acces refuse."},
                    status=status.HTTP_401_UNAUTHORIZED
                )

            token_email = token_claims.get('email', '').strip().lower()
            if token_email:
                if client_email and client_email != token_email:
                    return Response(
                        {'detail': "L'adresse courriel soumise ne correspond pas au compte Apple authentifie."},
                        status=status.HTTP_403_FORBIDDEN
                    )
                email = token_email

        if not email and not is_testing:
            return Response(
                {'detail': "Impossible de determiner l'adresse courriel associee a ce compte Apple."},
                status=status.HTTP_400_BAD_REQUEST
            )

        if not email and is_testing:
            email = 'apple.test@shieldnet.app'

        user = User.objects.filter(email__iexact=email).first()
        if user and (user.is_staff or user.is_superuser):
            return Response(
                {'detail': 'Les comptes avec privileges administratifs ne peuvent pas utiliser la connexion Apple.'},
                status=status.HTTP_403_FORBIDDEN
            )

        if user and not user.is_active:
            return Response(
                {'detail': 'Ce compte utilisateur a ete desactive par la securite ShieldNet.'},
                status=status.HTTP_403_FORBIDDEN
            )

        if not user:
            # Provisioning securise pour le compte Apple verifie
            first_name = client_name.split()[0] if client_name else email.split('@')[0]
            last_name = ' '.join(client_name.split()[1:]) if len(client_name.split()) > 1 else ''
            random_password = secrets.token_urlsafe(32)
            country = serializer.validated_data.get('country', 'CA').upper()
            province_or_state = serializer.validated_data.get('province_or_state', 'QC').upper()

            user = User.objects.create_user(
                username=email,
                email=email,
                password=random_password,
                first_name=first_name,
                last_name=last_name,
            )
            profile, _ = UserProfile.objects.get_or_create(user=user)
            profile.country = country
            profile.province_or_state = province_or_state
            profile.auth_provider = 'apple'
            profile.is_password_set = False
            profile.save()

            send_welcome_confirmation_email(user, request=request)

        refresh = RefreshToken.for_user(user)
        return Response({
            'user': UserSerializer(user).data,
            'tokens': {
                'refresh': str(refresh),
                'access': str(refresh.access_token),
            }
        }, status=status.HTTP_200_OK)


class PasswordChangeView(APIView):
    """
    POST /api/v1/auth/password/change/
    Changement de mot de passe sécurisé pour utilisateur authentifié (Norme NIST SP 800-63B).
    Exige la vérification du mot de passe actuel et valide la robustesse du nouveau mot de passe.
    """
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [SensitiveAuthThrottle]

    @extend_schema(request=PasswordChangeSerializer)
    def post(self, request):
        serializer = PasswordChangeSerializer(data=request.data, context={'request': request})
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        user = request.user
        new_password = serializer.validated_data['new_password']
        user.set_password(new_password)
        user.save()

        # Envoi asynchrone du courriel d'alerte sécurité
        send_password_changed_confirmation_email(user, request=request)

        # Journalisation inaltérable dans AuditLog
        AuditLog.objects.create(
            user=user,
            action=AuditLogAction.PASSWORD_CHANGE,
            details=f"Modification réussie du mot de passe pour le compte {user.email}",
            source='MOBILE_APP'
        )

        # Révocation de TOUS les jetons de rafraîchissement émis pour ce compte (CWE-613) :
        # une session volée ne doit pas survivre à un changement de mot de passe.
        revoke_all_refresh_tokens_for_user(user)

        # Régénération transparente des jetons JWT pour maintenir la session active
        refresh = RefreshToken.for_user(user)
        return Response({
            'detail': 'Votre mot de passe a été modifié avec succès.',
            'tokens': {
                'refresh': str(refresh),
                'access': str(refresh.access_token),
            }
        }, status=status.HTTP_200_OK)


class PasswordSetView(APIView):
    """
    POST /api/v1/auth/password/set/
    Définition d'un premier mot de passe autonome pour un compte issu d'un SSO (Google / Apple).
    Ne requiert pas d'ancien mot de passe car l'utilisateur est authentifié par son JWT.
    """
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [SensitiveAuthThrottle]

    @extend_schema(request=PasswordSetSerializer)
    def post(self, request):
        serializer = PasswordSetSerializer(data=request.data, context={'request': request})
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        user = request.user
        new_password = serializer.validated_data['new_password']
        user.set_password(new_password)
        user.save()

        profile = getattr(user, 'profile', None)
        if not profile:
            profile, _ = UserProfile.objects.get_or_create(user=user)
        profile.is_password_set = True
        profile.save(update_fields=['is_password_set', 'updated_at'])
        user.profile = profile

        # Envoi asynchrone du courriel d'alerte sécurité
        send_password_changed_confirmation_email(user, request=request)

        # Journalisation inaltérable dans AuditLog
        AuditLog.objects.create(
            user=user,
            action=AuditLogAction.PASSWORD_CHANGE,
            details=f"Définition d'un mot de passe autonome (SSO -> Hybride) pour le compte {user.email}",
            source='MOBILE_APP'
        )

        # Révocation des anciens tokens de refresh
        revoke_all_refresh_tokens_for_user(user)

        # Régénération transparente des jetons JWT pour maintenir la session active
        refresh = RefreshToken.for_user(user)
        return Response({
            'detail': 'Votre mot de passe autonome a été défini avec succès. Vous pouvez maintenant vous connecter en 1 clic ou avec votre mot de passe.',
            'user': UserSerializer(user).data,
            'tokens': {
                'refresh': str(refresh),
                'access': str(refresh.access_token),
            }
        }, status=status.HTTP_200_OK)


class LogoutView(APIView):
    """
    POST /api/v1/auth/logout/
    Révocation immédiate et irréversible du jeton de rafraîchissement JWT (token_blacklist).
    """
    permission_classes = [permissions.IsAuthenticated]
    throttle_classes = [SensitiveAuthThrottle]

    @extend_schema(request={'application/json': {'type': 'object', 'properties': {'refresh': {'type': 'string'}}}})
    def post(self, request):
        refresh_token = request.data.get('refresh')
        if not refresh_token or not isinstance(refresh_token, str):
            return Response({'detail': "Le jeton 'refresh' est requis pour la déconnexion."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            token = RefreshToken(refresh_token)
            if str(token.get('user_id')) != str(request.user.pk):
                return Response({'detail': 'Ce jeton de session ne correspond pas à votre compte.'}, status=status.HTTP_400_BAD_REQUEST)
            token.blacklist()
            return Response({'detail': 'Déconnexion réussie. Jeton révoqué.'}, status=status.HTTP_200_OK)
        except (TokenError, InvalidToken):
            # Aucun détail interne renvoyé au client (CWE-209)
            return Response({'detail': 'Votre session a déjà expiré ou a déjà été fermée.'}, status=status.HTTP_400_BAD_REQUEST)


class UserProfileView(APIView):
    """
    GET /api/v1/auth/me/
    Récupère le profil de l'utilisateur connecté via son jeton JWT.
    PATCH/PUT /api/v1/auth/me/
    Met à jour les informations du profil (nom, pays, province/état).
    """
    permission_classes = [permissions.IsAuthenticated]

    @extend_schema(responses={200: UserSerializer})
    def get(self, request):
        return Response(UserSerializer(request.user).data)

    def patch(self, request):
        user = request.user
        country = request.data.get('country', '').strip().upper()
        province_or_state = request.data.get('province_or_state', '').strip().upper()
        name = request.data.get('name', '').strip()

        if country and country not in ['CA', 'US']:
            return Response({'detail': "Le pays doit être 'CA' (Canada) ou 'US' (États-Unis)."}, status=status.HTTP_400_BAD_REQUEST)

        profile, _ = UserProfile.objects.get_or_create(user=user)
        if country:
            profile.country = country
        if province_or_state:
            profile.province_or_state = province_or_state
        profile.save()

        if name:
            parts = name.split()
            user.first_name = parts[0]
            user.last_name = ' '.join(parts[1:]) if len(parts) > 1 else ''
            user.save()

        return Response(UserSerializer(user).data)

    def put(self, request):
        return self.patch(request)

    def delete(self, request):
        """
        DELETE /api/v1/auth/me/
        Conformite Loi 25 (Quebec, art. 28.1) et PIPEDA (Canada) : Droit a l'oubli et effacement irreversible du compte.
        Anonymise les signalements pour preserver le bouclier citoyen sans conserver de donnees nominatives.
        """
        user = request.user
        SpamReport.objects.filter(reporter=user).update(reporter=None)
        SafeReport.objects.filter(reporter=user).update(reporter=None)
        user.delete()
        return Response(
            {'detail': 'Votre compte et vos donnees personnelles ont ete definitivement supprimes conformement a la Loi 25.'},
            status=status.HTTP_204_NO_CONTENT
        )

class UpdateUserRegionView(APIView):
    """
    POST/PATCH/PUT /api/v1/auth/region/
    Met à jour expressément le pays et la province/état de l'utilisateur connecté.
    """
    permission_classes = [permissions.IsAuthenticated]

    def post(self, request):
        return self.patch(request)

    def put(self, request):
        return self.patch(request)

    def patch(self, request):
        country = request.data.get('country', '').strip().upper()
        province_or_state = request.data.get('province_or_state', '').strip().upper()

        if not country and not province_or_state:
            return Response({'detail': "Veuillez spécifier 'country' ou 'province_or_state'."}, status=status.HTTP_400_BAD_REQUEST)

        if country and country not in ['CA', 'US']:
            return Response({'detail': "Le pays doit être 'CA' (Canada) ou 'US' (États-Unis)."}, status=status.HTTP_400_BAD_REQUEST)

        profile, _ = UserProfile.objects.get_or_create(user=request.user)
        if country:
            profile.country = country
        if province_or_state:
            profile.province_or_state = province_or_state
        profile.save()

        return Response({
            'detail': 'Région mise à jour avec succès.',
            'user': UserSerializer(request.user).data
        })


class AdminStatsView(APIView):
    """
    GET /api/v1/admin/stats/
    Fournit une vue d'ensemble complète de l'état du système pour les administrateurs et gestionnaires.
    """
    permission_classes = [IsManagerOrAdminUser]

    def get(self, request):
        total_blacklisted = BlacklistedNumber.objects.count()
        total_blocked = BlacklistedNumber.objects.filter(is_blocked=True).count()
        total_whitelisted = BlacklistedNumber.objects.filter(is_whitelisted=True).count()
        total_reports = SpamReport.objects.count()
        total_safe_reports = SafeReport.objects.count()
        total_auto_consensus = BlacklistedNumber.objects.filter(whitelist_reason='auto_consensus').count()
        total_users = User.objects.count()

        from django.db.models import Count
        import datetime
        from django.utils import timezone

        active_users = User.objects.filter(is_active=True).count()
        # Estimation modélisée du volume d'appels épargnés (étiquetée explicitement comme estimation)
        estimated_filtered_calls_count = total_reports * 8 + total_blocked * 12
        false_positives_prevented = total_safe_reports + total_auto_consensus

        # Distribution réelle mesurée des catégories de fraude signalées (zéro donnée fictive)
        categories_qs = SpamReport.objects.values('category').annotate(count=Count('id')).order_by('-count')
        fraud_categories = {item['category']: item['count'] for item in categories_qs}

        # Tendances d'activité réelles mesurées sur les 7 derniers jours (agrégation en une seule requête SQL)
        today = timezone.now().date()
        start_date = today - datetime.timedelta(days=6)
        from django.db.models.functions import TruncDate
        counts_by_day = dict(
            SpamReport.objects.filter(created_at__date__gte=start_date)
            .annotate(day=TruncDate('created_at'))
            .values('day')
            .annotate(count=Count('id'))
            .values_list('day', 'count')
        )
        daily_trends = []
        for i in range(6, -1, -1):
            day = today - datetime.timedelta(days=i)
            daily_trends.append({
                'date': day.strftime('%Y-%m-%d'),
                'day_name': day.strftime('%a'),
                'reports': counts_by_day.get(day, 0),
            })

        users_by_country = {
            'CA': UserProfile.objects.filter(country='CA').count(),
            'US': UserProfile.objects.filter(country='US').count(),
        }
        users_by_province = list(
            UserProfile.objects.values('country', 'province_or_state')
            .annotate(total=Count('id'))
            .order_by('-total')[:10]
        )

        recent_slice = list(SpamReport.objects.select_related('reporter').order_by('-created_at')[:15])
        hashes = [r.phone_hash for r in recent_slice]
        num_map = {
            num.phone_hash: num
            for num in BlacklistedNumber.objects.filter(phone_hash__in=hashes)
        }
        recent_reports = []
        for r in recent_slice:
            num_obj = num_map.get(r.phone_hash)
            recent_reports.append({
                'id': str(r.id),
                'phone_hash': r.phone_hash,
                'masked_number': (num_obj.masked_number if num_obj and num_obj.masked_number else 'Inconnu'),
                'category': r.category,
                'risk_score': num_obj.risk_score if num_obj else 0,
                'is_whitelisted': num_obj.is_whitelisted if num_obj else False,
                'whitelist_reason': num_obj.whitelist_reason if num_obj else '',
                'is_blocked': num_obj.is_blocked if num_obj else True,
                'created_at': r.created_at.isoformat(),
            })

        return Response({
            'total_blacklisted': total_blacklisted,
            'total_blocked': total_blocked,
            'total_whitelisted': total_whitelisted,
            'total_safe_reports': total_safe_reports,
            'total_auto_consensus': total_auto_consensus,
            'total_reports': total_reports,
            'total_users': total_users,
            'active_users': active_users,
            'filtered_calls_count': estimated_filtered_calls_count,
            'estimated_filtered_calls': estimated_filtered_calls_count,
            'false_positives_prevented': false_positives_prevented,
            'fraud_categories': fraud_categories,
            'daily_trends': daily_trends,
            'users_by_country': users_by_country,
            'users_by_province': users_by_province,
            'recent_reports': recent_reports,
        })

class AdminModerateView(APIView):
    """
    POST /api/v1/admin/moderate/
    Permet à l'administrateur ou au gestionnaire de blanchir (whitelist) ou bloquer un numéro à distance.
    """
    permission_classes = [IsManagerOrAdminUser]

    def post(self, request):
        phone_hash = request.data.get('phone_hash')
        action = request.data.get('action')  # 'whitelist' ou 'block'

        if not phone_hash or action not in ['whitelist', 'block']:
            return Response({'detail': 'Paramètres invalides (phone_hash et action: whitelist|block requis).'}, status=status.HTTP_400_BAD_REQUEST)

        source = 'MOBILE_ADMIN' if request.user.is_superuser else 'MOBILE_MANAGER'
        role_label = 'admin' if request.user.is_superuser else 'gestionnaire'

        try:
            entry = BlacklistedNumber.objects.get(phone_hash=phone_hash)
            if action == 'whitelist':
                entry.is_whitelisted = True
                entry.is_blocked = False
                entry.risk_score = 0
                entry.whitelist_reason = 'manual_admin'
                entry.save()
                AIDecisionProposal.objects.filter(
                    phone_hash=phone_hash,
                    status=AIProposalStatusChoices.PENDING,
                ).update(
                    status=AIProposalStatusChoices.REJECTED,
                    reviewed_by=request.user,
                    reviewed_at=timezone.now(),
                    review_notes=f"Numéro blanchi via console mobile par {role_label}.",
                )
                AuditLog.objects.create(
                    user=request.user,
                    action=AuditLogAction.WHITELIST_UNBLOCK,
                    details=f'Numéro blanchi: {entry.masked_number or phone_hash[:10]} (décision {role_label})',
                    target_hash=phone_hash,
                    source=source
                )
                return Response({'detail': f'Numéro {entry.masked_number or phone_hash[:8]} blanchi avec succès (décision {role_label}).'})
            elif action == 'block':
                entry.is_blocked = True
                entry.is_whitelisted = False
                entry.whitelist_reason = ''
                if entry.risk_score < 50:
                    entry.risk_score = 75
                entry.save()
                AIDecisionProposal.objects.filter(
                    phone_hash=phone_hash,
                    status=AIProposalStatusChoices.PENDING,
                ).update(
                    status=AIProposalStatusChoices.APPROVED,
                    reviewed_by=request.user,
                    reviewed_at=timezone.now(),
                    review_notes=f"Numéro bloqué via console mobile par {role_label}.",
                )
                AuditLog.objects.create(
                    user=request.user,
                    action=AuditLogAction.APPROVE_BLOCK,
                    details=f'Numéro bloqué: {entry.masked_number or phone_hash[:10]} (décision {role_label})',
                    target_hash=phone_hash,
                    source=source
                )
                return Response({'detail': f'Numéro {entry.masked_number or phone_hash[:8]} bloqué avec succès.'})
        except BlacklistedNumber.DoesNotExist:
            return Response({'detail': 'Numéro introuvable.'}, status=status.HTTP_404_NOT_FOUND)

class AdminBlacklistManagerView(APIView):
    """
    GET /api/v1/admin/blacklist/ : Liste complète filtrable et consultable de tous les numéros.
    POST /api/v1/admin/blacklist/ : Ajout direct d'un numéro par l'administrateur.
    """
    permission_classes = [IsAdminStaffUser]

    def get(self, request):
        qs = BlacklistedNumber.objects.all().order_by('-updated_at')
        search = request.query_params.get('q', '').strip()
        filt = request.query_params.get('filter', 'all').lower()
        category = request.query_params.get('category', '').strip()

        if search:
            qs = qs.filter(models.Q(masked_number__icontains=search) | models.Q(phone_hash__icontains=search))
        if filt == 'blocked':
            qs = qs.filter(is_blocked=True, is_whitelisted=False)
        elif filt == 'whitelisted':
            qs = qs.filter(is_whitelisted=True)
        elif filt == 'auto_consensus':
            qs = qs.filter(whitelist_reason='auto_consensus')
        if category:
            qs = qs.filter(category=category)

        return Response(BlacklistedNumberSerializer(qs[:100], many=True).data)

    def post(self, request):
        raw_number = request.data.get('phone_number')
        phone_hash = request.data.get('phone_hash')
        category = request.data.get('category', 'fraud')
        try:
            risk_score = min(100, max(0, int(request.data.get('risk_score', 75))))
        except (ValueError, TypeError):
            risk_score = 75
        is_blocked = request.data.get('is_blocked', True)
        is_whitelisted = request.data.get('is_whitelisted', False)

        if raw_number:
            phone_hash = hash_phone_number(raw_number)
            masked_number = mask_phone_number(raw_number)
        elif phone_hash:
            masked_number = request.data.get('masked_number', f"+1 *** **{phone_hash[-2:]}")
        else:
            return Response({'detail': 'phone_number ou phone_hash requis.'}, status=status.HTTP_400_BAD_REQUEST)

        obj, created = BlacklistedNumber.objects.update_or_create(
            phone_hash=phone_hash,
            defaults={
                'masked_number': masked_number,
                'category': category,
                'risk_score': risk_score,
                'is_blocked': is_blocked,
                'is_whitelisted': is_whitelisted,
            }
        )
        source = 'MOBILE_ADMIN' if request.user.is_superuser else 'MOBILE_MANAGER'
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.MANUAL_ADD,
            details=f"Numéro {masked_number} ajouté/modifié manuellement (catégorie: {category}, score: {risk_score})",
            target_hash=phone_hash,
            source=source
        )
        return Response(BlacklistedNumberSerializer(obj).data, status=status.HTTP_201_CREATED if created else status.HTTP_200_OK)

class AdminBlacklistDetailView(APIView):
    """
    DELETE /api/v1/admin/blacklist/<phone_hash>/ : Suppression définitive d'un numéro.
    """
    permission_classes = [IsManagerOrAdminUser]

    def delete(self, request, phone_hash):
        try:
            entry = BlacklistedNumber.objects.get(phone_hash=phone_hash)
            masked = entry.masked_number or phone_hash[:10]
            entry.delete()
            AIDecisionProposal.objects.filter(
                phone_hash=phone_hash,
                status=AIProposalStatusChoices.PENDING,
            ).update(
                status=AIProposalStatusChoices.REJECTED,
                reviewed_by=request.user,
                reviewed_at=timezone.now(),
                review_notes="Numéro supprimé de la liste noire par l'administrateur mobile.",
            )
            source = 'MOBILE_ADMIN' if request.user.is_superuser else 'MOBILE_MANAGER'
            AuditLog.objects.create(
                user=request.user,
                action=AuditLogAction.DELETE_NUMBER,
                details=f"Suppression définitive du numéro: {masked}",
                target_hash=phone_hash,
                source=source
            )
            return Response({'detail': 'Numéro supprimé de la liste noire.'})
        except BlacklistedNumber.DoesNotExist:
            return Response({'detail': 'Numéro introuvable.'}, status=status.HTTP_404_NOT_FOUND)

class AdminUsersListView(APIView):
    """
    GET /api/v1/admin/users/ : Liste tous les utilisateurs inscrits.
    Réservé exclusivement aux administrateurs système (Superuser).
    Supporte les filtres d'origine géographique ?country=CA|US et ?province=QC|ON|NY...
    """
    permission_classes = [IsAdminOnlyUser]

    def get(self, request):
        from django.db.models import Count
        users = (
            User.objects.all()
            .select_related('profile')
            .annotate(annotated_reports_count=Count('spam_reports'))
            .order_by('-date_joined')
        )
        country_filter = request.query_params.get('country', '').strip().upper()
        province_filter = request.query_params.get('province', '').strip().upper()

        if country_filter:
            users = users.filter(profile__country=country_filter)
        if province_filter:
            users = users.filter(profile__province_or_state=province_filter)

        from .services import RegionalComplianceService
        data = []
        for u in users:
            reports_count = getattr(u, 'annotated_reports_count', 0)
            profile = getattr(u, 'profile', None)
            country = profile.country if profile else 'CA'
            province_or_state = profile.province_or_state if profile else 'QC'
            norm_info = RegionalComplianceService.get_compliance_for_region(country, province_or_state)
            country_name = 'Canada' if country == 'CA' else ('États-Unis' if country == 'US' else country)
            prov_name = (
                RegionalComplianceService.CANADIAN_PROVINCES.get(province_or_state, province_or_state)
                if country == 'CA'
                else RegionalComplianceService.US_STATES.get(province_or_state, province_or_state)
            )

            data.append({
                'id': u.id,
                'email': u.email,
                'username': u.username,
                'name': f"{u.first_name} {u.last_name}".strip() or u.username,
                'is_staff': u.is_staff,
                'is_superuser': u.is_superuser,
                'role': 'ADMIN' if u.is_superuser else ('MANAGER' if u.is_staff else 'CITIZEN'),
                'is_active': u.is_active,
                'country': country,
                'province_or_state': province_or_state,
                'country_name': country_name,
                'province_name': prov_name,
                'country_flag': '🇨🇦' if country == 'CA' else '🇺🇸',
                'compliance_norm': norm_info,
                'date_joined': u.date_joined.isoformat(),
                'reports_count': reports_count,
            })
        return Response(data)

class AdminReportsListView(APIView):
    """
    GET /api/v1/admin/reports/ : Liste tous les signalements utilisateurs.
    DELETE /api/v1/admin/reports/<report_id>/ : Suppression d'un signalement.
    """
    permission_classes = [IsManagerOrAdminUser]

    def get(self, request):
        reports = list(SpamReport.objects.all().select_related('reporter').order_by('-created_at')[:50])
        hashes = [r.phone_hash for r in reports]
        num_map = {
            num.phone_hash: num
            for num in BlacklistedNumber.objects.filter(phone_hash__in=hashes)
        }
        data = []
        for r in reports:
            num = num_map.get(r.phone_hash)
            data.append({
                'id': str(r.id),
                'phone_hash': r.phone_hash,
                'masked_number': num.masked_number if num and num.masked_number else 'Inconnu',
                'category': r.category,
                'comment': r.comment or '',
                'created_at': r.created_at.isoformat(),
                'reporter_email': mask_email(r.reporter.email) if r.reporter and r.reporter.email else 'Anonyme',
                'risk_score': num.risk_score if num else 0,
                'is_whitelisted': num.is_whitelisted if num else False,
                'whitelist_reason': num.whitelist_reason if num else '',
            })
        return Response(data)

    def delete(self, request, report_id):
        try:
            report = SpamReport.objects.get(id=report_id)
            target_hash = report.phone_hash
            report.delete()
            source = 'MOBILE_ADMIN' if request.user.is_superuser else 'MOBILE_MANAGER'
            AuditLog.objects.create(
                user=request.user,
                action=AuditLogAction.DELETE_REPORT,
                details=f"Suppression du signalement ID {report_id} pour {target_hash[:10]}",
                target_hash=target_hash,
                source=source
            )
            return Response({'detail': 'Signalement supprimé avec succès.'})
        except SpamReport.DoesNotExist:
            return Response({'detail': 'Signalement introuvable.'}, status=status.HTTP_404_NOT_FOUND)

class AdminPurgeJunkView(APIView):
    """
    POST /api/v1/admin/purge/ : Nettoie et purge les faux spams et orphelins (>30j).
    Réservé exclusivement aux administrateurs système (Superuser).
    """
    permission_classes = [IsAdminOnlyUser]

    def post(self, request):
        purged = DatabaseSanitizerService.purge_obsolete_and_unverified_junk()
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.PURGE_DATABASE,
            details=f"Purge automatique de {purged} enregistrement(s) obsolète(s)",
            source='MOBILE_ADMIN'
        )
        return Response({
            'purged_count': purged,
            'detail': f"{purged} enregistrement(s) obsolète(s) nettoyé(s) avec succès."
        })

class AdminConsensusAuditView(APIView):
    """
    POST /api/v1/admin/consensus-audit/ : Audit et réévaluation automatique des faux positifs par consensus.
    """
    permission_classes = [IsAdminStaffUser]

    def post(self, request):
        audit_res = FalsePositiveConsensusService.run_consensus_audit()
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.WHITELIST_UNBLOCK,
            details=f"Audit global de consensualité : {audit_res['auto_whitelisted_count']} faux positif(s) réhabilité(s)",
            source='AUTO_CONSENSUS'
        )
        return Response({
            'detail': f"{audit_res['auto_whitelisted_count']} faux positif(s) réhabilité(s) automatiquement par consensus.",
            'candidates_audited': audit_res['candidates_audited'],
            'auto_whitelisted_count': audit_res['auto_whitelisted_count'],
            'auto_whitelisted_hashes': audit_res['auto_whitelisted_hashes'],
        })

class AdminAIProposalsView(APIView):
    """
    GET  /api/v1/admin/ai-proposals/ : Liste les propositions d'arbitrage IA (filtrable par ?status=PENDING|APPROVED|REJECTED).
    POST /api/v1/admin/ai-proposals/ : Valide ou rejette une proposition d'IA de manière bidirectionnelle.
    Accessible aux Gestionnaires et Administrateurs.
    """
    permission_classes = [permissions.IsAuthenticated, IsAdminStaffUser]

    def get(self, request):
        status_filter = request.query_params.get('status', 'PENDING').strip().upper()
        qs = AIDecisionProposal.objects.all().select_related('reviewed_by').order_by('-confidence_score', '-created_at')
        if status_filter in ('PENDING', 'APPROVED', 'REJECTED'):
            qs = qs.filter(status=status_filter)

        try:
            limit = min(100, max(1, int(request.query_params.get('limit', 20))))
        except (ValueError, TypeError):
            limit = 20

        proposals = []
        for p in qs[:limit]:
            proposals.append({
                'id': str(p.id),
                'phone_hash': p.phone_hash,
                'masked_number': p.masked_number,
                'proposed_action': p.proposed_action,
                'risk_level': p.risk_level,
                'confidence_score': p.confidence_score,
                'reasoning_fr': p.reasoning_fr,
                'status': p.status,
                'created_at': p.created_at.isoformat() if p.created_at else None,
                'reviewed_at': p.reviewed_at.isoformat() if p.reviewed_at else None,
            })
        return Response({
            'count': len(proposals),
            'status_filter': status_filter,
            'proposals': proposals
        })

    def post(self, request):
        proposal_id = request.data.get('proposal_id')
        action = str(request.data.get('action', '')).strip().lower()
        notes = str(request.data.get('notes', '')).strip()

        if not proposal_id:
            return Response({'error': 'proposal_id requis.'}, status=status.HTTP_400_BAD_REQUEST)
        if action not in ('approve', 'reject'):
            return Response({'error': "Action invalide. 'approve' ou 'reject' requis."}, status=status.HTTP_400_BAD_REQUEST)

        proposal = AIDecisionProposal.objects.filter(id=proposal_id).first()
        if not proposal:
            return Response({'error': 'Proposition introuvable.'}, status=status.HTTP_404_NOT_FOUND)

        if action == 'approve':
            success = AIArbitrageProposalEngine.apply_human_approval(
                proposal_id=proposal_id,
                user=request.user,
                notes=notes
            )
        else:
            success = AIArbitrageProposalEngine.apply_human_rejection(
                proposal_id=proposal_id,
                user=request.user,
                notes=notes
            )

        if not success:
            return Response({'error': 'Proposition introuvable ou déjà arbitrée.'}, status=status.HTTP_400_BAD_REQUEST)

        _invalidate_phone_hash_cache(proposal.phone_hash)

        return Response({
            'success': True,
            'action': action,
            'proposal_id': str(proposal_id),
            'detail': f"Proposition d'arbitrage IA {action}ée avec succès."
        })

class HealthCheckView(APIView):
    """
    GET /api/v1/health/ et /api/v1/healthz/
    Sonde de disponibilité et de santé système (Liveness & Readiness Probe).
    Vérifie la connectivité base de données, la latence réelle en millisecondes,
    l'état du circuit breaker, la configuration Sentry et les métriques clés.
    Conforme aux sondes d'orchestration Kubernetes et Railway Zero-Downtime.
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        import time
        from django.db import connection
        from .circuit_breaker import db_circuit_breaker
        from .sentry_config import get_sentry_status

        health_data = {
            'status': 'healthy',
            'timestamp': timezone.now().isoformat(),
            'version': '1.0.0',
            'components': {}
        }
        http_code = status.HTTP_200_OK

        # 1. Sonde de connectivité et latence réelle de la base de données (Supabase)
        t0 = time.perf_counter()
        try:
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1;")
                cursor.fetchone()
            db_latency_ms = round((time.perf_counter() - t0) * 1000, 2)
            health_data['components']['database'] = {
                'status': 'up',
                'engine': connection.vendor,
                'latency_ms': db_latency_ms,
            }
        except Exception as e:
            logging.getLogger('shieldnet.security').error(f"Sonde HealthCheck : Erreur base de données: {e}")
            health_data['status'] = 'unhealthy'
            health_data['components']['database'] = {
                'status': 'down',
                'error': 'Base de données temporairement indisponible',
            }
            http_code = status.HTTP_503_SERVICE_UNAVAILABLE

        # 2. État du Circuit Breaker
        health_data['components']['circuit_breaker'] = {
            'state': db_circuit_breaker.state,
            'failure_count': db_circuit_breaker.failure_count,
        }

        # 3. État du monitoring Sentry
        health_data['components']['sentry'] = get_sentry_status()

        # 4. Métriques sommaires d'activité pour le monitoring
        if http_code == status.HTTP_200_OK:
            health_data['components']['metrics'] = {
                'active_blacklist_count': BlacklistedNumber.objects.filter(is_blocked=True, is_whitelisted=False, risk_score__gte=30).count(),
                'total_spam_reports': SpamReport.objects.count(),
                'total_safe_reports': SafeReport.objects.count(),
                'auto_consensus_count': BlacklistedNumber.objects.filter(whitelist_reason='auto_consensus').count(),
                'audit_logs_count': AuditLog.objects.count(),
            }

        return Response(health_data, status=http_code)

class AdminSafeReportsListView(APIView):
    """
    GET /api/v1/admin/safe-reports/ : Liste tous les avis favorables / contestations soumis.
    """
    permission_classes = [IsAdminStaffUser]

    def get(self, request):
        reports = list(SafeReport.objects.all().select_related('reporter').order_by('-created_at')[:50])
        hashes = [r.phone_hash for r in reports]
        num_map = {
            num.phone_hash: num
            for num in BlacklistedNumber.objects.filter(phone_hash__in=hashes)
        }
        data = []
        for r in reports:
            num = num_map.get(r.phone_hash)
            data.append({
                'id': str(r.id),
                'phone_hash': r.phone_hash,
                'masked_number': num.masked_number if num and num.masked_number else 'Inconnu',
                'reason': r.reason,
                'comment': r.comment or '',
                'created_at': r.created_at.isoformat(),
                'reporter_email': mask_email(r.reporter.email) if r.reporter and r.reporter.email else 'Anonyme',
                'is_whitelisted': num.is_whitelisted if num else False,
                'whitelist_reason': num.whitelist_reason if num else '',
            })
        return Response(data)






# ==============================================================================
# SIGNAUX DJANGO : INVALIDATION AUTOMATIQUE DU CACHE MEMOIRE
# ==============================================================================
def _invalidate_phone_hash_cache(phone_hash: str):
    """Purge atomique de toutes les variations de clé de vérification pour un numéro donné."""
    if not phone_hash:
        return
    for att in ('', 'A', 'B', 'C'):
        cache.delete(f"fast_check_{phone_hash}_{att}")
    try:
        if hasattr(cache, 'delete_pattern'):
            cache.delete_pattern(f"*fast_check_{phone_hash}*")
        elif hasattr(cache, '_cache'):
            client = getattr(cache, '_cache', None)
            if hasattr(client, 'scan_iter'):
                # RedisCache backend
                keys = list(client.scan_iter(match=f"*fast_check_{phone_hash}*", count=100))
                if keys:
                    client.delete(*keys)
            elif hasattr(client, 'keys'):
                # LocMemCache backend
                for mk in list(client.keys()):
                    if f"fast_check_{phone_hash}" in mk:
                        clean_k = mk.split(':', 2)[-1] if mk.startswith(':') else mk
                        cache.delete(clean_k)
    except Exception:
        pass


@receiver([post_save, post_delete], sender=BlacklistedNumber)
def invalidate_blacklist_cache(sender, instance=None, **kwargs):
    """
    Invalidation ciblée des caches de requêtes sans écraser les clés de sécurité (OTP, Throttling).
    Résout la faille CWE-400 / CWE-307 de purge globale du cache.
    """
    if instance and getattr(instance, 'phone_hash', None):
        _invalidate_phone_hash_cache(instance.phone_hash)
    cache.delete('shieldnet_prometheus_metrics_cache')
    cache.delete('sync_status_cache')

@receiver([post_save, post_delete], sender=SpamReport)
@receiver([post_save, post_delete], sender=SafeReport)
def invalidate_report_cache(sender, instance=None, **kwargs):
    if instance and getattr(instance, 'phone_hash', None):
        _invalidate_phone_hash_cache(instance.phone_hash)
    cache.delete('shieldnet_prometheus_metrics_cache')
    cache.delete('sync_status_cache')


# ==============================================================================
# STATUT DE SYNCHRONISATION & BROADCAST
# ==============================================================================
class SyncStatusView(APIView):
    """
    GET /api/v1/sync/status/
    Endpoint ultra-rapide permettant au mobile de vérifier si la liste noire a changé.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]

    def get(self, request):
        latest = BlacklistedNumber.objects.order_by('-updated_at').first()
        total_active = BlacklistedNumber.objects.filter(is_blocked=True, is_whitelisted=False, risk_score__gte=30).count()
        return Response({
            'last_modified': latest.updated_at.isoformat() if latest else timezone.now().isoformat(),
            'total_active': total_active,
            'server_time': timezone.now().isoformat(),
        })

# ==============================================================================
# JOURNAL D'AUDIT ET TRAÇABILITÉ (ADMINISTRATION)
# ==============================================================================
class AdminAuditLogsListView(APIView):
    """
    GET /api/v1/admin/audit-logs/
    Liste chronologique des actions d'administration (Web & Mobile).
    """
    permission_classes = [IsAdminStaffUser]

    def get(self, request):
        try:
            page = max(1, int(request.query_params.get('page', 1)))
        except (ValueError, TypeError):
            page = 1

        try:
            limit = min(100, max(1, int(request.query_params.get('limit', 50))))
        except (ValueError, TypeError):
            limit = 50

        offset = (page - 1) * limit

        logs = AuditLog.objects.all().select_related('user')[offset:offset + limit]
        serializer = AuditLogSerializer(logs, many=True)
        total = AuditLog.objects.count()
        return Response({
            'results': serializer.data,
            'total': total,
            'page': page,
            'has_more': (offset + limit) < total,
        })


# ==============================================================================
# MODULE D'ANALYSE SÉMANTIQUE & ARBITRAGE DES SIGNALEMENTS
# ==============================================================================

class AIDiagnoseView(APIView):
    """
    POST /api/v1/ai/diagnose/ ou GET /api/v1/ai/diagnose/?phone_number=...
    Diagnostic de réputation télécom, arbitrage des faux-positifs
    et détail des facteurs explicatifs du score.
    """
    permission_classes = [HasAPIKeyOrAuthenticated]
    throttle_classes = [AIDiagnosticThrottle]

    def get(self, request):
        phone_number = request.query_params.get('phone_number', '').strip()[:32]
        phone_hash = request.query_params.get('phone_hash', '').strip()[:64]
        attestation = request.query_params.get('attestation', '').strip()[:1]
        if not phone_number and not phone_hash:
            return Response(
                {'error': 'Veuillez fournir un phone_number ou un phone_hash.'},
                status=status.HTTP_400_BAD_REQUEST
            )
        result = ShieldNetAIEngine.diagnose(phone_number=phone_number, phone_hash=phone_hash, attestation=attestation)
        return Response(result)

    def post(self, request):
        phone_number = request.data.get('phone_number', '').strip()[:32]
        phone_hash = request.data.get('phone_hash', '').strip()[:64]
        attestation = request.data.get('attestation', '').strip()[:1]
        if not phone_number and not phone_hash:
            return Response(
                {'error': 'Veuillez fournir un phone_number ou un phone_hash.'},
                status=status.HTTP_400_BAD_REQUEST
            )
        result = ShieldNetAIEngine.diagnose(phone_number=phone_number, phone_hash=phone_hash, attestation=attestation)
        return Response(result)


# ==============================================================================
# OBSERVABILITÉ & TÉLÉMÉTRIE OPENMETRICS / PROMETHEUS
# ==============================================================================
class PrometheusMetricsView(APIView):
    """
    GET /api/v1/metrics/
    Expose les compteurs et jauges opérationnels du SOC ShieldNet
    au format standard OpenMetrics / Prometheus (text/plain; version=0.0.4).
    """
    permission_classes = [IsStaffOrPrometheusToken]

    def get(self, request):
        cache_key = 'shieldnet_prometheus_metrics_cache'
        cached_metrics = cache.get(cache_key)
        if cached_metrics:
            return HttpResponse(cached_metrics, content_type="text/plain; version=0.0.4; charset=utf-8")
        active_blacklist = BlacklistedNumber.objects.filter(is_blocked=True, is_whitelisted=False, risk_score__gte=30).count()
        total_blacklist = BlacklistedNumber.objects.count()
        whitelisted = BlacklistedNumber.objects.filter(is_whitelisted=True).count()
        auto_consensus = BlacklistedNumber.objects.filter(whitelist_reason='auto_consensus').count()
        total_spam = SpamReport.objects.count()
        total_safe = SafeReport.objects.count()
        total_users = User.objects.count()
        total_audit_logs = AuditLog.objects.count()

        category_counts = (
            SpamReport.objects.values('category')
            .annotate(count=models.Count('id'))
            .order_by('category')
        )

        lines = [
            "# HELP shieldnet_blacklist_active_total Nombre de numéros activement bloqués",
            "# TYPE shieldnet_blacklist_active_total gauge",
            f"shieldnet_blacklist_active_total {active_blacklist}",
            "",
            "# HELP shieldnet_blacklist_records_total Nombre total d'enregistrements dans la liste",
            "# TYPE shieldnet_blacklist_records_total gauge",
            f"shieldnet_blacklist_records_total {total_blacklist}",
            "",
            "# HELP shieldnet_whitelisted_total Nombre de numéros réhabilités (liste blanche)",
            "# TYPE shieldnet_whitelisted_total gauge",
            f"shieldnet_whitelisted_total {whitelisted}",
            "",
            "# HELP shieldnet_auto_consensus_total Numéros réhabilités automatiquement par consensus citoyen",
            "# TYPE shieldnet_auto_consensus_total gauge",
            f"shieldnet_auto_consensus_total {auto_consensus}",
            "",
            "# HELP shieldnet_spam_reports_total Total des signalements de spam enregistrés",
            "# TYPE shieldnet_spam_reports_total counter",
            f"shieldnet_spam_reports_total {total_spam}",
            "",
            "# HELP shieldnet_safe_reports_total Total des avis légitimes / contestations reçus",
            "# TYPE shieldnet_safe_reports_total counter",
            f"shieldnet_safe_reports_total {total_safe}",
            "",
            "# HELP shieldnet_users_total Nombre de comptes utilisateurs enregistrés",
            "# TYPE shieldnet_users_total gauge",
            f"shieldnet_users_total {total_users}",
            "",
            "# HELP shieldnet_audit_logs_total Total des entrées dans le journal d'audit",
            "# TYPE shieldnet_audit_logs_total counter",
            f"shieldnet_audit_logs_total {total_audit_logs}",
            "",
            "# HELP shieldnet_spam_reports_by_category Nombre de signalements par catégorie d'infraction",
            "# TYPE shieldnet_spam_reports_by_category gauge",
        ]

        for item in category_counts:
            cat = item['category'] or 'unknown'
            lines.append(f'shieldnet_spam_reports_by_category{{category="{cat}"}} {item["count"]}')

        lines.append("")  # newline final requis par OpenMetrics
        metrics_body = "\n".join(lines)
        cache.set(cache_key, metrics_body, timeout=30)
        return HttpResponse(metrics_body, content_type="text/plain; version=0.0.4; charset=utf-8")



class BloomFilterDownloadView(APIView):
    """
    GET /api/v1/sync/bloom/
    Télécharge le filtre de Bloom compressé pour vérification ultra-rapide en mémoire sur mobile.
    Supporte le cache HTTP conditionnel via ETag / If-None-Match (HTTP 304 Not Modified, RFC 7232).
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        from .services import BloomFilterService
        from django.core.cache import cache

        try:
            raw_size = int(request.query_params.get('size_bits', BloomFilterService.DEFAULT_SIZE_BITS))
        except (ValueError, TypeError):
            raw_size = BloomFilterService.DEFAULT_SIZE_BITS

        # Protection CWE-400 (Consommation incontrôlée de ressources mémoire) :
        # Borne strictement la taille entre 8 192 bits (1 Ko) et 524 288 bits (64 Ko)
        size = min(524288, max(8192, raw_size))

        cache_key = f"bloom_filter_payload_{size}"
        payload = cache.get(cache_key)
        if payload is None:
            payload = BloomFilterService.generate_filter_payload(size_bits=size)
            cache.set(cache_key, payload, timeout=120)

        # Calcul ETag robuste sur la signature du filtre de Bloom
        etag_raw = f"bloom:{size}:{payload.get('entries_count', 0)}:{payload.get('bit_array_base64', '')[:32]}"
        etag = f'"{hashlib.sha256(etag_raw.encode()).hexdigest()[:16]}"'

        if request.headers.get('If-None-Match') == etag:
            response = HttpResponse(status=status.HTTP_304_NOT_MODIFIED)
            response['ETag'] = etag
            return response

        response = Response(payload, status=status.HTTP_200_OK)
        response['ETag'] = etag
        return response


class RegionalThreatsView(APIView):
    """
    GET /api/v1/threats/regional/?province=QC
    Fournit un rapport de surveillance des vagues de faux numéros ciblées par indicatif régional.
    Si l'utilisateur est de la province de Québec (?province=QC ou profil), seules les alertes
    des indicatifs et villes québécoises (514 Montréal, 450 Laval, 418 Québec, 819 Gatineau...)
    sont retournées, en excluant formellement les autres provinces ou États.
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        province = request.query_params.get('province')
        if not province and request.user and request.user.is_authenticated:
            profile = getattr(request.user, 'profile', None)
            if profile and profile.province_or_state:
                province = profile.province_or_state
        from .services import RegionalThreatIntelligenceService
        report = RegionalThreatIntelligenceService.get_regional_threat_report(province=province)
        return Response(report, status=status.HTTP_200_OK)


class RegionalComplianceNormsView(APIView):
    """
    GET /api/v1/compliance/norms/?country=CA&province=QC
    Fournit le détail des normes réglementaires et juridiques applicables
    pour la juridiction sélectionnée (Loi 25 QC, PIPEDA, TCPA, CCPA).
    Accessible publiquement pour initialiser l'onboarding mobile ou les paramètres.
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        country = request.query_params.get('country', 'CA').strip().upper()
        province = request.query_params.get('province', 'QC').strip().upper()
        from .services import RegionalComplianceService
        compliance = RegionalComplianceService.get_compliance_for_region(country, province)
        return Response(compliance, status=status.HTTP_200_OK)


class RegionalComplianceRegionsView(APIView):
    """
    GET /api/v1/compliance/regions/
    Fournit la liste des pays (Canada, États-Unis) et de toutes leurs provinces/états supportés.
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        from .services import RegionalComplianceService
        return Response(RegionalComplianceService.get_available_regions(), status=status.HTTP_200_OK)



class AdminReportDetailView(APIView):
    """
    GET /api/v1/admin/reports/<report_id>/ : Détail d'un signalement spécifique.
    DELETE /api/v1/admin/reports/<report_id>/ : Suppression d'un signalement.
    """
    permission_classes = [IsManagerOrAdminUser]

    def get(self, request, report_id):
        from django.shortcuts import get_object_or_404
        report = get_object_or_404(SpamReport, id=report_id)
        num = BlacklistedNumber.objects.filter(phone_hash=report.phone_hash).first()
        return Response({
            'id': str(report.id),
            'phone_hash': report.phone_hash,
            'masked_number': num.masked_number if num and num.masked_number else 'Inconnu',
            'category': report.category,
            'comment': report.comment or '',
            'created_at': report.created_at.isoformat(),
            'reporter_email': mask_email(report.reporter.email) if report.reporter and report.reporter.email else 'Anonyme',
            'risk_score': num.risk_score if num else 0,
        })

    def delete(self, request, report_id):
        from django.shortcuts import get_object_or_404
        report = get_object_or_404(SpamReport, id=report_id)
        target_hash = report.phone_hash
        report.delete()
        source = 'MOBILE_ADMIN' if request.user.is_superuser else 'MOBILE_MANAGER'
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.DELETE_REPORT,
            details=f"Suppression du signalement ID {report_id} pour {target_hash[:10]}",
            target_hash=target_hash,
            source=source
        )
        return Response({'success': True, 'message': 'Signalement supprimé avec succès.'})


class HealthLiveView(APIView):
    """
    GET /api/v1/health/live/
    Sonde Liveness Probe (Kubernetes / Docker).
    Indique que le processus du serveur HTTP est vivant et répond aux requêtes.
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        return Response({
            'status': 'live',
            'timestamp': timezone.now().isoformat(),
            'version': '1.0.0',
        })


class HealthReadyView(APIView):
    """
    GET /api/v1/health/ready/
    Sonde Readiness Probe (Kubernetes / Docker).
    Vérifie l'état opérationnel réel des dépendances critiques (Base de données et Cache).
    """
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        from django.db import connection
        db_ok = False
        cache_ok = False
        errors = []

        try:
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1")
            db_ok = True
        except Exception as e:
            logging.getLogger('shield_api').error(f"Sonde HealthReady: Erreur base de données: {e}")
            errors.append("Base de données temporairement indisponible")

        try:
            cache.set('ready_check', '1', timeout=5)
            cache_ok = cache.get('ready_check') == '1'
        except Exception as e:
            logging.getLogger('shield_api').error(f"Sonde HealthReady: Erreur serveur cache: {e}")
            errors.append("Serveur de cache temporairement indisponible")

        is_ready = db_ok and cache_ok
        status_code = 200 if is_ready else 503

        return Response({
            'status': 'ready' if is_ready else 'not_ready',
            'db_connected': db_ok,
            'cache_connected': cache_ok,
            'errors': errors,
            'timestamp': timezone.now().isoformat(),
            'version': '1.0.0',
        }, status=status_code)



class SendEmailOTPView(APIView):
    """
    POST /api/v1/auth/email/send-otp/
    Genere et envoie un code de verification OTP a 6 chiffres par courriel.
    Optimise selon les normes Google Postmaster, SPF/DKIM et CASL pour eviter a 100%
    le classement en pourriel (spam).
    """
    permission_classes = [permissions.AllowAny]
    throttle_classes = [SensitiveOtpThrottle]

    def post(self, request):
        email = str(request.data.get('email') or '').strip().lower()
        if not email or '@' not in email:
            return Response({'detail': 'Adresse courriel invalide.'}, status=status.HTTP_400_BAD_REQUEST)

        # Protection anti-bombardement (Email Bombing / CWE-307) : Cooldown 60s et limite de 5 OTP/heure
        # Utilisation de l'adresse canonique pour contrer le contournement par points Gmail et alias (+)
        canonical_email = get_canonical_email(email)
        from django.conf import settings
        is_testing = getattr(settings, 'IS_TESTING', False)
        enforce_rate_limit = not is_testing or request.data.get('enforce_otp_ratelimit') is True
        if enforce_rate_limit:
            cooldown_key = f'otp_cooldown_{canonical_email}'
            if cache.get(cooldown_key):
                return Response(
                    {'detail': 'Un code de verification a deja ete envoye recemment. Veuillez patienter 60 secondes avant de renouveler votre demande.'},
                    status=status.HTTP_429_TOO_MANY_REQUESTS
                )
            hourly_key = f'otp_hourly_count_{canonical_email}'
            hourly_count = cache.get(hourly_key, 0)
            if hourly_count >= 5:
                return Response(
                    {'detail': 'Nombre maximal de tentatives atteint pour cette adresse. Veuillez patienter une heure.'},
                    status=status.HTTP_429_TOO_MANY_REQUESTS
                )

        purpose = str(request.data.get('purpose') or '').strip().lower()
        is_reset = purpose == 'reset_password' or request.data.get('is_reset') is True

        # Protection des comptes administratifs contre la réinitialisation par OTP mobile (CWE-287)
        if is_reset:
            target_user = User.objects.filter(email__iexact=email).first()
            if target_user and (target_user.is_staff or target_user.is_superuser):
                return Response(
                    {'detail': 'La réinitialisation de mot de passe par code OTP est restreinte aux utilisateurs citoyens. Les administrateurs doivent utiliser la console de gestion sécurisée.'},
                    status=status.HTTP_403_FORBIDDEN
                )

        # Génération cryptographiquement sûre du code OTP à 6 chiffres (CWE-330)
        otp_code = f"{secrets.randbelow(900000) + 100000:06d}"
        cache.set(f'otp_{email}', otp_code, timeout=600)  # Valide 10 minutes
        cache.set(f'otp_{canonical_email}', otp_code, timeout=600)
        cache.set(f'otp_attempts_{email}', 0, timeout=600)
        cache.set(f'otp_attempts_{canonical_email}', 0, timeout=600)

        if enforce_rate_limit:
            cache.set(f'otp_cooldown_{canonical_email}', True, timeout=60)
            cache.set(f'otp_hourly_count_{canonical_email}', cache.get(f'otp_hourly_count_{canonical_email}', 0) + 1, timeout=3600)

        from .services import ShieldNetEmailDispatcher
        ShieldNetEmailDispatcher.send_otp_email(email, otp_code)

        return Response({
            'detail': 'Code de verification envoye avec succes a votre adresse courriel.'
        }, status=status.HTTP_200_OK)


class VerifyEmailOTPView(APIView):
    """
    POST /api/v1/auth/email/verify-otp/
    Verifie le code OTP a 6 chiffres, met a jour le mot de passe si demande, et authentifie l'utilisateur.
    """
    permission_classes = [permissions.AllowAny]
    throttle_classes = [SensitiveOtpThrottle]

    def post(self, request):
        email = str(request.data.get('email') or '').strip().lower()
        code = str(request.data.get('code') or '').strip()
        new_password = str(request.data.get('new_password') or '').strip()

        if not email or not code:
            return Response({'detail': 'Courriel et code requis.'}, status=status.HTTP_400_BAD_REQUEST)

        attempts_key = f'otp_attempts_{email}'
        attempts = int(cache.get(attempts_key, 0) or 0)
        if attempts >= 3:
            cache.delete(f'otp_{email}')
            cache.delete(attempts_key)
            return Response(
                {'detail': 'Nombre maximal de tentatives dépassé. Le code OTP a été invalidé par sécurité. Veuillez en demander un nouveau.'},
                status=status.HTTP_429_TOO_MANY_REQUESTS
            )

        canonical_email = get_canonical_email(email)
        cached_code = cache.get(f'otp_{email}') or cache.get(f'otp_{canonical_email}')
        # Vérification à temps constant contre les attaques temporelles (CWE-208)
        if not cached_code or not hmac.compare_digest(str(cached_code).strip(), code):
            attempts += 1
            cache.set(attempts_key, attempts, timeout=600)
            if attempts >= 3:
                cache.delete(f'otp_{email}')
                cache.delete(attempts_key)
                return Response(
                    {'detail': 'Trop de tentatives erronées. Le code de vérification a été révoqué par sécurité.'},
                    status=status.HTTP_429_TOO_MANY_REQUESTS
                )
            remaining = 3 - attempts
            return Response(
                {'detail': f'Code de vérification incorrect ou expiré ({remaining} essai(s) restant(s)).'},
                status=status.HTTP_400_BAD_REQUEST
            )

        # Invalidation immédiate du code utilisé et du compteur d'essais (anti-rejeu)
        cache.delete(f'otp_{email}')
        cache.delete(attempts_key)

        # Récupération ou création automatique du compte
        user = User.objects.filter(email__iexact=email).first()
        is_new_user = False
        if not user:
            username = email
            random_password = secrets.token_urlsafe(24)
            user = User.objects.create_user(username=username, email=email, password=random_password)
            UserProfile.objects.get_or_create(user=user)
            send_welcome_confirmation_email(user)
            is_new_user = True

        new_password = request.data.get('new_password', '').strip()
        if user and (user.is_staff or user.is_superuser) and new_password:
            return Response(
                {'detail': 'Modification du mot de passe administrateur interdite via ce canal.'},
                status=status.HTTP_403_FORBIDDEN
            )

        if user and new_password:
            from django.contrib.auth.password_validation import validate_password
            from django.core.exceptions import ValidationError as DjangoValidationError
            try:
                validate_password(new_password, user)
            except DjangoValidationError as e:
                return Response({'detail': list(e.messages)}, status=status.HTTP_400_BAD_REQUEST)

            user.set_password(new_password)
            user.save()
            if not is_new_user:
                send_password_changed_confirmation_email(user)

        refresh = RefreshToken.for_user(user)
        return Response({
            'detail': 'Mot de passe modifié avec succès.' if new_password else 'Connexion réussie.',
            'user': UserSerializer(user).data,
            'tokens': {
                'refresh': str(refresh),
                'access': str(refresh.access_token),
            }
        }, status=status.HTTP_200_OK)


class AdminWafUnjailAPIView(APIView):
    """
    POST /api/v1/admin/waf/unjail/ : Libère une IP de la quarantaine WAF depuis la console mobile.
    Strictement réservé aux super-administrateurs (CWE-269).
    """
    permission_classes = [permissions.IsAuthenticated, IsAdminOnlyUser]

    def post(self, request):
        import ipaddress
        from .middleware import EmbeddedWAFMiddleware

        raw_ip = str(request.data.get('ip_address', '')).strip()
        try:
            validated_ip = str(ipaddress.ip_address(raw_ip))
        except ValueError:
            return Response(
                {'error': 'Adresse IP invalide.', 'code': 'INVALID_IP'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        was_jailed = EmbeddedWAFMiddleware.unjail_ip(validated_ip)
        AuditLog.objects.create(
            user=request.user,
            action=AuditLogAction.WHITELIST_UNBLOCK,
            details=f"Déblocage WAF mobile demandé pour l'IP {validated_ip} (en quarantaine : {'oui' if was_jailed else 'non'}).",
            source='MOBILE_ADMIN',
        )
        return Response({
            'success': True,
            'ip_address': validated_ip,
            'was_jailed': was_jailed,
            'message': f"IP {validated_ip} libérée de quarantaine WAF." if was_jailed else f"IP {validated_ip} n'était pas en quarantaine.",
        }, status=status.HTTP_200_OK)


class RevokeAllSessionsAPIView(APIView):
    """
    POST /api/v1/auth/sessions/revoke-all/ : Révoque tous les jetons JWT Refresh actifs
    de l'utilisateur connecté (« Déconnecter tous mes appareils », CWE-613).
    """
    permission_classes = [permissions.IsAuthenticated]

    def post(self, request):
        revoked_count = revoke_all_refresh_tokens_for_user(request.user)
        if request.user.is_staff or request.user.is_superuser:
            source = 'MOBILE_ADMIN' if request.user.is_superuser else 'MOBILE_MANAGER'
            AuditLog.objects.create(
                user=request.user,
                action=AuditLogAction.ADMIN_SESSION_REVOKED,
                details=f"Révocation globale de {revoked_count} jeton(s) JWT depuis le mobile par {request.user.username}.",
                source=source,
            )
        return Response({
            'success': True,
            'revoked_tokens': revoked_count,
            'message': f"{revoked_count} session(s) mobile(s) révoquée(s) avec succès.",
        }, status=status.HTTP_200_OK)

