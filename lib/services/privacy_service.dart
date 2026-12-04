import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/sites/sites_repository.dart';

/// Guards the private shelf with a PIN (stored only as a salted SHA-256 hash)
/// and optional device biometrics (Face ID / Touch ID). Nothing leaves the
/// device.
class PrivacyService {
  PrivacyService(this._prefs);

  static const String _kPinHash = 'private_pin_hash';
  static const String _kPinSalt = 'private_pin_salt';

  final SharedPreferences _prefs;
  final LocalAuthentication _auth = LocalAuthentication();

  static Future<PrivacyService> load() async {
    final prefs = await SharedPreferences.getInstance();
    return PrivacyService(prefs);
  }

  bool get hasPin => _prefs.getString(_kPinHash) != null;

  String _hash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  String _randomSalt() {
    final rng = Random.secure();
    return base64Url.encode(List<int>.generate(16, (_) => rng.nextInt(256)));
  }

  Future<void> setPin(String pin) async {
    final salt = _randomSalt();
    await _prefs.setString(_kPinSalt, salt);
    await _prefs.setString(_kPinHash, _hash(pin, salt));
  }

  bool verifyPin(String pin) {
    final salt = _prefs.getString(_kPinSalt);
    final hash = _prefs.getString(_kPinHash);
    if (salt == null || hash == null) return false;
    return _hash(pin, salt) == hash;
  }

  /// Escape hatch for a forgotten PIN: wipes the PIN and the entire private
  /// shelf. Irreversible — afterwards the user sets a fresh PIN on an empty
  /// private space.
  Future<void> resetPrivateSpace() async {
    await _prefs.remove(_kPinHash);
    await _prefs.remove(_kPinSalt);
    await _prefs.remove(SitesRepository.privateKey);
  }

  /// Whether the device can prompt for biometrics.
  Future<bool> canUseBiometrics() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  /// Prompts for Face ID / Touch ID. Returns true on success.
  Future<bool> authenticateBiometric() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock your private shelf',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
