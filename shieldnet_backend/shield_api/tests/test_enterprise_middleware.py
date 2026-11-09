import json
from django.test import TestCase, RequestFactory
from django.http import HttpResponse, JsonResponse
from django.core.cache import cache
from shield_api.middleware import (
    CorrelationIdMiddleware,
    IdempotencyMiddleware,
    EmbeddedWAFMiddleware,
    get_current_correlation_id
)


class EnterpriseMiddlewareTests(TestCase):
    def setUp(self):
        self.factory = RequestFactory()
        cache.clear()

    def test_correlation_id_generated_when_absent(self):
        middleware = CorrelationIdMiddleware(lambda req: HttpResponse(b"OK"))
        request = self.factory.get('/api/v1/health/')
        
        response = middleware(request)
        
        self.assertIn('X-Request-ID', response)
        self.assertTrue(len(response['X-Request-ID']) > 10)
        self.assertEqual(response['X-Request-ID'], response['X-Correlation-ID'])

    def test_correlation_id_propagated_when_present(self):
        custom_id = "req-custom-trace-uuid-1234"
        middleware = CorrelationIdMiddleware(lambda req: HttpResponse(b"OK"))
        request = self.factory.get('/api/v1/health/', HTTP_X_REQUEST_ID=custom_id)
        
        response = middleware(request)
        
        self.assertEqual(response['X-Request-ID'], custom_id)
        self.assertEqual(request.correlation_id, custom_id)

    def test_idempotency_middleware_caches_and_replays_post(self):
        call_count = {'count': 0}
        
        def fake_view(req):
            call_count['count'] += 1
            return JsonResponse({'message': 'Created', 'iteration': call_count['count']}, status=201)

        middleware = IdempotencyMiddleware(fake_view)
        key = "idemp-key-unique-98765"

        # Première requête : calcul effectif
        request1 = self.factory.post(
            '/api/v1/reports/',
            data=json.dumps({'phone_number': '+15145550199'}),
            content_type='application/json',
            HTTP_IDEMPOTENCY_KEY=key
        )
        response1 = middleware(request1)
        self.assertEqual(response1.status_code, 201)
        self.assertEqual(call_count['count'], 1)
        self.assertEqual(response1.get('X-Cache-Lookup'), 'MISS')

        # Deuxième requête : rejeu idempotent sans réexécuter la vue
        request2 = self.factory.post(
            '/api/v1/reports/',
            data=json.dumps({'phone_number': '+15145550199'}),
            content_type='application/json',
            HTTP_IDEMPOTENCY_KEY=key
        )
        response2 = middleware(request2)
        self.assertEqual(response2.status_code, 201)
        self.assertEqual(call_count['count'], 1)  # La vue n'a PAS été réexécutée
        self.assertEqual(response2.get('X-Cache-Lookup'), 'HIT')
        self.assertEqual(response2.get('Idempotent-Replay'), 'true')

    def test_idempotency_ignored_on_get(self):
        middleware = IdempotencyMiddleware(lambda req: HttpResponse(b"GET result"))
        request = self.factory.get('/api/v1/threats/regional/', HTTP_IDEMPOTENCY_KEY="key-get")
        
        response = middleware(request)
        self.assertEqual(response.status_code, 200)
        self.assertIsNone(response.get('Idempotent-Replay'))

    def test_waf_blocks_malicious_user_agent(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        request = self.factory.get('/api/v1/health/', HTTP_USER_AGENT='sqlmap/1.5.2#stable (http://sqlmap.org)')
        request._test_waf = True
        
        response = middleware(request)
        self.assertIsNotNone(response)
        self.assertEqual(response.status_code, 403)
        data = json.loads(response.content.decode('utf-8'))
        self.assertEqual(data.get('code'), 'WAF_AGENT_BLOCKED')

    def test_waf_traps_probe_paths(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        request = self.factory.get('/.env')
        request._test_waf = True
        
        response = middleware(request)
        self.assertIsNotNone(response)
        self.assertEqual(response.status_code, 404)
        data = json.loads(response.content.decode('utf-8'))
        self.assertEqual(data.get('code'), 'RESOURCE_NOT_FOUND')

    def test_waf_detects_query_injection(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        request = self.factory.get('/api/v1/search/', {'filter': '../../etc/passwd'})
        request._test_waf = True
        
        response = middleware(request)
        self.assertIsNotNone(response)
        self.assertEqual(response.status_code, 403)
        data = json.loads(response.content.decode('utf-8'))
        self.assertEqual(data.get('code'), 'WAF_INJECTION_DETECTED')

    def test_waf_jails_repeat_offender(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        ip = '203.0.113.195'

        # Trigger immediate jail via sensitive probe
        req_probe = self.factory.get('/.git/config', REMOTE_ADDR=ip)
        req_probe._test_waf = True
        resp_probe = middleware(req_probe)
        self.assertEqual(resp_probe.status_code, 404)

        # Subsequent legitimate request from the same IP is now jailed
        req_legit = self.factory.get('/api/v1/health/', REMOTE_ADDR=ip)
        req_legit._test_waf = True
        resp_jailed = middleware(req_legit)
        self.assertEqual(resp_jailed.status_code, 403)
        data = json.loads(resp_jailed.content.decode('utf-8'))
        self.assertEqual(data.get('code'), 'WAF_IP_BLOCKED')

    def test_waf_allows_legitimate_traffic(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        request = self.factory.get(
            '/api/v1/health/',
            HTTP_USER_AGENT='ShieldNet-Mobile/1.0.0 (Android; Dart 3.10)'
        )
        request._test_waf = True
        
        response = middleware(request)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.content, b"OK")

    def test_waf_unjail_mechanism(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        ip = '198.51.100.42'

        # Trigger jail via probe
        req_probe = self.factory.get('/.git/config', REMOTE_ADDR=ip)
        req_probe._test_waf = True
        middleware(req_probe)

        self.assertTrue(EmbeddedWAFMiddleware.is_ip_jailed(ip))
        self.assertGreater(EmbeddedWAFMiddleware.get_ip_strikes(ip), 0)

        # Unjail the IP
        was_jailed = EmbeddedWAFMiddleware.unjail_ip(ip)
        self.assertTrue(was_jailed)
        self.assertFalse(EmbeddedWAFMiddleware.is_ip_jailed(ip))
        self.assertEqual(EmbeddedWAFMiddleware.get_ip_strikes(ip), 0)

        # Subsequent legitimate request succeeds
        req_legit = self.factory.get('/api/v1/health/', REMOTE_ADDR=ip)
        req_legit._test_waf = True
        resp = middleware(req_legit)
        self.assertEqual(resp.status_code, 200)

    def test_waf_jails_logs_as_warning_not_error(self):
        middleware = EmbeddedWAFMiddleware(lambda req: HttpResponse(b"OK"))
        ip = '198.51.100.99'

        with self.assertLogs('shieldnet.security', level='INFO') as log_ctx:
            req_probe = self.factory.get('/.git/config', REMOTE_ADDR=ip)
            req_probe._test_waf = True
            middleware(req_probe)

            # Ensure none of the WAF mitigation logs were emitted as ERROR
            for record in log_ctx.records:
                self.assertNotEqual(
                    record.levelname,
                    'ERROR',
                    f"WAF event logged as ERROR instead of WARNING/INFO: {record.getMessage()}"
                )

    def test_sentry_scrub_drops_waf_events(self):
        from shield_api.sentry_config import scrub_sentry_event

        waf_event = {
            'logentry': {
                'message': '[WAF_JAIL] IP 142.120.119.241 mise en quarantaine pour 30 minutes.'
            }
        }
        self.assertIsNone(scrub_sentry_event(waf_event, {}))

        strike_event = {
            'logentry': {
                'message': '[WAF_STRIKE] IP 142.120.119.241 a reçu un avertissement'
            }
        }
        self.assertIsNone(scrub_sentry_event(strike_event, {}))

        normal_event = {
            'logentry': {
                'message': 'Database connection error'
            }
        }
        scrubbed = scrub_sentry_event(normal_event, {})
        self.assertIsNotNone(scrubbed)
        self.assertEqual(scrubbed['logentry']['message'], 'Database connection error')

    def test_unjail_management_command(self):
        from io import StringIO
        from django.core.management import call_command

        ip = '142.120.119.241'
        # Jail IP manually via WAF prefix
        cache.set(f"{EmbeddedWAFMiddleware.JAIL_PREFIX}{ip}", True, timeout=60)
        cache.set(f"{EmbeddedWAFMiddleware.STRIKE_PREFIX}{ip}", 3, timeout=60)

        # Status check
        out_status = StringIO()
        call_command('unjail_ip', ip, status_only=True, stdout=out_status)
        self.assertIn('En quarantaine: True', out_status.getvalue())

        # Unjail command execution
        out_unjail = StringIO()
        call_command('unjail_ip', ip, stdout=out_unjail)
        self.assertIn('retiree avec succes', out_unjail.getvalue())
        self.assertFalse(EmbeddedWAFMiddleware.is_ip_jailed(ip))


class Custom404ViewTests(TestCase):
    def setUp(self):
        self.factory = RequestFactory()

    def test_custom_404_web_request_renders_html(self):
        from shield_api.public_views import custom_404_view
        request = self.factory.get('/non-existent-page/', HTTP_ACCEPT='text/html,application/xhtml+xml')
        
        response = custom_404_view(request)
        self.assertEqual(response.status_code, 404)
        self.assertIn('text/html', response.get('Content-Type'))
        content = response.content.decode('utf-8')
        self.assertIn('Page introuvable', content)
        self.assertIn('/non-existent-page/', content)
        self.assertIn('Retour à l\'accueil', content)

    def test_custom_404_api_request_renders_json(self):
        from shield_api.public_views import custom_404_view
        request = self.factory.get('/api/v1/invalid-route/', HTTP_ACCEPT='application/json')
        
        response = custom_404_view(request)
        self.assertEqual(response.status_code, 404)
        self.assertIn('application/json', response.get('Content-Type'))
        data = json.loads(response.content.decode('utf-8'))
        self.assertEqual(data.get('code'), 'RESOURCE_NOT_FOUND')
        self.assertEqual(data.get('path'), '/api/v1/invalid-route/')
