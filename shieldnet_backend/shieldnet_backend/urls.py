from django.conf import settings
from django.contrib import admin
from django.urls import path, include
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView
from shield_api.public_views import help_center_view, app_launch_view, support_mission_view
from shield_api.support_payments import apple_pay_domain_association_view
from shield_api.views import HealthCheckView, HealthLiveView, HealthReadyView

from shield_api.admin_2fa_views import (
    admin_2fa_verify_view,
    admin_2fa_setup_view,
    admin_2fa_disable_view,
)
from shield_api.admin_supabase_views import admin_supabase_exchange_view
from shield_api.admin_views import (
    sandbox_check_view,
    sandbox_action_view,
    export_blacklist_csv_view,
    trigger_consensus_view,
    trigger_purge_view,
    triage_action_view,
    telemetry_live_view,
    executive_report_view,
    admin_triage_dashboard_view,
    admin_sandbox_dashboard_view,
    admin_honeypot_view,
    admin_ai_proposal_action_view,
    revoke_all_admin_sessions_view,
    admin_waf_unjail_view,
    admin_triage_bulk_action_view,
)

ADMIN_SLUG = getattr(settings, 'DJANGO_ADMIN_URL', 'shield-ops-gateway').strip('/')
if not ADMIN_SLUG:
    ADMIN_SLUG = 'shield-ops-gateway'

# Limitation anti-force brute du formulaire de connexion de l'administration (CWE-307)
from shield_api.admin_security import throttle_admin_login  # noqa: E402

if not getattr(admin.site.login, '_shieldnet_throttled', False):
    admin.site.login = throttle_admin_login(admin.site.login)
    admin.site.login._shieldnet_throttled = True

urlpatterns = [
    # Authentification Forte à Deux Facteurs (2FA TOTP RFC 6238 / NIST SP 800-63B)
    path(f'{ADMIN_SLUG}/2fa/verify/', admin_2fa_verify_view, name='admin-2fa-verify'),
    path(f'{ADMIN_SLUG}/2fa/setup/', admin_2fa_setup_view, name='admin-2fa-setup'),
    path(f'{ADMIN_SLUG}/2fa/disable/', admin_2fa_disable_view, name='admin-2fa-disable'),
    # Passerelle SSO Zero-Trust Supabase Auth (JWKS + app_metadata + MFA AAL2)
    path(f'{ADMIN_SLUG}/auth/supabase/exchange/', admin_supabase_exchange_view, name='admin-supabase-exchange'),

    # Opérations & Outils Avancés de la Console Web SOC
    path(f'{ADMIN_SLUG}/operations/triage/', admin_triage_dashboard_view, name='admin-triage-dashboard'),
    path(f'{ADMIN_SLUG}/operations/sandbox/', admin_sandbox_dashboard_view, name='admin-sandbox-dashboard'),
    path(f'{ADMIN_SLUG}/operations/sandbox/check/', sandbox_check_view, name='admin-sandbox-check'),
    path(f'{ADMIN_SLUG}/operations/sandbox/action/', sandbox_action_view, name='admin-sandbox-action'),
    path(f'{ADMIN_SLUG}/operations/export/csv/', export_blacklist_csv_view, name='admin-export-csv'),
    path(f'{ADMIN_SLUG}/operations/consensus/', trigger_consensus_view, name='admin-trigger-consensus'),
    path(f'{ADMIN_SLUG}/operations/purge/', trigger_purge_view, name='admin-trigger-purge'),
    path(f'{ADMIN_SLUG}/operations/triage/action/', triage_action_view, name='admin-triage-action'),
    path(f'{ADMIN_SLUG}/operations/triage/bulk/', admin_triage_bulk_action_view, name='admin-triage-bulk'),
    path(f'{ADMIN_SLUG}/operations/sessions/revoke-all/', revoke_all_admin_sessions_view, name='admin-revoke-sessions'),
    path(f'{ADMIN_SLUG}/operations/waf/unjail/', admin_waf_unjail_view, name='admin-waf-unjail'),
    path(f'{ADMIN_SLUG}/operations/ai-proposals/<uuid:proposal_id>/action/', admin_ai_proposal_action_view, name='admin-ai-proposal-action'),
    path(f'{ADMIN_SLUG}/operations/telemetry/live/', telemetry_live_view, name='admin-telemetry-live'),
    path(f'{ADMIN_SLUG}/operations/report/executive/', executive_report_view, name='admin-report-executive'),

    # Sondes de Santé Système (Root Liveness & Readiness Probes pour Kubernetes & Load Balancers)
    path('health/', HealthCheckView.as_view(), name='root-health-check'),
    path('health/live/', HealthLiveView.as_view(), name='root-health-live'),
    path('health/ready/', HealthReadyView.as_view(), name='root-health-ready'),

    # Centre d'Aide, FAQ & Soutien Communautaire Public (Web & Mobile)
    path('', help_center_view, name='home'),
    path('help/', help_center_view, name='help-center'),
    path('faq/', help_center_view, name='faq-center'),
    path('soutenir/', support_mission_view, name='support-mission'),
    path('support/', support_mission_view, name='support-mission-en'),
    path('donate/', support_mission_view, name='support-donate'),
    path('.well-known/apple-developer-merchantid-domain-association', apple_pay_domain_association_view, name='apple-pay-domain-association'),
    path('open/', app_launch_view, name='app-open'),
    path('app/', app_launch_view, name='app-launch'),

    # Administration Django Admin Sécurisée (URL Dynamique)
    path(f'{ADMIN_SLUG}/', admin.site.urls),

    # Endpoints REST API v1
    path('api/v1/', include('shield_api.urls')),

    # Authentification JWT
    path('api/v1/auth/token/', TokenObtainPairView.as_view(), name='token_obtain_pair'),
    path('api/v1/auth/token/refresh/', TokenRefreshView.as_view(), name='token_refresh'),

    # Documentation Swagger OpenAPI 3.0
    path('api/v1/schema/', SpectacularAPIView.as_view(), name='schema'),
    path('api/v1/docs/', SpectacularSwaggerView.as_view(url_name='schema'), name='swagger-ui'),
]

# Honeypot de sécurité actif : capture toute tentative de scan sur le chemin d'administration par défaut /admin/
if ADMIN_SLUG != 'admin':
    urlpatterns += [
        path('admin/', admin_honeypot_view, name='admin-honeypot'),
        path('admin/<path:subpath>', admin_honeypot_view, name='admin-honeypot-subpath'),
    ]

from django.conf import settings
from django.contrib.staticfiles.urls import staticfiles_urlpatterns

# Gestionnaire unifié 404 (Page Web ergonomique + Réponse API JSON)
handler404 = 'shield_api.public_views.custom_404_view'

if settings.DEBUG:
    urlpatterns += staticfiles_urlpatterns()

