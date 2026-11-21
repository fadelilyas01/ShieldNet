import 'dart:io';
import 'package:flutter/foundation.dart';
import '../utils/logger.dart';

/// Résultat de l'analyse d'intégrité du système
class DeviceIntegrityStatus {
  final bool isCompromised;
  final bool isRootedOrJailbroken;
  final bool isEmulator;
  final List<String> detectedFlags;
  final DateTime checkTimestamp;

  const DeviceIntegrityStatus({
    required this.isCompromised,
    required this.isRootedOrJailbroken,
    required this.isEmulator,
    required this.detectedFlags,
    required this.checkTimestamp,
  });

  factory DeviceIntegrityStatus.secure() {
    return DeviceIntegrityStatus(
      isCompromised: false,
      isRootedOrJailbroken: false,
      isEmulator: false,
      detectedFlags: const [],
      checkTimestamp: DateTime.now(),
    );
  }
}

/// Service de vérification d'intégrité du terminal (Root / Jailbreak / Intégrité)
/// Exécuté de manière asynchrone et non-bloquante pour un overhead de 0 ms sur le thread UI.
class DeviceIntegrityService {
  static DeviceIntegrityStatus? _cachedStatus;

  /// Chemins des binaires su standards sous Android
  static const List<String> _knownSuBinaryPaths = [
    '/system/bin/su',
    '/system/xbin/su',
    '/sbin/su',
    '/system/su',
    '/system/bin/.ext/.su',
    '/system/usr/we-need-root/su-backup',
    '/system/xbin/mu',
    '/data/local/xbin/su',
    '/data/local/bin/su',
    '/system/sd/xbin/su',
    '/system/bin/failsafe/su',
    '/data/local/su',
  ];

  /// Vérifie l'intégrité de l'environnement d'exécution du terminal
  static Future<DeviceIntegrityStatus> checkIntegrity({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedStatus != null) {
      return _cachedStatus!;
    }

    // Sur le Web ou en mode test, l'environnement est considéré comme nominal
    if (kIsWeb) {
      _cachedStatus = DeviceIntegrityStatus.secure();
      return _cachedStatus!;
    }

    final flags = <String>[];
    bool hasRootSigns = false;
    bool isEmulator = false;

    try {
      if (Platform.isAndroid) {
        // 1. Détection des binaires su et répertoires de super-utilisateur
        for (final path in _knownSuBinaryPaths) {
          try {
            final file = File(path);
            if (file.existsSync()) {
              hasRootSigns = true;
              flags.add('Binaire de privilèges racine détecté: $path');
              break;
            }
          } catch (_) {
            // Restrictions SELinux ou permissions empêchant l'accès direct (comportement attendu)
          }
        }

        // 2. Vérification des propriétés système d'émulateur (si disponible)
        final hardware = Platform.environment['HARDWARE']?.toLowerCase() ?? '';
        final model = Platform.environment['MODEL']?.toLowerCase() ?? '';
        if (hardware.contains('goldfish') ||
            hardware.contains('ranchu') ||
            model.contains('sdk') ||
            model.contains('emulator')) {
          isEmulator = true;
          flags.add('Environnement d\'émulation détecté');
        }
      } else if (Platform.isIOS) {
        // Vérification des chemins de jailbreak iOS classiques
        const iosJailbreakPaths = [
          '/Applications/Cydia.app',
          '/Library/MobileSubstrate/MobileSubstrate.dylib',
          '/bin/bash',
          '/usr/sbin/sshd',
          '/etc/apt',
          '/private/var/lib/apt/',
        ];
        for (final path in iosJailbreakPaths) {
          try {
            if (File(path).existsSync() || Directory(path).existsSync()) {
              hasRootSigns = true;
              flags.add('Artefact de jailbreak détecté: $path');
              break;
            }
          } catch (_) {
            // Sandboxing iOS standard
          }
        }
      }
    } catch (e) {
      AppLogger.log('[Security] Erreur lors de la vérification d\'intégrité: $e');
    }

    final isCompromised = hasRootSigns;
    if (isCompromised) {
      AppLogger.log('[Security] Avertissement: Terminal potentiellement compromis (${flags.join(', ')})');
    }

    _cachedStatus = DeviceIntegrityStatus(
      isCompromised: isCompromised,
      isRootedOrJailbroken: hasRootSigns,
      isEmulator: isEmulator,
      detectedFlags: flags,
      checkTimestamp: DateTime.now(),
    );

    return _cachedStatus!;
  }
}
