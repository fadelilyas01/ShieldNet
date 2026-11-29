import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/security/crypto_utils.dart';
import '../../domain/entities/blacklisted_entry.dart';
import '../../domain/repositories/blacklist_repository.dart';
import '../../domain/usecases/get_blacklist_usecase.dart';
import '../../domain/usecases/sync_blacklist_usecase.dart';
import '../../domain/usecases/check_number_usecase.dart';
import '../../domain/usecases/report_spam_usecase.dart';
import '../../data/repositories/blacklist_repository_impl.dart';
import '../../../../core/services/call_screening_service.dart';

// Providers pour l'accès au repository et aux cas d'usage de filtrage
final blacklistRepositoryProvider = Provider<BlacklistRepository>((ref) {
  return BlacklistRepositoryImpl();
});

final getBlacklistUseCaseProvider = Provider<GetBlacklistUseCase>((ref) {
  return GetBlacklistUseCase(ref.watch(blacklistRepositoryProvider));
});

final syncBlacklistUseCaseProvider = Provider<SyncBlacklistUseCase>((ref) {
  return SyncBlacklistUseCase(ref.watch(blacklistRepositoryProvider));
});

final checkNumberUseCaseProvider = Provider<CheckNumberUseCase>((ref) {
  return CheckNumberUseCase(ref.watch(blacklistRepositoryProvider));
});

final reportSpamUseCaseProvider = Provider<ReportSpamUseCase>((ref) {
  return ReportSpamUseCase(ref.watch(blacklistRepositoryProvider));
});

// StateNotifier réactif pour la gestion d'état de la liste noire
class BlacklistNotifier extends StateNotifier<AsyncValue<List<BlacklistedEntry>>> {
  final GetBlacklistUseCase _getBlacklistUseCase;
  final SyncBlacklistUseCase _syncBlacklistUseCase;
  final BlacklistRepository _repository;

  BlacklistNotifier({
    required GetBlacklistUseCase getBlacklistUseCase,
    required SyncBlacklistUseCase syncBlacklistUseCase,
    required BlacklistRepository repository,
  })  : _getBlacklistUseCase = getBlacklistUseCase,
        _syncBlacklistUseCase = syncBlacklistUseCase,
        _repository = repository,
        super(const AsyncValue.data([])) {
    loadBlacklist();
  }

  Future<void> loadBlacklist() async {
    final result = await _getBlacklistUseCase();
    result.fold(
      (failure) => state = AsyncValue.error(failure.message, StackTrace.current),
      (entries) {
        state = AsyncValue.data(entries);
        _syncToNativeScreening(entries);
      },
    );
  }

  void _syncToNativeScreening(List<BlacklistedEntry> entries) async {
    try {
      final itemsToSync = <dynamic>[];
      for (final e in entries) {
        // 1. Toujours synchroniser le hash cryptographique (trouvé en O(1) par isNumberBlacklisted)
        if (e.phoneHash.isNotEmpty) {
          itemsToSync.add(e.phoneHash);
        }
        // 2. Si un numéro brut ou des chiffres complets non masqués sont présents
        final digits = e.maskedNumber.replaceAll(RegExp(r'\D'), '');
        if (!e.maskedNumber.contains('*') && digits.length >= 7) {
          final val = int.tryParse(digits);
          if (val != null) itemsToSync.add(val);
          itemsToSync.add(digits);
          itemsToSync.add('+$digits');
        }
      }
      if (itemsToSync.isNotEmpty) {
        await CallScreeningService().syncBlockedNumbersToNative(itemsToSync);
        await CallScreeningService().reloadCallDirectoryExtension();
      }
    } catch (_) {}
  }

  Future<int> syncWithServer() async {
    final result = await _syncBlacklistUseCase();
    return result.fold(
      (failure) {
        throw Exception(failure.message);
      },
      (count) {
        loadBlacklist();
        return count;
      },
    );
  }

  Future<int> clearCache() async {
    final result = await _repository.clearLocalCache();
    return result.fold(
      (failure) => throw Exception(failure.message),
      (count) {
        state = const AsyncValue.data([]);
        return count;
      },
    );
  }

  Future<Either<Failure, bool>> reportSpam({
    required String rawPhoneNumber,
    required String category,
    String? comment,
  }) async {
    // 1. Prise d'effet immédiate (0 ms) dans SQLite + mémoire partagée Android AVANT tout appel réseau
    try {
      final phoneHash = await CryptoUtils.hashPhoneNumberAsync(rawPhoneNumber);
      final masked = CryptoUtils.maskPhoneNumber(rawPhoneNumber);
      await DatabaseHelper.instance.insertOrUpdateBlacklistedNumber(
        BlacklistedNumber(
          phoneHash: phoneHash,
          maskedNumber: masked,
          category: category,
          riskScore: 85,
          reportsCount: 1,
          updatedAt: DateTime.now().toIso8601String(),
          isUserReported: true,
        ),
      );
      await CallScreeningService().syncSingleBlockedNumber(
        phoneHash: phoneHash,
        rawNumber: rawPhoneNumber,
      );
    } catch (_) {}

    // 2. Synchronisation avec le serveur (ou file hors-ligne si réseau absent)
    final result = await _repository.submitSpamReport(
      rawPhoneNumber: rawPhoneNumber,
      category: category,
      comment: comment,
    );

    await loadBlacklist();
    return result;
  }

  /// Retire immédiatement une entrée contestée de l'état en mémoire vive (réactivité 0ms)
  void removeEntryLocally(String phoneHash) {
    state.whenData((entries) {
      state = AsyncValue.data(entries.where((e) => e.phoneHash != phoneHash).toList());
    });
  }

  /// Débloque un numéro manuellement bloqué par l'utilisateur (réactivité 0ms et persistance SQLite)
  Future<bool> unblockNumber(String phoneHash) async {
    removeEntryLocally(phoneHash);
    try {
      await CallScreeningService().removeSingleBlockedNumber(phoneHash);
    } catch (_) {}
    final success = await DatabaseHelper.instance.unblockUserNumber(phoneHash);
    return success;
  }
}

final blacklistControllerProvider =
    StateNotifierProvider<BlacklistNotifier, AsyncValue<List<BlacklistedEntry>>>((ref) {
  return BlacklistNotifier(
    getBlacklistUseCase: ref.watch(getBlacklistUseCaseProvider),
    syncBlacklistUseCase: ref.watch(syncBlacklistUseCaseProvider),
    repository: ref.watch(blacklistRepositoryProvider),
  );
});

/// Alias idiomatique Riverpod
final blacklistProvider = blacklistControllerProvider;

/// Provider donnant le nombre de menaces publiques actives filtrées silencieusement en arrière-plan
final publicThreatIntelCountProvider = FutureProvider<int>((ref) async {
  return await DatabaseHelper.instance.getPublicThreatIntelCount();
});
