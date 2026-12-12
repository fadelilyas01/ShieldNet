import os
import sys
from pathlib import Path
from datetime import timedelta
from dotenv import load_dotenv
from django.core.exceptions import ImproperlyConfigured

BASE_DIR = Path(__file__).resolve().parent.parent

# 1. Détection de l'environnement (séparation stricte dev / staging / prod / test)
IS_TESTING = (len(sys.argv) > 1 and sys.argv[1] == 'test') or ('pytest' in sys.argv[0])
env_detected = os.environ.get('DJANGO_ENV', os.environ.get('ENVIRONMENT', '')).strip().lower()
is_railway = bool(os.environ.get('RAILWAY_PROJECT_ID') or os.environ.get('RAILWAY_ENVIRONMENT'))
IS_PRODUCTION = (env_detected == 'production') or is_railway

# Chargement hiérarchique des fichiers d'environnement :
# - En production : charge .env.production en priorité si présent, sinon .env
# - En développement / test : charge .env
env_file_production = BASE_DIR / '.env.production'
env_file_default = BASE_DIR / '.env'
if IS_PRODUCTION and env_file_production.exists():
    load_dotenv(env_file_production)
elif env_file_default.exists():
    load_dotenv(env_file_default)

# 2. Mode Débogage (DEBUG) : Strictement False en production par défaut
debug_env = os.environ.get('DJANGO_DEBUG', os.environ.get('DEBUG', '')).strip().lower()
if debug_env in ('true', '1', 'yes'):
    DEBUG = True
elif debug_env in ('false', '0', 'no'):
    DEBUG = False
else:
    DEBUG = False if IS_PRODUCTION else True

if DEBUG and IS_PRODUCTION and not IS_TESTING:
    import warnings
    warnings.warn("AVERTISSEMENT SÉCURITÉ : Mode DEBUG actif en production !")

# 3. SECRETS : Résolution multi-alias et validation de robustesse (Zero-Crash)
SECRET_KEY = (
    os.environ.get('SECRET_KEY') or
    os.environ.get('DJANGO_SECRET_KEY') or
    ''
).strip().strip('"\'')

if not SECRET_KEY:
    if DEBUG or IS_TESTING:
        import secrets
        SECRET_KEY = 'dev-ephemeral-' + secrets.token_hex(24)
    else:
        raise ImproperlyConfigured("SECRET_KEY est obligatoire en production (définir SECRET_KEY ou DJANGO_SECRET_KEY).")

API_KEY = (
    os.environ.get('API_KEY') or
    os.environ.get('SHIELDNET_API_KEY') or
    ''
).strip().strip('"\'')

if not API_KEY:
    if DEBUG or IS_TESTING:
        API_KEY = 'dev-local-api-key-test-do-not-use-in-prod'
    else:
        raise ImproperlyConfigured("API_KEY est obligatoire en production (définir API_KEY ou SHIELDNET_API_KEY).")

HASH_SALT = (
    os.environ.get('HASH_SALT') or
    os.environ.get('PHONE_HASH_SALT') or
    ''
).strip().strip('"\'')

if not HASH_SALT:
    if DEBUG or IS_TESTING:
        HASH_SALT = 'dev-local-hash-salt-test-do-not-use-in-prod'
    else:
        raise ImproperlyConfigured("HASH_SALT est obligatoire en production (définir HASH_SALT ou PHONE_HASH_SALT).")

# Sécurité OAuth Google, Apple & Collecte des Métriques Prometheus (Pillars 1 & 8)
GOOGLE_CLIENT_ID = os.environ.get('GOOGLE_CLIENT_ID', '').strip().strip('"\'')
APPLE_CLIENT_ID = os.environ.get('APPLE_CLIENT_ID', os.environ.get('APPLE_BUNDLE_ID', '')).strip().strip('"\'')
PROMETHEUS_METRICS_TOKEN = os.environ.get('PROMETHEUS_METRICS_TOKEN', '').strip().strip('"\'')

