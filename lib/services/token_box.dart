// lib/services/token_box.dart

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One text, encrypted with a key that stays in Android's Keystore. Holds
/// everything about the logged in account, so that deleting it leaves nothing.
class TokenBox {
  static const _key = 'vani_account';
  static const _storage = FlutterSecureStorage();

  Future<String?> read() => _storage.read(key: _key);
  Future<void> write(String text) => _storage.write(key: _key, value: text);
  Future<void> delete() => _storage.delete(key: _key);
}
