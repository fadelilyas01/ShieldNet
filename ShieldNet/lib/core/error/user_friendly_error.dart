import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';

/// Formateur d'erreurs en langage clair et rassurant (Standard Senior UX Writing).
/// Éradique tout code HTTP brut (400, 401, 500), trace de pile ou jargon technique.
/// Répond systématiquement aux 3 questions essentielles pour l'utilisateur :
/// 1. Que s'est-il passé ?
/// 2. Quel est l'impact sur mes données ?
/// 3. Quelle est la solution immédiate ?
class UserFriendlyError {
  final String title;
  final String message;
  final String? recoveryAction;

  const UserFriendlyError({
    required this.title,
    required this.message,
    this.recoveryAction,
  });

  /// Traduit une exception quelconque en message compréhensible et rassurant
  factory UserFriendlyError.from(dynamic error, {bool isEn = false}) {
    if (error is SocketException ||
        (error is DioException && error.type == DioExceptionType.connectionError)) {
      return UserFriendlyError(
        title: isEn ? 'Connection unavailable' : 'Connexion indisponible',
        message: isEn
            ? 'The application could not reach the ShieldNet security servers. Your local call protection remains fully active.'
            : 'L\'application n\'a pas pu joindre les serveurs ShieldNet. Votre filtrage local reste 100% actif et continue de vous protéger.',
        recoveryAction: isEn
            ? 'Check your Wi-Fi or mobile data connection and try again.'
            : 'Vérifiez votre connexion Wi-Fi ou données mobiles et réessayez.',
      );
    }

    if (error is TimeoutException ||
        (error is DioException &&
            (error.type == DioExceptionType.connectionTimeout ||
                error.type == DioExceptionType.receiveTimeout ||
                error.type == DioExceptionType.sendTimeout))) {
      return UserFriendlyError(
        title: isEn ? 'Server timeout' : 'Délai d\'attente dépassé',
        message: isEn
            ? 'The remote verification took too long to reply. Your phone is still secured by the local blacklist.'
            : 'Le serveur met trop de temps à répondre. Votre appareil reste protégé par la liste noire locale.',
        recoveryAction: isEn ? 'Please try again in a few seconds.' : 'Veuillez réitérer votre demande dans quelques instants.',
      );
    }

    if (error is DioException && error.response != null) {
      final statusCode = error.response?.statusCode;
      final responseData = error.response?.data;

      // Message spécifique fourni par le backend si propre
      if (responseData is Map && responseData['detail'] is String) {
        final detail = responseData['detail'] as String;
        if (!detail.contains('Traceback') && !detail.contains('exception') && !detail.contains('Error:')) {
          return UserFriendlyError(
            title: isEn ? 'Notice' : 'Information',
            message: detail,
            recoveryAction: isEn ? 'Please review your input.' : 'Vérifiez les données saisies.',
          );
        }
      }

      if (statusCode == 401 || statusCode == 403) {
        return UserFriendlyError(
          title: isEn ? 'Authentication required' : 'Session à renouveler',
          message: isEn
              ? 'Your security session has expired or requires re-authentication. Your local settings are preserved.'
              : 'Votre session de sécurité a expiré ou nécessite une nouvelle confirmation. Vos paramètres locaux sont préservés.',
          recoveryAction: isEn ? 'Please sign in again to continue.' : 'Veuillez vous reconnecter pour continuer.',
        );
      }

      if (statusCode == 429) {
        return UserFriendlyError(
          title: isEn ? 'Rate limit reached' : 'Limite de requêtes atteinte',
          message: isEn
              ? 'Several requests were submitted in a short time. Your protection is active and secured.'
              : 'Plusieurs demandes ont été envoyées rapidement. Vos données et votre protection restent actives.',
          recoveryAction: isEn ? 'Please wait a moment before trying again.' : 'Patientez quelques instants avant de renouveler l\'action.',
        );
      }

      if (statusCode != null && statusCode >= 500) {
        return UserFriendlyError(
          title: isEn ? 'Service temporarily busy' : 'Service temporairement indisponible',
          message: isEn
              ? 'The remote verification service is undergoing maintenance. All local spam filtering is still working normally.'
              : 'Le service de vérification distante est temporairement occupé. Le filtrage local continue de bloquer les spams normalement.',
          recoveryAction: isEn ? 'Please try again later.' : 'Réessayez dans quelques minutes.',
        );
      }
    }

    // Erreur générique propre et empathique
    return UserFriendlyError(
      title: isEn ? 'Operation not completed' : 'Action momentanément interrompue',
      message: isEn
          ? 'An unexpected issue occurred while processing your request. Your security settings remain intact.'
          : 'Une anomalie temporaire est survenue lors de l\'opération. Vos règles de protection restent parfaitement intactes.',
      recoveryAction: isEn ? 'Please try again.' : 'Vous pouvez renouveler votre tentative en toute sécurité.',
    );
  }

  /// Chaîne formatée concise pour les SnackBars
  String toToastString({bool includeRecovery = true}) {
    if (includeRecovery && recoveryAction != null && recoveryAction!.isNotEmpty) {
      return '$message $recoveryAction';
    }
    return message;
  }
}
