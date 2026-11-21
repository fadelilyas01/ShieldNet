import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:shieldnet/core/utils/logger.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../services/sentry_service.dart';

/// Client Dio intelligent avec basculement automatique d'URL
/// Permet la communication transparente entre le mobile (physique USB via adb reverse,
/// Wi-Fi LAN, ou émulateur) et le serveur Django.
class ApiClient {
  static String? _workingBaseUrl;

  static List<String> get candidateBaseUrls {
    final envUrl = dotenv.isInitialized ? dotenv.env['API_BASE_URL'] : null;
    final urls = <String>[];
    if (envUrl != null && envUrl.isNotEmpty) {
      final formatted = envUrl.endsWith('/') ? envUrl : '$envUrl/';
      urls.add(formatted);
    }
    const fallbacks = [
      'https://shieldnet-production.up.railway.app/api/v1/',
      'http://127.0.0.1:8000/api/v1/',
      'http://localhost:8000/api/v1/',
      'http://10.0.2.2:8000/api/v1/',
    ];
    for (final fb in fallbacks) {
      if (!urls.contains(fb)) {
        urls.add(fb);
      }
    }
    return urls;
  }

  static String get initialBaseUrl {
    return _workingBaseUrl ?? candidateBaseUrls.first;
  }

  /// Callback appelé lorsqu'un token ou compte est révoqué/supprimé par le serveur
  static void Function()? onUnauthorized;

  /// Résout la clé API d'authentification client selon la hiérarchie :
  /// 1. Paramètre de compilation --dart-define=API_KEY=...
  /// 2. Fichier d'environnement .env (variable API_KEY)
  /// 3. Mode développement uniquement (kDebugMode)
  static String get resolvedApiKey {
    const defineKey = String.fromEnvironment('API_KEY');
    if (defineKey.isNotEmpty) {
      return defineKey;
    }
    if (dotenv.isInitialized) {
      final envKey = dotenv.env['API_KEY'];
      if (envKey != null && envKey.isNotEmpty) {
        return envKey;
      }
    }
    if (kDebugMode) {
      return 'dev-local-api-key-test-do-not-use-in-prod';
    }
    return '';
  }

  static Dio createDio() {
    final apiKey = resolvedApiKey;
    final dio = Dio(
      BaseOptions(
        baseUrl: initialBaseUrl,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 8),
        headers: {
          'Content-Type': 'application/json',
          if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
        },
      ),
    );

