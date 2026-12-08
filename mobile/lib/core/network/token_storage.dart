// token_storage.dart — garde les jetons de connexion dans le stockage chiffré du téléphone
// (Android Keystore / iOS Keychain). On ne les met jamais dans Hive, qui n'est pas chiffré.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';

  /// Jeton envoyé à chaque requête (null si déconnecté).
  Future<String?> get accessToken => _storage.read(key: _accessKey);

  /// Jeton qui sert à obtenir un nouvel access token (null si déconnecté).
  Future<String?> get refreshToken => _storage.read(key: _refreshKey);

  Future<void> save({required String accessToken, required String refreshToken}) async {
    await _storage.write(key: _accessKey, value: accessToken);
    await _storage.write(key: _refreshKey, value: refreshToken);
  }

  Future<void> clear() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}
