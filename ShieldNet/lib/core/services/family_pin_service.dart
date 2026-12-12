import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Service de Code PIN Parental / Protection Famille & Aînés (Zero-Vulnerability).
/// - Sel cryptographique CSPRNG (Random.secure) stocké dans Keychain/Keystore
/// - Empreinte SHA-256 salée (zéro PIN en clair)
/// - Comparaison cryptographique en temps constant (CWE-208)
/// - Verrouillage anti-brute force après 3 tentatives (5 minutes, CWE-307)
class FamilyPinService {
  FamilyPinService._();
  static final FamilyPinService instance = FamilyPinService._();

  static const _storage = FlutterSecureStorage();
  static const _keyHash = 'shieldnet_family_pin_hash';
  static const _keySalt = 'shieldnet_family_pin_salt';
  static const _keyAttempts = 'shieldnet_family_pin_attempts';
  static const _keyLockUntil = 'shieldnet_family_pin_lock_until';

  static const int maxAttempts = 3;
  static const int lockoutSeconds = 300;

  Future<bool> isPinConfigured() async {
    final hash = await _storage.read(key: _keyHash);
    return hash != null && hash.isNotEmpty;
  }

  Future<void> setPin(String pin) async {
    final clean = pin.trim();
    if (clean.length < 4 || clean.length > 8 || !RegExp(r'^\d+$').hasMatch(clean)) {
      throw ArgumentError('Le code PIN doit contenir entre 4 et 8 chiffres.');
    }
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final saltB64 = base64UrlEncode(saltBytes);
    final digest = _hashPin(clean, saltB64);

    await _storage.write(key: _keySalt, value: saltB64);
    await _storage.write(key: _keyHash, value: digest);
    await _storage.delete(key: _keyAttempts);
    await _storage.delete(key: _keyLockUntil);
  }

  Future<void> clearPin() async {
    await _storage.delete(key: _keyHash);
    await _storage.delete(key: _keySalt);
    await _storage.delete(key: _keyAttempts);
    await _storage.delete(key: _keyLockUntil);
  }

  Future<int> remainingLockoutSeconds() async {
    final raw = await _storage.read(key: _keyLockUntil);
    if (raw == null) return 0;
    final until = int.tryParse(raw) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return until > now ? until - now : 0;
  }

  Future<bool> verifyPin(String candidate) async {
    if (await remainingLockoutSeconds() > 0) {
      return false;
    }
    final storedHash = await _storage.read(key: _keyHash);
    final storedSalt = await _storage.read(key: _keySalt);
    if (storedHash == null || storedSalt == null) {
      return false;
    }

    final candidateHash = _hashPin(candidate.trim(), storedSalt);
    if (_constantTimeEquals(storedHash, candidateHash)) {
      await _storage.delete(key: _keyAttempts);
      await _storage.delete(key: _keyLockUntil);
      return true;
    }

    final attempts = (int.tryParse(await _storage.read(key: _keyAttempts) ?? '0') ?? 0) + 1;
    if (attempts >= maxAttempts) {
      final until = (DateTime.now().millisecondsSinceEpoch ~/ 1000) + lockoutSeconds;
      await _storage.write(key: _keyLockUntil, value: until.toString());
      await _storage.delete(key: _keyAttempts);
    } else {
      await _storage.write(key: _keyAttempts, value: attempts.toString());
    }
    return false;
  }

  String _hashPin(String pin, String salt) {
    final bytes = utf8.encode('shieldnet:family_pin:v1:$salt:$pin');
    return sha256.convert(bytes).toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