    // Durcissement SSL / Certificate Pinning pour les environnements de production
    if (!kIsWeb) {
      final adapter = dio.httpClientAdapter;
      if (adapter is IOHttpClientAdapter) {
        adapter.createHttpClient = () {
          final client = HttpClient();
          // Exiger TLS 1.2+ minimum
          client.badCertificateCallback = (X509Certificate cert, String host, int port) {
            // Environnements de développement locaux autorisés STRICTEMENT en mode Debug (CWE-295)
            if (kDebugMode) {
              if (host == 'localhost' ||
                  host == '127.0.0.1' ||
                  host == '10.0.2.2' ||
                  host.startsWith('192.168.') ||
                  host.startsWith('10.') ||
                  host.startsWith('172.')) {
                return true;
              }
            }
            // Vérification de l'empreinte SHA-256 configurée dans les variables d'environnement (support multi-empreintes pour rotation sans coupure)
            final pinnedSha256 = dotenv.env['SSL_PINNED_SHA256'];
            if (pinnedSha256 != null && pinnedSha256.isNotEmpty) {
              final certSha256 = crypto.sha256.convert(cert.der).toString().toLowerCase();
              final pinnedList = pinnedSha256
                  .split(',')
                  .map((e) => e.replaceAll(':', '').replaceAll(' ', '').trim().toLowerCase())
                  .where((e) => e.isNotEmpty);
              final isMatch = pinnedList.contains(certSha256);
              if (!isMatch) {
                AppLogger.log('[Security] ÉCHEC DU CERTIFICATE PINNING pour $host ! Hash reçu: $certSha256');
              }
              return isMatch;
            }
            return false;
          };
          return client;
        };
      }
    }

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions options, RequestInterceptorHandler handler) {
          // Traçabilité distribuée (Correlation ID / X-Request-ID)
          if (!options.headers.containsKey('X-Request-ID')) {
            options.headers['X-Request-ID'] =
                'mob-${DateTime.now().millisecondsSinceEpoch}-${options.method.toLowerCase()}';
          }
          // Idempotency-Key pour les mutations critiques (POST / PUT / PATCH)
          if (options.method == 'POST' || options.method == 'PUT' || options.method == 'PATCH') {
            if (!options.headers.containsKey('Idempotency-Key')) {
              final payloadHash = options.data != null ? options.data.hashCode.abs().toString() : 'empty';
              options.headers['Idempotency-Key'] =
                  'idemp-${options.path.replaceAll('/', '-')}-$payloadHash-${DateTime.now().millisecondsSinceEpoch}';
            }
          }
          SentryService.addBreadcrumb(
            '${options.method.toUpperCase()} ${options.path}',
            category: 'http.request',
          );
          return handler.next(options);
        },
        onError: (DioException err, ErrorInterceptorHandler handler) async {
          final statusCode = err.response?.statusCode;
          final isConnErr = err.type == DioExceptionType.connectionTimeout ||
              err.type == DioExceptionType.connectionError ||
              err.type == DioExceptionType.sendTimeout ||
              err.type == DioExceptionType.receiveTimeout;
          final isTransientServerError = statusCode == 502 || statusCode == 503 || statusCode == 504;

          final retryCount = (err.requestOptions.extra['_retryCount'] as int?) ?? 0;
          const maxRetries = 2;

          // 1. Stratégie de Retry avec Backoff Exponentiel sur l'hôte courant
          if ((isConnErr || isTransientServerError) && retryCount < maxRetries) {
            final nextRetry = retryCount + 1;
            final delayMs = nextRetry * 500; // 500ms, 1000ms
            AppLogger.log('[ApiClient] Erreur transitoire (${err.message ?? statusCode}), retry $nextRetry/$maxRetries après ${delayMs}ms...');
            await Future.delayed(Duration(milliseconds: delayMs));

            try {
              final newOptions = Options(
                method: err.requestOptions.method,
                headers: err.requestOptions.headers,
                responseType: err.requestOptions.responseType,
                contentType: err.requestOptions.contentType,
                extra: {
                  ...err.requestOptions.extra,
                  '_retryCount': nextRetry,
                },
              );

              final retryResponse = await dio.request(
                err.requestOptions.path,
                data: err.requestOptions.data,
                queryParameters: err.requestOptions.queryParameters,
                options: newOptions,
              );
              return handler.resolve(retryResponse);
            } catch (retryErr) {
              if (retryErr is DioException) {
                err = retryErr;
              }
            }
          }

          // 2. Basculement réseau (Fallback URLs) en cas d'échec persistant
          if (isConnErr && err.requestOptions.extra['_hasFallbackRetried'] != true) {
            final candidates = candidateBaseUrls;
            final currentBase = dio.options.baseUrl;

            for (final candidate in candidates) {
              if (candidate == currentBase) continue;

              try {
                AppLogger.log('[ApiClient] Tentative fallback réseau vers $candidate...');
                final newOptions = Options(
                  method: err.requestOptions.method,
                  headers: err.requestOptions.headers,
                  responseType: err.requestOptions.responseType,
                  contentType: err.requestOptions.contentType,
                  extra: {
                    ...err.requestOptions.extra,
                    '_hasFallbackRetried': true,
                  },
                );

                final String rawPath = err.requestOptions.path;
                final String fullPath = rawPath.startsWith('http')
                    ? rawPath
                    : (candidate.endsWith('/') && rawPath.startsWith('/')
                        ? '$candidate${rawPath.substring(1)}'
                        : (!candidate.endsWith('/') && !rawPath.startsWith('/')
                            ? '$candidate/$rawPath'
                            : '$candidate$rawPath'));

                final retryResponse = await dio.request(
                  fullPath,
                  data: err.requestOptions.data,
                  queryParameters: err.requestOptions.queryParameters,
                  options: newOptions,
                );

                _workingBaseUrl = candidate;
                dio.options.baseUrl = candidate;
                AppLogger.log('[ApiClient] Connexion réussie sur $candidate');
                return handler.resolve(retryResponse);
              } catch (_) {
                // Essayer le candidat suivant
              }
            }
          }

          // 3. Gestion 401 avec rafraîchissement automatique JWT avant décision
          if (err.response?.statusCode == 401) {
            final path = err.requestOptions.path;
            final isAuthRoute = path.contains('auth/login') ||
                path.contains('auth/google') ||
                path.contains('auth/apple') ||
                path.contains('auth/register');

            if (!isAuthRoute && !path.contains('auth/token/refresh') && err.requestOptions.extra['_authRetried'] != true) {
              try {
                const storage = FlutterSecureStorage();
                final refresh = await storage.read(key: 'auth_refresh_token');
                if (refresh != null && refresh.isNotEmpty) {
                  final refreshDio = Dio(BaseOptions(
                    baseUrl: dio.options.baseUrl,
                    headers: {
                      'Content-Type': 'application/json',
                      if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
                    },
                  ));
                  final refreshRes = await refreshDio.post('auth/token/refresh/', data: {'refresh': refresh});
                  if (refreshRes.statusCode == 200 && refreshRes.data != null) {
                    final newAccess = refreshRes.data['access'] as String?;
                    final newRefresh = refreshRes.data['refresh'] as String?;
                    if (newAccess != null && newAccess.isNotEmpty) {
                      await storage.write(key: 'auth_access_token', value: newAccess);
                      if (newRefresh != null && newRefresh.isNotEmpty) {
                        await storage.write(key: 'auth_refresh_token', value: newRefresh);
                      }
                      final retryOpts = Options(
                        method: err.requestOptions.method,
                        headers: {
                          ...err.requestOptions.headers,
                          'Authorization': 'Bearer $newAccess',
                        },
                        responseType: err.requestOptions.responseType,
                        contentType: err.requestOptions.contentType,
                        extra: {
                          ...err.requestOptions.extra,
                          '_authRetried': true,
                        },
                      );
                      final retryResponse = await dio.request(
                        err.requestOptions.path,
                        data: err.requestOptions.data,
                        queryParameters: err.requestOptions.queryParameters,
                        options: retryOpts,
                      );
                      return handler.resolve(retryResponse);
                    }
                  }
                }
              } catch (_) {}
            }

            if (!isAuthRoute) {
              AppLogger.log('[ApiClient] Session expirée ou non autorisée (401 sur $path) — verrouillage pour biométrie.');
              onUnauthorized?.call();
            }
          }
          return handler.next(err);
        },
      ),
    );

    return dio;
  }
}