# 4. ALLOWED_HOSTS : Parsing résilient & auto-inclusion des domaines Railway et locaux
raw_hosts = os.environ.get('ALLOWED_HOSTS', '').strip().strip('"\'')
hosts_set = set()

if raw_hosts:
    for h in raw_hosts.split(','):
        cleaned_host = h.strip().strip('"\'')
        # Exclusion propre du wildcard '*' en production sans faire crasher l'application
        if cleaned_host and cleaned_host != '*':
            hosts_set.add(cleaned_host)

# Hôtes locaux et plateformes de conteneurs autorisés (zéro wildcard sur domaines partagés)
hosts_set.update([
    'localhost',
    '127.0.0.1',
    '[::1]',
    'api.shieldnet.app',
    'admin.shieldnet.app',
])

# Détection automatique du domaine Railway injecté dynamiquement
railway_public = os.environ.get('RAILWAY_PUBLIC_DOMAIN', '').strip().strip('"\'')
if railway_public:
    hosts_set.add(railway_public)

railway_private = os.environ.get('RAILWAY_PRIVATE_DOMAIN', '').strip().strip('"\'')
if railway_private:
    hosts_set.add(railway_private)

railway_static = os.environ.get('RAILWAY_STATIC_URL', '').strip().strip('"\'')
if railway_static:
    hosts_set.add(railway_static.replace('https://', '').replace('http://', '').split('/')[0])

ALLOWED_HOSTS = sorted(list(hosts_set))

# Proxies de confiance pour la détermination sécurisée de l'adresse IP (CWE-290 / CWE-345)
# Seules ces adresses peuvent transmettre X-Forwarded-For. À restreindre au réseau interne
# réel de la plateforme d'hébergement (ex. plage privée Railway) via la variable TRUSTED_PROXIES.
raw_trusted_proxies = os.environ.get('TRUSTED_PROXIES', '127.0.0.1,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16').strip()
TRUSTED_PROXIES = set(filter(None, [p.strip() for p in raw_trusted_proxies.split(',')]))

# CF-Connecting-IP n'est pris en compte que si l'API est réellement servie derrière Cloudflare.
TRUST_CLOUDFLARE_HEADER = os.environ.get('TRUST_CLOUDFLARE_HEADER', 'False').lower() in ('true', '1', 'yes')

INSTALLED_APPS = [
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',

    # Applications tierces
    'rest_framework',
    'rest_framework_simplejwt.token_blacklist',
    'corsheaders',
    'drf_spectacular',

    # Applications locales
    'shield_api',
]

MIDDLEWARE = [
    'shieldnet_backend.settings.APIVersionHeaderMiddleware',
    'shield_api.middleware.CorrelationIdMiddleware',
    'shield_api.middleware.EmbeddedWAFMiddleware',
    'django.middleware.security.SecurityMiddleware',
    'whitenoise.middleware.WhiteNoiseMiddleware',
    'django.middleware.gzip.GZipMiddleware',
    'corsheaders.middleware.CorsMiddleware',
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'shield_api.middleware.AdminTwoFactorMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
    'shield_api.middleware.IdempotencyMiddleware',
]

ROOT_URLCONF = 'shieldnet_backend.urls'

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [BASE_DIR / 'templates'],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.debug',
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
            ],
        },
    },
]

WSGI_APPLICATION = 'shieldnet_backend.wsgi.application'

# Architecture Haute Disponibilité (HA), Supabase & Clustering PostgreSQL
db_conn_max_age = int(os.environ.get('DB_CONN_MAX_AGE', '300' if IS_PRODUCTION else '0'))
database_url = (
    os.environ.get('DATABASE_URL') or
    os.environ.get('DATABASE_PUBLIC_URL') or
    os.environ.get('DATABASE_PRIVATE_URL') or
    os.environ.get('POSTGRES_URL') or
    os.environ.get('SUPABASE_DB_URL') or
    os.environ.get('SUPABASE_DATABASE_URL') or
    os.environ.get('POSTGRESQL_URL') or
    ''
).strip().strip('"\'')

