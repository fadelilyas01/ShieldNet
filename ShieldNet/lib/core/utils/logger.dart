import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class AppLogger {
  AppLogger._();

  static void log(String message) {
    if (kDebugMode) {
      debugPrint('[INFO] $message');
    }
  }

  static void error(String message, [Object? error, StackTrace? stackTrace]) {
    if (kDebugMode) {
      debugPrint('[ERROR] $message');
      if (error != null) debugPrint('Exception: $error');
      if (stackTrace != null) debugPrint('StackTrace: $stackTrace');
    }
    try {
      if (Sentry.isEnabled) {
        if (error != null) {
          Sentry.captureException(
            error,
            stackTrace: stackTrace,
            withScope: (scope) {
              scope.setContexts('logger', {'message': message});
            },
          );
        } else {
          Sentry.captureMessage(
            message,
            level: SentryLevel.error,
          );
        }
      }
    } catch (_) {
      // Fail-secure: ne jamais propager d'erreur depuis la journalisation
    }
  }
}
