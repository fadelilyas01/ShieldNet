from django.test import TestCase
from shield_api.sentry_config import (
    mask_sensitive_string,
    scrub_sentry_event,
    scrub_sentry_breadcrumb,
    get_sentry_status,
    init_sentry,
)


class SentryIntegrationTestCase(TestCase):
    """
    Suite de tests de validation de l'intégration Sentry pour ShieldNet.
    Vérifie la conformité Loi 25 (Québec), la protection contre les fuites de secrets (CWE-312 / CWE-798),
    le masquage des numéros de téléphone et le comportement Fail-Secure.
    """

    def test_phone_number_masking(self):
        """Les numéros de téléphone NANP et internationaux doivent être masqués."""
        self.assertEqual(mask_sensitive_string("+1 514 888 1234"), "+1 ***34")
        self.assertEqual(mask_sensitive_string("514-888-1234"), "514***34")
        self.assertEqual(mask_sensitive_string("Appel suspect depuis 438 999 0011"), "Appel suspect depuis 438***11")

    def test_token_masking(self):
        """Les tokens Bearer et JWT doivent être masqués."""
        import base64
        raw_bearer = "Bearer mySecretApiToken12345"
        self.assertEqual(mask_sensitive_string(raw_bearer), "Bearer [TOKEN_MASQUE]")

        mock_header = base64.urlsafe_b64encode(b'{"alg":"HS256","typ":"JWT"}').decode('ascii').rstrip('=')
        mock_payload = base64.urlsafe_b64encode(b'{"sub":"synthetic_subject"}').decode('ascii').rstrip('=')
        raw_jwt = f"{mock_header}.{mock_payload}.synthetic_signature"
        self.assertEqual(mask_sensitive_string(raw_jwt), "[JWT_MASQUE]")

    def test_scrub_sentry_event_strips_sensitive_headers(self):
        """Les en-têtes confidentiels (Authorization, Cookie, X-API-KEY) doivent être expurgés."""
        event = {
            'request': {
                'headers': {
                    'Authorization': 'Bearer confidential_user_jwt',
                    'Cookie': 'sessionid=abcde12345',
                    'X-API-KEY': 'internal_server_key',
                    'User-Agent': 'ShieldNet-Mobile/1.0.0',
                },
                'query_string': 'raw_number=%2B15148001234&key=secret123',
                'data': {
                    'password': 'PlaintextPassword123!',
                    'category': 'fraud',
                }
            },
            'user': {
                'id': '42',
                'ip_address': '198.51.100.24',
            },
            'exception': {
                'values': [
                    {'value': 'ConnectionError connecting with token eyJhbGciOi...'}
                ]
            }
        }

        cleaned = scrub_sentry_event(event, {})
        headers = cleaned['request']['headers']
        self.assertEqual(headers['Authorization'], '[EN-TETE_CONFIDENTIEL]')
        self.assertEqual(headers['Cookie'], '[EN-TETE_CONFIDENTIEL]')
        self.assertEqual(headers['X-API-KEY'], '[EN-TETE_CONFIDENTIEL]')
        self.assertEqual(headers['User-Agent'], 'ShieldNet-Mobile/1.0.0')

        # Requête data
        self.assertEqual(cleaned['request']['data']['password'], '[DONNEE_MASQUEE]')
        self.assertEqual(cleaned['request']['data']['category'], 'fraud')

        # IP utilisateur retirée
        self.assertNotIn('ip_address', cleaned['user'])

    def test_scrub_sentry_breadcrumb(self):
        """Les miettes de navigation doivent masquer les tokens et numéros."""
        breadcrumb = {
            'category': 'http',
            'message': 'GET /api/v1/check/+15148889900/ avec Bearer secret_token',
            'data': {'url': 'https://api.shieldnet.com/api/v1/check/+15148889900/'}
        }
        cleaned = scrub_sentry_breadcrumb(breadcrumb, {})
        self.assertNotIn('secret_token', cleaned['message'])
        self.assertIn('[TOKEN_MASQUE]', cleaned['message'])

    def test_fail_secure_init_when_dsn_empty(self):
        """Si aucun DSN n'est configuré, Sentry ne doit pas lever d'exception (Fail-Secure)."""
        result = init_sentry(dsn='', is_testing=True)
        self.assertFalse(result)

    def test_get_sentry_status_reporting(self):
        """Le rapport de statut Sentry pour le SOC doit renvoyer une structure valide."""
        status = get_sentry_status()
        self.assertIn('is_configured', status)
        self.assertIn('is_active', status)
        self.assertIn('dsn_masked', status)
        self.assertIn('environment', status)
        self.assertIn('sdk_version', status)