if database_url and not IS_TESTING:
    import dj_database_url

    # Compatibilité Supabase Supavisor / PgBouncer :
    # Le port 6543 correspond au Transaction Pooler (requiert CONN_MAX_AGE=0 pour éviter les désynchronisations de session)
    is_transaction_pooler = ':6543' in database_url
    effective_conn_max_age = 0 if is_transaction_pooler else db_conn_max_age

    default_db_config = dj_database_url.parse(
        database_url,
        conn_max_age=effective_conn_max_age,
        conn_health_checks=True,
        ssl_require=True,
    )

    # Durcissement SSL obligatoire pour Supabase et PostgreSQL managé (CWE-319)
    default_db_config.setdefault('OPTIONS', {})
    if 'sslmode' not in default_db_config['OPTIONS']:
        default_db_config['OPTIONS']['sslmode'] = 'require'

    DATABASES = {
        'default': default_db_config,
    }

    # Support du replica en lecture si configuré (DATABASE_REPLICA_URL)
    replica_url = os.environ.get('DATABASE_REPLICA_URL', '').strip().strip('"\'')
    if replica_url:
        replica_db_config = dj_database_url.parse(
            replica_url,
            conn_max_age=effective_conn_max_age,
            conn_health_checks=True,
            ssl_require=True,
        )
        replica_db_config.setdefault('OPTIONS', {})
        if 'sslmode' not in replica_db_config['OPTIONS']:
            replica_db_config['OPTIONS']['sslmode'] = 'require'
        DATABASES['replica'] = replica_db_config

elif os.environ.get('POSTGRES_DB') and not IS_TESTING:
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.postgresql',
            'NAME': os.environ.get('POSTGRES_DB', 'shieldnet_db'),
            'USER': os.environ.get('POSTGRES_USER', 'shieldnet_user'),
            'PASSWORD': os.environ.get('POSTGRES_PASSWORD', ''),
            'HOST': os.environ.get('POSTGRES_HOST', 'localhost'),
            'PORT': os.environ.get('POSTGRES_PORT', '5432'),
            'CONN_MAX_AGE': db_conn_max_age,
            'CONN_HEALTH_CHECKS': True,
        }
    }
else:
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.sqlite3',
            'NAME': BASE_DIR / 'db.sqlite3',
        }
    }

AUTH_PASSWORD_VALIDATORS = [
    {'NAME': 'django.contrib.auth.password_validation.UserAttributeSimilarityValidator'},
    {'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator'},
    {'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator'},
    {'NAME': 'django.contrib.auth.password_validation.NumericPasswordValidator'},
]

AUTHENTICATION_BACKENDS = [
    'shield_api.backends.EmailOrUsernameModelBackend',
    'django.contrib.auth.backends.ModelBackend',
]

LANGUAGE_CODE = 'fr-ca'
TIME_ZONE = 'America/Toronto'
USE_I18N = True
USE_TZ = True

STATIC_URL = 'static/'
STATIC_ROOT = BASE_DIR / 'staticfiles'
STATIC_ROOT.mkdir(parents=True, exist_ok=True)
STORAGES = {
    'default': {
        'BACKEND': 'django.core.files.storage.FileSystemStorage',
    },
    'staticfiles': {
        'BACKEND': 'whitenoise.storage.CompressedStaticFilesStorage',
    },
}

DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'

# URL d'administration secrète et dynamique (Obscurcissement contre le ciblage automatisé des bots SOC)
DJANGO_ADMIN_URL = os.environ.get('DJANGO_ADMIN_URL', 'shield-ops-gateway').strip().strip('/')
if not DJANGO_ADMIN_URL:
    DJANGO_ADMIN_URL = 'shield-ops-gateway'

LOGIN_REDIRECT_URL = f'/{DJANGO_ADMIN_URL}/'
LOGIN_URL = f'/{DJANGO_ADMIN_URL}/login/'

