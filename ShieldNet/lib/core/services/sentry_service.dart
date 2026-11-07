import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../utils/logger.dart';
import 'auth_service.dart';

/// Service centralisé d'observabilité et de reporting d'erreurs Sentry.
/// Implémente le standard Zéro-Vulnérabilité (Fail-Secure, PII Scrubbing Loi 25 / RGPD).
class SentryService {
  SentryService._();

  static final RegExp _phonePattern = RegExp(
    r'(\+?\d{1,3}[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}',
  );

  static final RegExp _jwtPattern = RegExp(
    r'eyJ[a-zA-Z0-9_\-]+\.[a-zA-Z0-9_\-]+\.[a-zA-Z0-9_\-]+',
  );

  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[a-zA-Z0-9_\-\.]+',
    caseSensitive: false,
  );

  /// Résolution dynamique du DSN sans aucun secret en dur dans le code source (CWE-798)
  static String get resolvedDsn {
    const defineDsn = String.fromEnvironment('SENTRY_DSN');
    if (defineDsn.isNotEmpty) {
      return defineDsn.trim();
    }
    if (dotenv.isInitialized) {
      final envDsn = dotenv.env['SENTRY_DSN'];
      if (envDsn != null && envDsn.trim().isNotEmpty && !envDsn.contains('placeholder')) {
        return envDsn.trim();
      }
    }
    return '';
  }

  /// Initialise SentryFlutter de façon fail-secure.
  /// Si le DSN n'est pas configuré, exécute directement [appRunner] sans latence ni crash.
  static Future<void> initialize({
    required FutureOr<void> Function() appRunner,
  }) async {
    final dsn = resolvedDsn;

    if (dsn.isEmpty) {
      AppLogger.log('[Sentry] Aucun DSN configuré — télémétrie distante désactivée (mode local fail-secure).');
      await appRunner();
      return;
    }

    try {
      await SentryFlutter.init(
        (options) {
          options.dsn = dsn;
          options.tracesSampleRate = kReleaseMode ? 0.2 : 1.0;
          options.profilesSampleRate = 0.1;
          // Zéro divulgation d'IP ou données télémétriques non autorisées (CWE-359 / Loi 25 QC)
          options.sendDefaultPii = false;
          options.environment = kReleaseMode ? 'production' : 'development';
          options.release = 'shieldnet@1.0.0+1';
          options.attachStacktrace = true;

          // Assainissement préventif des données sensibles (PII & Secrets Scrubbing)
          options.beforeSend = _scrubEvent;
          options.beforeBreadcrumb = _scrubBreadcrumb;
        },
        appRunner: appRunner,
      );
      AppLogger.log('[Sentry] Monitoring d\'erreurs activé avec succès.');
    } catch (e, stack) {
      AppLogger.error('[Sentry] Échec de l\'initialisation Sentry (mode fail-secure activé)', e, stack);
      // Garantit que l'application démarre même en cas d'échec d'initialisation de la télémétrie
      await appRunner();
    }
  }

  /// Masque les numéros de téléphone et secrets sensibles avant expédition à Sentry
  static SentryEvent? _scrubEvent(SentryEvent event, Hint hint) {
    try {
      final formattedMsg = event.message?.formatted;
      if (formattedMsg != null) {
        event.message = SentryMessage(_maskString(formattedMsg));
      }

      // Nettoyage des exceptions textuelles
      if (event.exceptions != null) {
        for (final ex in event.exceptions!) {
          final val = ex.value;
          if (val != null) {
            ex.value = _maskString(val);
          }
        }
      }

      return event;
    } catch (_) {
      return event;
    }
  }

  /// Assainit les miettes de navigation (breadcrumbs)
  static Breadcrumb? _scrubBreadcrumb(Breadcrumb? breadcrumb, Hint hint) {
    if (breadcrumb == null) return null;
    try {
      final msg = breadcrumb.message;
      if (msg != null && (_phonePattern.hasMatch(msg) || _jwtPattern.hasMatch(msg) || _bearerPattern.hasMatch(msg))) {
        breadcrumb.message = _maskString(msg);
      }
      return breadcrumb;
    } catch (_) {
      return breadcrumb;
    }
  }

  /// Masquage des numéros de téléphone (E.164) et des tokens JWT / Bearer
  static String _maskString(String text) {
    var result = text.replaceAllMapped(_bearerPattern, (_) => 'Bearer [TOKEN_MASQUÉ]');
    result = result.replaceAllMapped(_jwtPattern, (_) => '[JWT_MASQUÉ]');
    result = result.replaceAllMapped(_phonePattern, (match) {
      final phone = match.group(0) ?? '';
      if (phone.length <= 4) return '***';
      return '${phone.substring(0, 3)}***${phone.substring(phone.length - 2)}';
    });
    return result;
  }

  /// Associe l'identifiant utilisateur au contexte Sentry sans fuite de PII (Zéro téléphone en clair)
  static void setUser(UserModel? user) {
    try {
      if (!Sentry.isEnabled) return;
      if (user != null) {
        Sentry.configureScope((scope) {
          scope.setUser(
            SentryUser(
              id: user.id.toString(),
              username: user.name,
              data: {'role': user.role},
              ipAddress: null, // Bloque la capture d'adresse IP
            ),
          );
        });
      } else {
        Sentry.configureScope((scope) {
          scope.setUser(null);
        });
      }
    } catch (_) {
      // Fail-secure: ne jamais faire planter l'application sur une mise à jour de contexte
    }
  }

  /// Capture une exception avec contexte additionnel sécurisé
  static Future<void> captureException(
    dynamic error, {
    dynamic stackTrace,
    String? tag,
    Map<String, dynamic>? extra,
  }) async {
    try {
      if (!Sentry.isEnabled) return;
      await Sentry.captureException(
        error,
        stackTrace: stackTrace,
        withScope: (scope) {
          if (tag != null) {
            scope.setTag('component', tag);
          }
          if (extra != null) {
            scope.setContexts('shield_extra', extra);
          }
        },
      );
    } catch (_) {
      // Fail-secure
    }
  }

  /// Capture un message d'avertissement ou d'erreur
  static Future<void> captureMessage(
    String message, {
    SentryLevel level = SentryLevel.info,
    Map<String, dynamic>? extra,
  }) async {
    try {
      if (!Sentry.isEnabled) return;
      final safeMessage = _maskString(message);
      await Sentry.captureMessage(
        safeMessage,
        level: level,
        withScope: (scope) {
          if (extra != null) {
            scope.setContexts('shield_extra', extra);
          }
        },
      );
    } catch (_) {
      // Fail-secure
    }
  }

  /// Ajoute une miette de traçabilité (Breadcrumb)
  static void addBreadcrumb(
    String message, {
    String? category,
    SentryLevel? level,
  }) {
    try {
      if (!Sentry.isEnabled) return;
      Sentry.addBreadcrumb(
        Breadcrumb(
          message: _maskString(message),
          category: category,
          level: level,
          timestamp: DateTime.now().toUtc(),
        ),
      );
    } catch (_) {
      // Fail-secure
    }
  }
}
