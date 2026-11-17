import '../../core/cache/local_cache.dart';
import '../../core/network/api_client.dart';
import '../../core/network/token_storage.dart';

/// Inscription, connexion et déconnexion. Les jetons sont stockés dans le stockage sécurisé.
class AuthRepository {
  AuthRepository(this._api, this._tokens, this._cache);

  final ApiClient _api;
  final TokenStorage _tokens;
  final LocalCache _cache;

  Future<void> login({required String email, required String password}) =>
      _authenticate('/auth/login', {'email': email, 'password': password});

  Future<void> register({required String email, required String username, required String password}) =>
      _authenticate('/auth/register', {'email': email, 'username': username, 'password': password});

  /// Code commun à la connexion et à l'inscription : même réponse { user, accessToken, refreshToken }.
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
      // Révocation côté serveur "au mieux" : la déconnexion locale a lieu même hors ligne.
      try {
        await _api.dio.post<void>('/auth/logout', data: {'refreshToken': refreshToken});
      } catch (_) {}
    }
    await _tokens.clear();
    await _cache.clearUserData();
  }
}