# Configuration CORS et CSRF durcie pour la production
if DEBUG:
    cors_raw = os.environ.get('CORS_ALLOWED_ORIGINS', '')
    if cors_raw:
        CORS_ALLOWED_ORIGINS = [o.strip() for o in cors_raw.split(',') if o.strip()]
        CORS_ALLOW_ALL_ORIGINS = False
    else:
        CORS_ALLOW_ALL_ORIGINS = True
else:
    # En production : interdiction absolue de CORS_ALLOW_ALL_ORIGINS
    CORS_ALLOW_ALL_ORIGINS = False
    cors_raw = os.environ.get('CORS_ALLOWED_ORIGINS', '')
    if cors_raw:
        CORS_ALLOWED_ORIGINS = [o.strip() for o in cors_raw.split(',') if o.strip()]
    else:
        CORS_ALLOWED_ORIGINS = [
            'https://admin.shieldnet.app',
            'https://shieldnet.app',
        ]

# Origines de confiance CSRF (obligatoires sous HTTPS pour l'accès web & admin en Django 4+)
csrf_raw = os.environ.get('CSRF_TRUSTED_ORIGINS', '')
csrf_origins_set = set()

if csrf_raw:
    for o in csrf_raw.split(','):
        cleaned_origin = o.strip().strip('"\'')
        if cleaned_origin:
            csrf_origins_set.add(cleaned_origin)

# Domaines Railway toujours sécurisés pour CSRF
csrf_origins_set.add('https://*.railway.app')
csrf_origins_set.add('https://*.up.railway.app')

if railway_public:
    csrf_origins_set.add(f'https://{railway_public}')

if not DEBUG:
    derived_origins = set(CORS_ALLOWED_ORIGINS)
    for host in ALLOWED_HOSTS:
        if host not in ('*', '127.0.0.1', 'localhost', '[::1]', '10.0.2.2'):
            if host.startswith('.'):
                derived_origins.add(f'https://*{host}')
            else:
                derived_origins.add(f'https://{host}')
    csrf_origins_set.update(derived_origins)
else:
    csrf_origins_set.update(['http://localhost:8000', 'http://127.0.0.1:8000'])

CSRF_TRUSTED_ORIGINS = sorted(list(csrf_origins_set))
CSRF_FAILURE_VIEW = 'shield_api.admin_views.custom_csrf_failure_view'

# Configuration Django REST Framework, Sécurité & Rate Limiting (Throttling)
REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': (
        'rest_framework_simplejwt.authentication.JWTAuthentication',
        'rest_framework.authentication.SessionAuthentication',
    ),
    'DEFAULT_PERMISSION_CLASSES': (
        'shield_api.permissions.HasAPIKeyOrAuthenticated',
    ),
    'DEFAULT_THROTTLE_CLASSES': [
        'rest_framework.throttling.AnonRateThrottle',
        'rest_framework.throttling.UserRateThrottle',
    ],
    'DEFAULT_THROTTLE_RATES': {
        'anon': '120/minute',  # Protection globale contre les attaques DoS / Brute-force
        'user': '600/minute',
        'sensitive_auth': '10/minute',       # Anti-brute force sur Login, Apple/Google OAuth, Password Change
        'sensitive_otp': '5/minute',         # Anti-bombardement d'e-mails et brute-force OTP
        'sensitive_register': '5/minute',    # Anti-création de comptes automatisés
        'strict_report': '15/hour',          # Anti-pollution de réputation et spam reports
        'phone_check': '60/minute',          # Anti-scraping / moissonnage unitaire
        'batch_phone_check': '10/minute',    # Anti-exfiltration groupée
        'ai_diagnose': '10/minute',          # Protection des ressources IA / calcul intensif
    },
    'DEFAULT_SCHEMA_CLASS': 'drf_spectacular.openapi.AutoSchema',
    'EXCEPTION_HANDLER': 'shield_api.exceptions.shieldnet_exception_handler',
}

