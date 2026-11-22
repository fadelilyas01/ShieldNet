"""
Tests de validation du durcissement Web Admin et Ségrégation Gestionnaire / Admin (CWE-269, CWE-778, CWE-770).
Conforme au standard Zero-Vulnerability :
- Moindre privilège : le gestionnaire ne peut ni purger la base ni consulter la gestion des comptes utilisateurs
- Inaltérabilité WORM : le journal d'audit ne peut être ni altéré ni complété manuellement via l'admin
- Non-répudiation et traçabilité : attribution dynamique exacte (WEB_MANAGER vs WEB_ADMIN)
- Protection anti-déni de service : limitation de débit des actions opérateur
- Durcissement des sessions : expiration glissante et destruction à la fermeture du navigateur
"""
import json
from django.conf import settings
from django.contrib.admin.sites import site
from django.contrib.auth.models import User
from django.test import TestCase, RequestFactory
from django.urls import reverse

from shield_api.models import (
    BlacklistedNumber,
    SpamReport,
    SafeReport,
    AuditLog,
    AuditLogAction,
    AIDecisionProposal,
    AIProposalStatusChoices,
)
from shield_api.admin import CustomUserAdmin, AuditLogAdmin
from shield_api.admin_views import (
    trigger_purge_view,
    trigger_consensus_view,
    sandbox_action_view,
    triage_action_view,
    export_blacklist_csv_view,
)
from shield_api.admin_security import throttle_operator_action
from django.core.cache import cache


