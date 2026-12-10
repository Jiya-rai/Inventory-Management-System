import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// App PIN. Only a salted, iterated SHA-256 hash is stored, in Android Keystore-backed storage.
class PinService {
  PinService([FlutterSecureStorage? storage])
      : _s = storage ??
            const FlutterSecureStorage(
                aOptions: AndroidOptions(encryptedSharedPreferences: true));
  final FlutterSecureStorage _s;

  static const _hashKey = 'pin_hash';
  static const _saltKey = 'pin_salt';

  Future<bool> hasPin() async => (await _s.read(key: _hashKey)) != null;

  static String _hash(String pin, String salt) {
    List<int> d = utf8.encode('$salt:$pin');
    for (var i = 0; i < 5000; i++) {
      d = crypto.sha256.convert(d).bytes;
    }
    return base64Encode(d);
  }

  Future<void> setPin(String pin) async {
    final r = Random.secure();
    final salt = base64Encode(List<int>.generate(16, (_) => r.nextInt(256)));
    await _s.write(key: _saltKey, value: salt);
    await _s.write(key: _hashKey, value: _hash(pin, salt));
  }

  Future<bool> verify(String pin) async {
    final salt = await _s.read(key: _saltKey);
    final hash = await _s.read(key: _hashKey);
    if (salt == null || hash == null) return true;
    return _hash(pin, salt) == hash;
  }

  Future<void> clear() async {
    await _s.delete(key: _hashKey);
    await _s.delete(key: _saltKey);
  }
}