SIMPLE_JWT = {
    # Durcissement rotation & durée de vie courte des jetons (Global Rule #6 / CWE-613)
    'ACCESS_TOKEN_LIFETIME': timedelta(minutes=int(os.environ.get('JWT_ACCESS_TOKEN_MINUTES', '15'))),
    'REFRESH_TOKEN_LIFETIME': timedelta(days=int(os.environ.get('JWT_REFRESH_TOKEN_DAYS', '7'))),
    'ROTATE_REFRESH_TOKENS': True,
    'BLACKLIST_AFTER_ROTATION': True,
    'UPDATE_LAST_LOGIN': True,
}

SPECTACULAR_SETTINGS = {
    'TITLE': 'ShieldNet API',
    'DESCRIPTION': 'API REST Collaborative pour le filtrage anti-spam d\'appels et SMS',
    'VERSION': '1.0.0',
    'SERVE_INCLUDE_SCHEMA': False,
    'SERVE_PERMISSIONS': (
        ['rest_framework.permissions.AllowAny']
        if (DEBUG or IS_TESTING)
        else ['shield_api.permissions.IsAdminStaffUser']
    ),
}


# Caching Configuration (Redis en Production avec Fallback LocMem en Développement)
REDIS_URL = os.environ.get('REDIS_URL', os.environ.get('REDIS_CACHE_URL'))
if REDIS_URL:
    CACHES = {
        'default': {
            'BACKEND': 'django.core.cache.backends.redis.RedisCache',
            'LOCATION': REDIS_URL,
            'KEY_PREFIX': 'shieldnet',
            'TIMEOUT': 300,
        }
    }
else:
    CACHES = {
        'default': {
            'BACKEND': 'django.core.cache.backends.locmem.LocMemCache',
            'LOCATION': 'shieldnet-local-cache',
            'TIMEOUT': 300,
        }
    }

# Durcissement TLS / HTTPS et En-têtes de Sécurité HTTP en Production
if not DEBUG:
    # Redirection HTTPS et support des reverse-proxies (Nginx / ALB / Traefik)
    SECURE_SSL_REDIRECT = os.environ.get('SECURE_SSL_REDIRECT', 'True').lower() in ('true', '1', 'yes')
    SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')

    # Exemptions de redirection HTTPS pour les sondes internes (Railway, Kubernetes, Docker Healthchecks)
    SECURE_REDIRECT_EXEMPT = [
        r'^health/',
        r'^health/live/',
        r'^health/ready/',
    ]

    # Protection contre le détournement de clic (Clickjacking) et reniflage MIME
    X_FRAME_OPTIONS = 'DENY'
    SECURE_CONTENT_TYPE_NOSNIFF = True
    SECURE_BROWSER_XSS_FILTER = True
    SECURE_REFERRER_POLICY = 'strict-origin-when-cross-origin'

    # HSTS (HTTP Strict Transport Security) - 1 an minimum + sous-domaines + préchargement
    SECURE_HSTS_SECONDS = int(os.environ.get('SECURE_HSTS_SECONDS', '31536000'))
    SECURE_HSTS_INCLUDE_SUBDOMAINS = True
    SECURE_HSTS_PRELOAD = True

    # Sécurisation des cookies de session et CSRF (CWE-614 & CWE-352)
    SESSION_COOKIE_SECURE = True
    SESSION_COOKIE_HTTPONLY = True
    SESSION_COOKIE_SAMESITE = 'Lax'
    CSRF_COOKIE_SECURE = True
    CSRF_COOKIE_HTTPONLY = False
    CSRF_COOKIE_SAMESITE = 'Lax'

# Durcissement de la politique de sessions web pour la console d'administration SOC (CWE-613 & OWASP ASVS)
SESSION_COOKIE_AGE = int(os.environ.get('SESSION_COOKIE_AGE', '7200'))  # 2 heures max d'inactivité
SESSION_EXPIRE_AT_BROWSER_CLOSE = True                                   # Expiration immédiate à la fermeture du navigateur
SESSION_SAVE_EVERY_REQUEST = True                                        # Fenêtre d'expiration glissante sur action active

