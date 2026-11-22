import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shieldnet/core/utils/logger.dart';
import '../error/user_friendly_error.dart';

/// Mixin pour StatefulWidgets offrant une résilience absolue (Zero-Crash Lifecycle).
/// Prévient tout appel à `setState() after dispose()`, sécurise les dialogues et SnackBars,
/// et encadre les opérations asynchrones.
mixin SafeState<T extends StatefulWidget> on State<T> {
  /// Exécute `setState` uniquement si le widget est encore monté dans l'arbre d'éléments
  void safeSetState(VoidCallback fn) {
    if (mounted) {
      setState(fn);
    }
  }

  /// Exécute une opération asynchrone avec garantie de non-plantage en cas de démontage du widget
  Future<R?> safeAsyncAction<R>({
    required Future<R> Function() action,
    void Function(R result)? onSuccess,
    void Function(dynamic error)? onError,
    bool showToastOnError = true,
  }) async {
    try {
      final result = await action();
      if (mounted && onSuccess != null) {
        onSuccess(result);
      }
      return result;
    } catch (e, stack) {
      AppLogger.log('[SafeState] Exception interceptée dans action asynchrone: $e\n$stack');
      if (mounted && context.mounted) {
        if (onError != null) {
          onError(e);
        } else if (showToastOnError) {
          final isEn = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
          final friendlyError = UserFriendlyError.from(e, isEn: isEn);
          safeShowSnackBar(
            SnackBar(
              content: Text(friendlyError.toToastString()),
              behavior: SnackBarBehavior.floating,
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
      return null;
    }
  }

  /// Affiche un SnackBar de façon sécurisée (sans crash si le context est en cours de démontage)
  void safeShowSnackBar(SnackBar snackBar) {
    if (!mounted || !context.mounted) return;
    try {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(snackBar);
    } catch (e) {
      AppLogger.log('[SafeState] Impossible d\'afficher le SnackBar: $e');
    }
  }

  /// Ferme la boîte de dialogue ou la vue courante en toute sécurité
  void safePop<R>([R? result]) {
    if (!mounted || !context.mounted) return;
    try {
      final nav = Navigator.maybeOf(context);
      if (nav != null && nav.canPop()) {
        nav.pop(result);
      }
    } catch (e) {
      AppLogger.log('[SafeState] Erreur lors de safePop: $e');
    }
  }
}

/// Extension utilitaire sur [BuildContext] pour sécuriser les interactions sans crash
extension SafeContextExtension on BuildContext {
  /// Affiche un SnackBar de façon fail-safe
  void safeShowSnackBar(SnackBar snackBar) {
    if (!mounted) return;
    try {
      final messenger = ScaffoldMessenger.maybeOf(this);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(snackBar);
    } catch (e) {
      AppLogger.log('[SafeContext] Échec de présentation du SnackBar: $e');
    }
  }

  /// Ferme la route courante si possible
  void safePop<T>([T? result]) {
    if (!mounted) return;
    try {
      final nav = Navigator.maybeOf(this);
      if (nav != null && nav.canPop()) {
        nav.pop<T>(result);
      }
    } catch (e) {
      AppLogger.log('[SafeContext] Échec de safePop: $e');
    }
  }
}
