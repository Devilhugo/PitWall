// auth_repository.dart — inscription, connexion et déconnexion.
//
// Après une connexion réussie, les deux jetons renvoyés par le serveur sont rangés
// dans le stockage chiffré (TokenStorage). L'ApiClient les utilise ensuite tout seul.

import '../../core/cache/local_cache.dart';
import '../../core/network/api_client.dart';
import '../../core/network/token_storage.dart';

class AuthRepository {
  AuthRepository(this._api, this._tokens, this._cache);

  final ApiClient _api;
  final TokenStorage _tokens;
  final LocalCache _cache;

  Future<void> login({required String email, required String password}) {
    return _authenticate('/auth/login', {'email': email, 'password': password});
  }

  Future<void> register({required String email, required String username, required String password}) {
    return _authenticate('/auth/register', {'email': email, 'username': username, 'password': password});
  }

  /// Partie commune à la connexion et à l'inscription :
  /// le serveur répond dans les deux cas { user, accessToken, refreshToken }.
  /// En cas d'erreur (mauvais mot de passe…), Dio lève une DioException que l'écran affiche.
  Future<void> _authenticate(String path, Map<String, String> body) async {
    final res = await _api.dio.post<Map<String, dynamic>>(path, data: body);
    await _tokens.save(
      accessToken: res.data!['accessToken'] as String,
      refreshToken: res.data!['refreshToken'] as String,
    );
  }

  Future<void> logout() async {
    final refreshToken = await _tokens.refreshToken;
    if (refreshToken != null) {
      // On prévient le serveur si possible. Hors connexion, tant pis :
      // la déconnexion sur le téléphone a lieu quand même.
      try {
        await _api.dio.post<void>('/auth/logout', data: {'refreshToken': refreshToken});
      } catch (_) {
        // ignoré volontairement
      }
    }
    await _tokens.clear();
    await _cache.clearUserData();
  }
}