# Durcissement avancé de la console d'administration (Zero-Trust Admin)
# - ADMIN_ENFORCE_2FA : impose la configuration 2FA TOTP en production (désactivé par défaut en dev/test)
ADMIN_ENFORCE_2FA = False if IS_TESTING else (
    os.environ.get(
        'ADMIN_ENFORCE_2FA',
        'True' if IS_PRODUCTION else 'False'
    ).strip().lower() in ('true', '1', 'yes')
)

# - ADMIN_ALLOWED_IPS : liste blanche optionnelle d'adresses IP ou plages CIDR autorisées (ex: "203.0.113.10,10.0.0.0/8")
_raw_admin_ips = os.environ.get('ADMIN_ALLOWED_IPS', '').strip()
ADMIN_ALLOWED_IPS = [ip.strip() for ip in _raw_admin_ips.split(',') if ip.strip()]

# - Liaison de session admin à l'IP (en plus de l'empreinte User-Agent toujours active)
ADMIN_SESSION_BIND_IP = False if IS_TESTING else (
    os.environ.get(
        'ADMIN_SESSION_BIND_IP',
        'True' if IS_PRODUCTION else 'False'
    ).strip().lower() in ('true', '1', 'yes')
)

# - Expiration dédiée aux sessions admin : inactivité (30 min) et durée absolue maximale (8 h)
ADMIN_SESSION_IDLE_TIMEOUT_SECONDS = int(os.environ.get('ADMIN_SESSION_IDLE_TIMEOUT_SECONDS', '1800'))
ADMIN_SESSION_MAX_AGE_SECONDS = int(os.environ.get('ADMIN_SESSION_MAX_AGE_SECONDS', '28800'))

# - Clé dédiée optionnelle pour le chiffrement au repos des secrets TOTP (dérivation HMAC-SHA256 de SECRET_KEY sinon)
TOTP_ENCRYPTION_KEY = os.environ.get('TOTP_ENCRYPTION_KEY', '').strip().strip('"\'')

# - Configuration de la section Soutien & Financement Communautaire (100% Gratuit, zéro secret en dur)
DONATION_MONTHLY_GOAL_CAD = int(os.environ.get('DONATION_MONTHLY_GOAL_CAD', '60'))
DONATION_MONTHLY_RAISED_CAD = int(os.environ.get('DONATION_MONTHLY_RAISED_CAD', '0'))
DONATION_STRIPE_URL = os.environ.get('DONATION_STRIPE_URL', '').strip().strip('"\'')
DONATION_STRIPE_TIER_SMALL_URL = os.environ.get('DONATION_STRIPE_TIER_SMALL_URL', '').strip().strip('"\'')
DONATION_STRIPE_TIER_MEDIUM_URL = os.environ.get('DONATION_STRIPE_TIER_MEDIUM_URL', '').strip().strip('"\'')
DONATION_STRIPE_TIER_LARGE_URL = os.environ.get('DONATION_STRIPE_TIER_LARGE_URL', '').strip().strip('"\'')
DONATION_KOFI_URL = os.environ.get('DONATION_KOFI_URL', '').strip().strip('"\'')
DONATION_GITHUB_SPONSORS_URL = os.environ.get('DONATION_GITHUB_SPONSORS_URL', '').strip().strip('"\'')
DONATION_SUPPORTERS_COUNT = int(os.environ.get('DONATION_SUPPORTERS_COUNT', '0'))

# - Stripe Checkout (Apple Pay, Google Pay & Carte) — zéro secret en dur (CWE-798)
STRIPE_SECRET_KEY = os.environ.get('STRIPE_SECRET_KEY', '').strip().strip('"\'')
STRIPE_WEBHOOK_SECRET = os.environ.get('STRIPE_WEBHOOK_SECRET', '').strip().strip('"\'')
APPLE_PAY_DOMAIN_ASSOCIATION = os.environ.get('APPLE_PAY_DOMAIN_ASSOCIATION', '').strip()