class WebManagerHardeningTestCase(TestCase):
    def setUp(self):
        cache.clear()
        self.factory = RequestFactory()

        # 1. Super-administrateur
        self.superuser = User.objects.create_superuser(
            username='admin_boss',
            email='admin@shieldnet.app',
            password='PasswordSuper123!',
        )

        # 2. Gestionnaire SOC (staff mais pas superuser)
        self.manager = User.objects.create_user(
            username='soc_operator',
            email='operator@shieldnet.app',
            password='PasswordManager123!',
            is_staff=True,
            is_superuser=False,
        )

        # 3. Citoyen standard (ni staff ni superuser)
        self.citizen = User.objects.create_user(
            username='citizen_user',
            email='citizen@shieldnet.app',
            password='PasswordCitizen123!',
            is_staff=False,
            is_superuser=False,
        )

    def test_custom_user_admin_rbac_least_privilege(self):
        """
        Vérifie que la gestion des comptes utilisateurs (CustomUserAdmin) est
        strictement réservée aux super-administrateurs (CWE-269).
        Un gestionnaire ne doit même pas voir le module d'utilisateurs.
        """
        user_admin = CustomUserAdmin(User, site)

        req_manager = self.factory.get('/admin/auth/user/')
        req_manager.user = self.manager

        req_superuser = self.factory.get('/admin/auth/user/')
        req_superuser.user = self.superuser

        # Le gestionnaire n'a aucun droit de module ou de visualisation des utilisateurs
        self.assertFalse(user_admin.has_module_permission(req_manager))
        self.assertFalse(user_admin.has_view_permission(req_manager))
        self.assertFalse(user_admin.has_change_permission(req_manager))
        self.assertFalse(user_admin.has_add_permission(req_manager))
        self.assertFalse(user_admin.has_delete_permission(req_manager))

        # Le superuser a tous les droits
        self.assertTrue(user_admin.has_module_permission(req_superuser))
        self.assertTrue(user_admin.has_view_permission(req_superuser))
        self.assertTrue(user_admin.has_change_permission(req_superuser))
        self.assertTrue(user_admin.has_add_permission(req_superuser))
        self.assertTrue(user_admin.has_delete_permission(req_superuser))

    def test_audit_log_admin_worm_immutability(self):
        """
        Vérifie que le journal d'audit AuditLog est strictement WORM (Write Once, Read Many).
        Aucun ajout, modification ou suppression ne doit être possible via l'interface d'administration.
        """
        audit_admin = AuditLogAdmin(AuditLog, site)

        req_manager = self.factory.get('/admin/shield_api/auditlog/')
        req_manager.user = self.manager

        req_superuser = self.factory.get('/admin/shield_api/auditlog/')
        req_superuser.user = self.superuser

        for req in (req_manager, req_superuser):
            self.assertTrue(audit_admin.has_module_permission(req))
            self.assertTrue(audit_admin.has_view_permission(req))
            # Propriété WORM inaltérable
            self.assertFalse(audit_admin.has_add_permission(req))
            self.assertFalse(audit_admin.has_change_permission(req))
            self.assertFalse(audit_admin.has_delete_permission(req))

    def test_trigger_purge_view_restricted_to_superuser(self):
        """
        Vérifie que la purge physique de la base de données est formellement interdite
        aux simples gestionnaires (HTTP 403 Forbidden).
        """
        # 1. Tentative par le gestionnaire
        request_manager = self.factory.post(
            '/operations/purge/',
            content_type='application/json',
        )
        request_manager.user = self.manager
        response_manager = trigger_purge_view(request_manager)
        self.assertEqual(response_manager.status_code, 403)
        res_data = json.loads(response_manager.content)
        self.assertEqual(res_data.get('code'), 'SUPERUSER_REQUIRED')

        # 2. Exécution légitime par le superuser
        request_admin = self.factory.post(
            '/operations/purge/',
            content_type='application/json',
        )
        request_admin.user = self.superuser
        response_admin = trigger_purge_view(request_admin)
        self.assertEqual(response_admin.status_code, 200)

        # Vérifier que l'audit a consigné WEB_ADMIN
        latest_audit = AuditLog.objects.filter(action=AuditLogAction.PURGE_DATABASE).latest('created_at')
        self.assertEqual(latest_audit.source, 'WEB_ADMIN')
        self.assertEqual(latest_audit.user, self.superuser)

    def test_sandbox_action_view_dynamic_attribution(self):
        """
        Vérifie que les actions de modération sandbox attribuent dynamiquement
        WEB_MANAGER pour un gestionnaire et WEB_ADMIN pour un superuser.
        """
        # Action du gestionnaire
        req_mgr = self.factory.post(
            '/operations/sandbox/action/',
            data=json.dumps({'phone_number': '+15145550011', 'action': 'block'}),
            content_type='application/json',
        )
        req_mgr.user = self.manager
        res_mgr = sandbox_action_view(req_mgr)
        self.assertEqual(res_mgr.status_code, 200)

        audit_mgr = AuditLog.objects.filter(user=self.manager).latest('created_at')
        self.assertEqual(audit_mgr.source, 'WEB_MANAGER')
        self.assertIn('gestionnaire', audit_mgr.details)

        # Action de l'administrateur
        req_admin = self.factory.post(
            '/operations/sandbox/action/',
            data=json.dumps({'phone_number': '+15145550022', 'action': 'whitelist'}),
            content_type='application/json',
        )
        req_admin.user = self.superuser
        res_admin = sandbox_action_view(req_admin)
        self.assertEqual(res_admin.status_code, 200)

        audit_admin = AuditLog.objects.filter(user=self.superuser).latest('created_at')
        self.assertEqual(audit_admin.source, 'WEB_ADMIN')
        self.assertIn('admin', audit_admin.details)

    def test_triage_action_view_dynamic_attribution(self):
        """
        Vérifie que les actions de triage SOC AJAX attribuent exactement
        la source de l'opérateur (WEB_MANAGER vs WEB_ADMIN) et mettent à jour la raison.
        """
        report = SpamReport.objects.create(
            phone_hash='a' * 64,
            category='phishing',
            reporter=self.citizen,
        )

        # 1. Triage par le gestionnaire (blanchiment)
        req_mgr = self.factory.post(
            '/operations/triage/action/',
            data=json.dumps({'report_id': str(report.id), 'action': 'dismiss_safe'}),
            content_type='application/json',
        )
        req_mgr.user = self.manager
        res_mgr = triage_action_view(req_mgr)
        self.assertEqual(res_mgr.status_code, 200)

        num = BlacklistedNumber.objects.get(phone_hash=report.phone_hash)
        self.assertTrue(num.is_whitelisted)
        self.assertEqual(num.whitelist_reason, 'manual_manager')

        audit_mgr = AuditLog.objects.filter(user=self.manager).latest('created_at')
        self.assertEqual(audit_mgr.source, 'WEB_MANAGER')
        self.assertIn('gestionnaire', audit_mgr.details)

        # 2. Triage par l'admin (escalade en blocage d'urgence)
        req_admin = self.factory.post(
            '/operations/triage/action/',
            data=json.dumps({'report_id': str(report.id), 'action': 'escalate_block'}),
            content_type='application/json',
        )
        req_admin.user = self.superuser
        res_admin = triage_action_view(req_admin)
        self.assertEqual(res_admin.status_code, 200)

        num.refresh_from_db()
        self.assertTrue(num.is_blocked)
        audit_admin = AuditLog.objects.filter(user=self.superuser).latest('created_at')
        self.assertEqual(audit_admin.source, 'WEB_ADMIN')
        self.assertIn('admin', audit_admin.details)

    def test_trigger_consensus_view_dynamic_attribution(self):
        """
        Vérifie que le déclenchement du consensus attribue WEB_MANAGER ou WEB_ADMIN selon l'opérateur.
        """
        req_mgr = self.factory.post('/operations/consensus/')
        req_mgr.user = self.manager
        res_mgr = trigger_consensus_view(req_mgr)
        self.assertEqual(res_mgr.status_code, 200)

        audit_mgr = AuditLog.objects.filter(user=self.manager, action=AuditLogAction.WHITELIST_UNBLOCK).latest('created_at')
        self.assertEqual(audit_mgr.source, 'WEB_MANAGER')
        self.assertIn('gestionnaire', audit_mgr.details)

    def test_operator_throttling_anti_flooding(self):
        """
        Vérifie que le décorateur throttle_operator_action bloque les rafales d'actions abusives (CWE-770).
        """
        @throttle_operator_action(max_requests=3, window_seconds=60, prefix='test_op')
        def dummy_view(request):
            from django.http import JsonResponse
            return JsonResponse({'status': 'ok'})

        req = self.factory.post('/dummy/', HTTP_ACCEPT='application/json')
        req.user = self.manager
        req._test_throttle = True

        # 3 premières requêtes passent
        for _ in range(3):
            res = dummy_view(req)
            self.assertEqual(res.status_code, 200)

        # 4ème requête est bloquée avec HTTP 429 Too Many Requests
        res_blocked = dummy_view(req)
        self.assertEqual(res_blocked.status_code, 429)
        data = json.loads(res_blocked.content)
        self.assertEqual(data.get('code'), 'THROTTLED')

    def test_session_settings_hardened(self):
        """
        Vérifie la conformité des paramètres de sessions web (CWE-613).
        """
        self.assertEqual(settings.SESSION_COOKIE_AGE, 7200)
        self.assertTrue(settings.SESSION_EXPIRE_AT_BROWSER_CLOSE)
        self.assertTrue(settings.SESSION_SAVE_EVERY_REQUEST)

    def test_audit_log_model_level_worm_immutability(self):
        """
        Garantit que le modèle AuditLog applique l'immuabilité WORM au niveau de l'ORM :
        toute tentative d'update ou de delete sur une instance lève un PermissionError.
        """
        audit = AuditLog.objects.create(
            user=self.superuser,
            action=AuditLogAction.MANUAL_ADD,
            details="Ajout initial test",
            target_hash="f" * 64,
            source="WEB_ADMIN",
        )
        self.assertIsNotNone(audit.pk)

        # Tentative d'altération
        audit.details = "Tentative de falsification"
        with self.assertRaises(PermissionError) as ctx_save:
            audit.save()
        self.assertIn("WORM Violation", str(ctx_save.exception))

        # Tentative de suppression d'instance
        with self.assertRaises(PermissionError) as ctx_del:
            audit.delete()
        self.assertIn("WORM Violation", str(ctx_del.exception))

    def test_exception_handler_cwe209_sanitization(self):
        """
        Garantit l'absence de divulgation d'informations sensibles (CWE-209) :
        les chemins disque et fragments de base de données sont masqués.
        """
        from shield_api.exceptions import _sanitize_error_detail, shieldnet_exception_handler
        from rest_framework.exceptions import APIException
        from unittest.mock import MagicMock

        # 1. Chemin système local
        raw_msg = "Erreur fichier dans C:\\Projet\\ShieldNet\\settings.py introuvable"
        sanitized = _sanitize_error_detail(raw_msg)
        self.assertNotIn("C:\\Projet\\ShieldNet", sanitized)
        self.assertIn("[CHEMIN_INTERNE_MASQUE]", sanitized)

        # 2. Fragment SQL / Database error
        sql_msg = "OperationalError: syntax error at or near 'SELECT * FROM users'"
        sanitized_sql = _sanitize_error_detail(sql_msg)
        self.assertNotIn("SELECT * FROM users", sanitized_sql)
        self.assertEqual(sanitized_sql, "Une erreur de validation ou de traitement des données est survenue.")

        # 3. Via le handler de requêtes DRF
        exc = APIException(detail="Échec au chargement de /home/ubuntu/shieldnet/secret.key")
        mock_req = MagicMock()
        mock_req.path = "/api/v1/test/"
        res = shieldnet_exception_handler(exc, {'request': mock_req})
        self.assertEqual(res.status_code, 500)
        self.assertNotIn("/home/ubuntu", res.data['detail'])
        self.assertIn("[CHEMIN_INTERNE_MASQUE]", res.data['detail'])

    def test_admin_report_detail_delete_generates_audit_trail(self):
        """
        Garantit que la suppression d'un signalement via AdminReportDetailView
        génère un AuditLog officiel et non répudiable (CWE-778).
        """
        from shield_api.views import AdminReportDetailView
        from rest_framework.test import force_authenticate
        report = SpamReport.objects.create(
            phone_hash="9" * 64,
            category="robocall",
            comment="Numéro test harcèlement",
        )
        view = AdminReportDetailView.as_view()

        # Suppression par le gestionnaire mobile
        req = self.factory.delete(f'/api/v1/admin/reports/{report.id}/')
        force_authenticate(req, user=self.manager)
        res = view(req, report_id=str(report.id))
        self.assertEqual(res.status_code, 200)

        # Vérifier la présence du journal d'audit avec source MOBILE_MANAGER
        audit = AuditLog.objects.filter(
            target_hash="9" * 64,
            action=AuditLogAction.DELETE_REPORT,
        ).latest('created_at')
        self.assertEqual(audit.source, 'MOBILE_MANAGER')
        self.assertEqual(audit.user, self.manager)
        self.assertIn(str(report.id), audit.details)
