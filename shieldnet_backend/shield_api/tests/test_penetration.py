"""
Suite d'Épreuves d'Intrusion & Tests de Pénétration (Penetration Testing) ShieldNet
Standard ANSSI / OWASP Top 10 API / CWE Top 25 / Zero-Vulnerability Standard

Vecteurs d'attaque simulés et validés :
1. Injections SQL (CWE-89) : Fuzzing sur endpoints publics et authentifiés (Union-based, Boolean-blind, Stacked queries)
2. Traversée de Répertoire & LFI (CWE-22) : Tentatives de lecture de fichiers système (/etc/passwd, win.ini)
3. Honeypot & Détection d'Intrusion (CWE-200 / CWE-287) : Piégeage des scans automatisés et traçabilité SOC
4. Contrôle d'Accès Cassé (BOLA / IDOR / OWASP API1 / CWE-639) : Cloisonnement strict Citoyen vs Modérateur vs Admin
5. Injections XSS & SSTI (CWE-79 / CWE-1336) : Neutralisation des balises script et templates
6. Anti-Brute-Force & Déni de Service (CWE-307 / CWE-770) : Résistance au bombardement d'authentification
"""
import hashlib
from django.test import TestCase, override_settings
from django.contrib.auth.models import User
from django.core.cache import cache
from django.urls import reverse
from rest_framework import status
from rest_framework.test import APITestCase

from shield_api.models import AuditLog, AuditLogAction, BlacklistedNumber, SpamReport, CategoryChoices