# - Alertes d'incidents de sécurité SOC (Webhook Slack / Discord / Teams HTTPS uniquement)
SECURITY_ALERT_WEBHOOK_URL = os.environ.get('SECURITY_ALERT_WEBHOOK_URL', '').strip().strip('"\'')

# - Configuration Supabase Auth Zero-Trust pour Admin & Manager (JWKS / AAL2 / Vérification de session)
SUPABASE_URL = os.environ.get('SUPABASE_URL', '').strip().strip('"\'').rstrip('/')
SUPABASE_PUBLISHABLE_KEY = os.environ.get('SUPABASE_PUBLISHABLE_KEY', '').strip().strip('"\'')
SUPABASE_ANON_KEY = os.environ.get('SUPABASE_ANON_KEY', '').strip().strip('"\'')
SUPABASE_JWT_SECRET = os.environ.get('SUPABASE_JWT_SECRET', '').strip().strip('"\'')
SUPABASE_ADMIN_REQUIRE_AAL2 = os.environ.get('SUPABASE_ADMIN_REQUIRE_AAL2', 'True').strip().lower() in ('true', '1', 'yes')
SUPABASE_VERIFY_ACTIVE_SESSION = False if IS_TESTING else (
    os.environ.get('SUPABASE_VERIFY_ACTIVE_SESSION', 'True').strip().lower() in ('true', '1', 'yes')
)



# Middleware d'en-tête de versioning et d'observabilité
class APIVersionHeaderMiddleware:
    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        response['X-API-Version'] = '1.0.0'
        # En-têtes de sécurité HTTP stricts (CWE-1021, CWE-693)
        if not response.has_header('Content-Security-Policy'):
            response['Content-Security-Policy'] = (
                "default-src 'self'; "
                "script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net https://unpkg.com; "
                "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; "
                "font-src 'self' https://fonts.gstatic.com data:; "
                "img-src 'self' data: https:; "
                "connect-src 'self'; "
                "object-src 'none'; "
                "base-uri 'self'; "
                "form-action 'self'; "
                "frame-ancestors 'none';"
            )
        if not response.has_header('Permissions-Policy'):
            response['Permissions-Policy'] = 'camera=(), microphone=(), geolocation=(), payment=()'
        if not response.has_header('X-Content-Type-Options'):
            response['X-Content-Type-Options'] = 'nosniff'
        if not response.has_header('Referrer-Policy'):
            response['Referrer-Policy'] = 'strict-origin-when-cross-origin'
        # Suppression des en-têtes de fingerprinting serveur (CWE-200)
        for fingerprint_header in ('Server', 'X-Powered-By'):
            if response.has_header(fingerprint_header):
                del response[fingerprint_header]
        return response


# Validation stricte des secrets cryptographiques en production
def _validate_secrets():
    if not DEBUG and not IS_TESTING:
        if len(SECRET_KEY) < 32:
            raise ImproperlyConfigured("SECRET_KEY trop courte en production (minimum 32 caractères).")
        if any(SECRET_KEY.startswith(p) or p in SECRET_KEY for p in ('dev-', 'change-me', 'django-insecure', 'test-')):
            raise ImproperlyConfigured("SECRET_KEY de développement ou insecure détectée en production. Générez une clé aléatoire forte.")
        if len(API_KEY) < 16:
            raise ImproperlyConfigured("API_KEY trop courte en production (minimum 16 caractères).")
        if API_KEY == 'dev-local-api-key-test-do-not-use-in-prod' or 'change-me' in API_KEY:
            raise ImproperlyConfigured("API_KEY de développement par défaut détectée en production.")
        if len(HASH_SALT) < 16:
            raise ImproperlyConfigured("HASH_SALT trop court en production (minimum 16 caractères).")
        if HASH_SALT == 'dev-local-hash-salt-test-do-not-use-in-prod' or 'change-me' in HASH_SALT:
            raise ImproperlyConfigured("HASH_SALT de développement par défaut détecté en production.")

