import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:local_auth/local_auth.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/secret_store.dart';
import '../../../core/utils/dates.dart';

abstract interface class BiometricGateway {
  Future<bool> isAvailable();
  Future<bool> authenticate();
}

class DeviceBiometrics implements BiometricGateway {
  final _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock your journal',
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      // Cancelled, locked out or not enrolled: the PIN still works.
      return false;
    }
  }
}

sealed class PinResult {
  const PinResult();
}

class PinAccepted extends PinResult {
  const PinAccepted();
}

class PinRejected extends PinResult {
  const PinRejected(this.wait);

  /// How long further attempts are refused. Zero when one can follow at once.
  final Duration wait;
}

/// Optional PIN. Only a salted, slowly derived hash is stored.
class AppLock {
  AppLock(this._secrets, this._clock);

  final SecretStore _secrets;
  final Clock _clock;

  static const _hashKey = 'pin_hash';
  static const _saltKey = 'pin_salt';
  static const _biometricKey = 'biometric_enabled';
  static const _failuresKey = 'pin_failures';
  static const _blockedUntilKey = 'pin_blocked_until';
  static const _rounds = 10000;
  static final pinPattern = RegExp(r'^\d{4,8}$');

  Future<bool> get isEnabled async => await _secrets.read(_hashKey) != null;

  Future<bool> get biometricsEnabled async =>
      await _secrets.read(_biometricKey) == 'true';

  Future<void> setBiometrics(bool enabled) =>
      _secrets.write(_biometricKey, enabled ? 'true' : null);

  Future<void> setPin(String pin) async {
    if (!pinPattern.hasMatch(pin)) {
      throw const AppException('Use 4 to 8 digits.');
    }
    final random = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => random.nextInt(256)));
    await _secrets.write(_saltKey, salt);
    await _secrets.write(_hashKey, _derive(pin, salt));
    await _clearFailures();
  }

  Future<void> remove() async {
    await _secrets.write(_hashKey, null);
    await _secrets.write(_saltKey, null);
    await setBiometrics(false);
    await _clearFailures();
  }

  /// Checks [pin]. From the fifth wrong attempt on, each one doubles the wait.
  Future<PinResult> verify(String pin) async {
    final now = epochMillis(_clock);
    final blockedUntil =
        int.tryParse(await _secrets.read(_blockedUntilKey) ?? '') ?? 0;
    if (now < blockedUntil) {
      return PinRejected(Duration(milliseconds: blockedUntil - now));
    }
    final hash = await _secrets.read(_hashKey);
    final salt = await _secrets.read(_saltKey);
    if (hash != null && salt != null && _derive(pin, salt) == hash) {
      await _clearFailures();
      return const PinAccepted();
    }
    final failures =
        (int.tryParse(await _secrets.read(_failuresKey) ?? '') ?? 0) + 1;
    await _secrets.write(_failuresKey, '$failures');
    if (failures < 5) return const PinRejected(Duration.zero);
    final wait = Duration(seconds: 30 * pow(2, min(failures - 5, 6)).toInt());
    await _secrets.write(_blockedUntilKey, '${now + wait.inMilliseconds}');
    return PinRejected(wait);
  }

  Future<void> _clearFailures() async {
    await _secrets.write(_failuresKey, null);
    await _secrets.write(_blockedUntilKey, null);
  }

  /// PBKDF2-HMAC-SHA256, one 32-byte block.
  static String _derive(String pin, String salt) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    var block = hmac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
    final result = Uint8List.fromList(block);
    for (var round = 1; round < _rounds; round++) {
      block = hmac.convert(block).bytes;
      for (var i = 0; i < result.length; i++) {
        result[i] ^= block[i];
      }
    }
    return base64Encode(result);
  }
}