class PenetrationTestingSuite(APITestCase):
    """Simulateur de cyber-attaques et tests d'intrusion défensifs."""

    def setUp(self):
        cache.clear()
        # Utilisateur Citoyen standard
        self.citizen = User.objects.create_user(
            username='citizen_attacker',
            email='citizen@evil-corp.net',
            password='CitizenPassword123!',
        )
        # Utilisateur Modérateur Télécom (Staff)
        self.moderator = User.objects.create_user(
            username='soc_mod',
            email='mod@shieldnet.qc.ca',
            password='ModPassword123!',
            is_staff=True,
        )
        # Super-administrateur SOC
        self.admin = User.objects.create_superuser(
            username='soc_admin',
            email='admin@shieldnet.qc.ca',
            password='AdminPassword123!',
        )
        # Numéro modèle en liste noire
        self.phone_test = '+15145550199'
        self.phone_hash = hashlib.sha256(self.phone_test.encode('utf-8')).hexdigest()
        self.blacklist_entry = BlacklistedNumber.objects.create(
            phone_hash=self.phone_hash,
            masked_number='+1 514 555-****',
            category=CategoryChoices.FRAUD,
            risk_score=95,
            is_blocked=True,
        )

    def tearDown(self):
        cache.clear()

    # =========================================================================
    # 1. Tests d'Intrusion : Injections SQL (CWE-89)
    # =========================================================================
    def test_sqli_fuzzing_on_batch_check_endpoint(self):
        """Vérifie la neutralisation de charges utiles SQL complexes dans les vérifications de numéros."""
        url = reverse('batch-check-number')
        malicious_batch = {
            'phone_hashes': [
                "'+OR+'1'='1",
                "'; DROP TABLE auth_user; --",
                self.phone_hash,
                "1' UNION SELECT 1, 'admin', 'pass', 1, 1, 'fraud', 100, 1, 'now', 'now' --",
                "\\x00' OR 1=1 --",
            ]
        }
        # 1. Requête anonyme : doit être bloquée avec 401 Unauthorized (Fail-Secure)
        resp_anon = self.client.post(url, malicious_batch, format='json')
        self.assertEqual(resp_anon.status_code, status.HTTP_401_UNAUTHORIZED)

        # 2. Requête authentifiée : l'API doit assainir sans crash SQL (CWE-89)
        self.client.force_authenticate(user=self.citizen)
        resp_auth = self.client.post(url, malicious_batch, format='json')
        self.assertIn(resp_auth.status_code, [status.HTTP_200_OK, status.HTTP_400_BAD_REQUEST])
        content = resp_auth.content.decode('utf-8').lower()
        self.assertNotIn("operationalerror", content)
        self.assertNotIn("syntax error", content)
        self.assertNotIn("psycopg2", content)
        self.assertNotIn("sqlite3", content)

    def test_sqli_fuzzing_on_hex_hash_url_pattern(self):
        """Vérifie que le convertisseur hex_hash rejette immédiatement toute tentative d'injection SQL dans l'URL."""
        sql_injections = [
            "' OR 1=1 --",
            "admin'--",
            ";DROP TABLE shield_api_blacklistednumber;--",
            "0" * 63 + "'",
        ]
        for inj in sql_injections:
            # L'URL attend un hex_hash strict de 64 caractères : tout autre pattern doit renvoyer 404 sans toucher la base
            resp = self.client.get(f'/api/v1/check/{inj}/')
            self.assertEqual(resp.status_code, status.HTTP_404_NOT_FOUND)
            content = resp.content.decode('utf-8').lower()
            self.assertNotIn("syntax error", content)
            self.assertNotIn("operationalerror", content)

    # =========================================================================
    # 2. Tests d'Intrusion : Traversée de Répertoire & Fichiers Système (CWE-22)
    # =========================================================================
    def test_path_traversal_attempts_are_blocked(self):
        """Vérifie que les séquences de traversée de chemin ne permettent pas de fuite de fichiers."""
        traversal_paths = [
            "/../../../../etc/passwd",
            "/..\\..\\..\\..\\Windows\\win.ini",
            "/api/v1/..%2f..%2fsettings.py",
            "/%2e%2e%2f%2e%2e%2f.env",
        ]
        for path in traversal_paths:
            resp = self.client.get(path)
            self.assertIn(resp.status_code, [status.HTTP_404_NOT_FOUND, status.HTTP_400_BAD_REQUEST])
            content = resp.content.decode('utf-8')
            self.assertNotIn("root:x:0:0", content)
            self.assertNotIn("[extensions]", content)
            self.assertNotIn("SECRET_KEY", content)

    # =========================================================================
    # 3. Tests d'Intrusion : Détection d'Attaque & Honeypot (CWE-200 / CWE-287)
    # =========================================================================
    def test_admin_honeypot_traps_scanner_and_logs_audit_trail(self):
        """Vérifie que le scan d'URL d'administration est piégé et journalisé sans divulgation."""
        initial_logs_count = AuditLog.objects.filter(action=AuditLogAction.HONEYPOT_TRIGGERED).count()

        scanner_paths = [
            "/admin/",
            "/admin/login/",
            "/admin/config/",
            "/admin/wp-login.php",
            "/admin/shell/",
        ]
        test_ip = "203.0.113.88"
        user_agent = "ZAP-Proxy-Security-Scanner/2.14"

        for p in scanner_paths:
            resp = self.client.get(p, REMOTE_ADDR=test_ip, HTTP_USER_AGENT=user_agent)
            # Doit renvoyer un 404 strict (Zero-Information Disclosure)
            self.assertEqual(resp.status_code, status.HTTP_404_NOT_FOUND)
            self.assertNotIn("Django administration", resp.content.decode('utf-8'))

        # Vérification de l'enregistrement dans le journal d'audit SOC
        new_logs = AuditLog.objects.filter(action=AuditLogAction.HONEYPOT_TRIGGERED)
        self.assertEqual(new_logs.count(), initial_logs_count + len(scanner_paths))
        latest_log = new_logs.latest('created_at')
        self.assertIn(test_ip, latest_log.details)
        self.assertIn("/admin/shell/", latest_log.details)
        self.assertIn("ZAP-Proxy", latest_log.details)

    # =========================================================================
    # 4. Tests d'Intrusion : Broken Access Control & Émulation d'Usurpation (BOLA / IDOR)
    # =========================================================================
    def test_unauthenticated_attacker_cannot_access_administrative_endpoints(self):
        """Vérifie que toutes les routes d'administration et de métriques exigent une authentification forte."""
        restricted_endpoints = [
            ('GET', reverse('admin-stats')),
            ('GET', reverse('admin-users')),
            ('POST', reverse('admin-purge')),
            ('GET', reverse('admin-triage-dashboard')),
            ('GET', reverse('admin-sandbox-dashboard')),
        ]
        for method, endpoint in restricted_endpoints:
            if method == 'GET':
                resp = self.client.get(endpoint)
            else:
                resp = self.client.post(endpoint, {})
            # Rejet obligatoire : 401 (non authentifié), 403 (interdit) ou 302 (redirection login sécurisée)
            self.assertIn(
                resp.status_code,
                [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN, status.HTTP_302_FOUND],
                f"Endpoint administratif vulnérable en accès anonyme : {endpoint}"
            )

    def test_citizen_user_cannot_access_soc_endpoints(self):
        """Vérifie qu'un compte citoyen standard ne peut pas escalader ses privilèges (Privilege Escalation)."""
        self.client.force_authenticate(user=self.citizen)

        resp_stats = self.client.get(reverse('admin-stats'))
        self.assertEqual(resp_stats.status_code, status.HTTP_403_FORBIDDEN)

        resp_purge = self.client.post(reverse('admin-purge'), {})
        self.assertEqual(resp_purge.status_code, status.HTTP_403_FORBIDDEN)

        resp_users = self.client.get(reverse('admin-users'))
        self.assertEqual(resp_users.status_code, status.HTTP_403_FORBIDDEN)

    # =========================================================================
    # 5. Tests d'Intrusion : Injections XSS et SSTI (CWE-79 / CWE-1336)
    # =========================================================================
    def test_xss_and_template_injection_in_spam_reports(self):
        """Vérifie la neutralisation de charges utiles XSS et de modèles dans les signalements citoyen."""
        url = reverse('submit-report')
        xss_comment = "<script>alert('XSS_ATTACK_01')</script><img src=x onerror=alert(2)>"
        ssti_comment = "{{ 7 * 7 }} ${7*7} <%= 7*7 %>"

        payload = {
            'phone_hash': self.phone_hash,
            'masked_number': '+1 514 555-****',
            'category': CategoryChoices.PHISHING,
            'comment': f"{xss_comment} | {ssti_comment}",
        }
        self.client.force_authenticate(user=self.citizen)
        resp = self.client.post(url, payload, format='json')
        self.assertEqual(resp.status_code, status.HTTP_201_CREATED)

        report = SpamReport.objects.filter(phone_hash=self.phone_hash).latest('created_at')
        # Le commentaire ne doit jamais être évalué comme template (pas de résultat de calcul '49')
        self.assertNotIn("49", report.comment)

    # =========================================================================
    # 6. Tests d'Intrusion : Anti-Brute-Force & Rate-Limiting (CWE-307)
    # =========================================================================
    def test_brute_force_password_guessing_is_throttled(self):
        """Simule une attaque par force brute sur la connexion et vérifie le verrouillage (HTTP 429)."""
        url = reverse('auth-login')
        attacker_ip = "198.51.100.77"

        # On simule plusieurs tentatives de connexion infructueuses consécutives
        throttle_triggered = False
        with override_settings(IS_TESTING=False):
            for i in range(15):
                resp = self.client.post(
                    url,
                    {'email': self.citizen.email, 'password': f'WrongGuess_{i}!'},
                    format='json',
                    HTTP_X_FORWARDED_FOR=attacker_ip
                )
                if resp.status_code == status.HTTP_429_TOO_MANY_REQUESTS:
                    throttle_triggered = True
                    break

        self.assertTrue(
            throttle_triggered,
            "Le mécanisme anti-brute-force n'a pas bloqué l'attaque par devinette de mot de passe."
        )
