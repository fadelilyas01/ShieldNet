import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/error/user_friendly_error.dart';

void main() {
  group('UserFriendlyError — Standard Senior UX Writing & Éradication du Jargon', () {
    test('SocketException est traduit en message rassurant en français', () {
      const error = SocketException('OS Error: Connection refused, errno = 111');
      final friendly = UserFriendlyError.from(error, isEn: false);

      expect(friendly.title, 'Connexion indisponible');
      expect(friendly.message.contains('100% actif'), isTrue);
      expect(friendly.recoveryAction, isNotNull);
      expect(friendly.toToastString().contains('errno'), isFalse);
    });

    test('SocketException est traduit en anglais clair pour les utilisateurs anglophones', () {
      const error = SocketException('Connection reset');
      final friendly = UserFriendlyError.from(error, isEn: true);

      expect(friendly.title, 'Connection unavailable');
      expect(friendly.message.contains('local call protection remains fully active'), isTrue);
    });

    test('DioException timeout est géré avec feedback de réessai', () {
      final dioError = DioException(
        requestOptions: RequestOptions(path: '/api/v1/check/'),
        type: DioExceptionType.connectionTimeout,
      );
      final friendly = UserFriendlyError.from(dioError, isEn: false);

      expect(friendly.title, 'Délai d\'attente dépassé');
      expect(friendly.toToastString().contains('liste noire locale'), isTrue);
    });

    test('HTTP 401 et 403 signalent calmement le besoin de reconnexion', () {
      final dioError = DioException(
        requestOptions: RequestOptions(path: '/api/v1/user/'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/user/'),
          statusCode: 401,
        ),
      );
      final friendly = UserFriendlyError.from(dioError, isEn: false);

      expect(friendly.title, 'Session à renouveler');
      expect(friendly.message.contains('paramètres locaux sont préservés'), isTrue);
    });

    test('HTTP 429 signale la limite de requêtes sans panique', () {
      final dioError = DioException(
        requestOptions: RequestOptions(path: '/api/v1/reports/'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/reports/'),
          statusCode: 429,
        ),
      );
      final friendly = UserFriendlyError.from(dioError, isEn: false);

      expect(friendly.title, 'Limite de requêtes atteinte');
      expect(friendly.message.contains('données et votre protection restent actives'), isTrue);
    });

    test('HTTP 500 n\'expose jamais de détails internes d\'infrastructure', () {
      final dioError = DioException(
        requestOptions: RequestOptions(path: '/api/v1/blacklist/'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/blacklist/'),
          statusCode: 500,
          data: {'detail': 'Internal Server Error: database connection timeout at postgresql://...'},
        ),
      );
      final friendly = UserFriendlyError.from(dioError, isEn: false);

      expect(friendly.title, 'Service temporairement indisponible');
      expect(friendly.message.contains('postgresql'), isFalse);
      expect(friendly.toToastString().contains('500'), isFalse);
    });
  });
}