_validate_secrets()

# Configuration de l'envoi de courriels (Courriels de bienvenue et sécurité)
EMAIL_HOST_USER = os.environ.get('EMAIL_HOST_USER', '')
EMAIL_HOST_PASSWORD = os.environ.get('EMAIL_HOST_PASSWORD', '')
if EMAIL_HOST_USER and EMAIL_HOST_PASSWORD:
    EMAIL_BACKEND = 'django.core.mail.backends.smtp.EmailBackend'
else:
    EMAIL_BACKEND = os.environ.get(
        'EMAIL_BACKEND',
        'django.core.mail.backends.console.EmailBackend' if DEBUG else 'django.core.mail.backends.smtp.EmailBackend'
    )
EMAIL_HOST = os.environ.get('EMAIL_HOST', 'smtp.gmail.com')
EMAIL_PORT = int(os.environ.get('EMAIL_PORT', 587))
EMAIL_USE_TLS = os.environ.get('EMAIL_USE_TLS', 'True').lower() in ('true', '1', 'yes')
EMAIL_USE_SSL = os.environ.get('EMAIL_USE_SSL', 'False').lower() in ('true', '1', 'yes')
EMAIL_TIMEOUT = int(os.environ.get('EMAIL_TIMEOUT', 10))
DEFAULT_FROM_EMAIL = os.environ.get('DEFAULT_FROM_EMAIL') or (f'ShieldNet <{EMAIL_HOST_USER}>' if EMAIL_HOST_USER else 'ShieldNet <no-reply@shieldnet.app>')
SERVER_EMAIL = os.environ.get('SERVER_EMAIL', DEFAULT_FROM_EMAIL)
SUPPORT_EMAIL = os.environ.get('SUPPORT_EMAIL', 'support@shieldnet.app')
CANONICAL_DOMAIN = os.environ.get('CANONICAL_DOMAIN', 'shieldnet.app')
RESEND_API_KEY = os.environ.get('RESEND_API_KEY', '')
RESEND_FROM_EMAIL = os.environ.get('RESEND_FROM_EMAIL', 'ShieldNet <onboarding@resend.dev>')

# Configuration de Journalisation Centralisée et Observabilité Sécurité (Pillar 8)
LOGGING = {
    'version': 1,
    'disable_existing_loggers': False,
    'formatters': {
        'verbose': {
            'format': '[{asctime}] [{levelname}] [{name}:{lineno}] {message}',
            'style': '{',
        },
        'simple': {
            'format': '[{levelname}] {message}',
            'style': '{',
        },
    },
    'handlers': {
        'console': {
            'class': 'logging.StreamHandler',
            'formatter': 'verbose',
        },
    },
    'loggers': {
        'django': {
            'handlers': ['console'],
            'level': 'INFO',
            'propagate': False,
        },
        'django.security': {
            'handlers': ['console'],
            'level': 'WARNING',
            'propagate': False,
        },
        'shieldnet.security': {
            'handlers': ['console'],
            'level': 'INFO',
            'propagate': False,
        },
        'shield_api': {
            'handlers': ['console'],
            'level': 'INFO',
            'propagate': False,
        },
    },
}

# 15. Observabilité & Monitoring des Erreurs Sentry (Zero-Crash & Loi 25 PII Scrubbing)
SENTRY_DSN = os.environ.get('SENTRY_DSN', '').strip()
try:
    from shield_api.sentry_config import init_sentry
    init_sentry(
        dsn=SENTRY_DSN,
        debug=DEBUG,
        is_production=IS_PRODUCTION,
        is_testing=IS_TESTING,
    )
except Exception as _sentry_err:
    import logging
    logging.getLogger('shieldnet.security').warning("Initialisation Sentry backend ignoree: %s", _sentry_err)

