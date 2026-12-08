// api_client.dart — le client HTTP unique de l'application (bibliothèque Dio).
//
// Il s'occupe tout seul de la connexion :
//  1. il ajoute le jeton (access token) à chaque requête ;
//  2. si le serveur répond 401 parce que le jeton a expiré (il ne dure que 15 min),
//     il demande un nouveau jeton avec le refresh token, puis REJOUE la requête.
// Les écrans n'ont donc jamais à se soucier des jetons.

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'token_storage.dart';

class ApiClient {
  ApiClient(this._tokens)
      : dio = Dio(BaseOptions(
          baseUrl: AppConfig.apiBaseUrl,
          connectTimeout: AppConfig.networkTimeout,
          receiveTimeout: AppConfig.networkTimeout,
          contentType: Headers.jsonContentType,
        )) {
    // Un "intercepteur" est appelé avant chaque requête et après chaque erreur.
    dio.interceptors.add(_AuthInterceptor(_tokens, dio));
  }

  final TokenStorage _tokens;

  /// Utilisation : api.dio.get('/races'), api.dio.post('/leagues', data: {...})
  final Dio dio;
}

/// Ajoute le jeton aux requêtes et le renouvelle quand il expire.
///
/// QueuedInterceptor traite les requêtes une par une : si plusieurs requêtes échouent
/// en même temps (jeton expiré), on ne demande pas plusieurs nouveaux jetons en parallèle.
class _AuthInterceptor extends QueuedInterceptor {
  _AuthInterceptor(this._tokens, this._dio);

  final TokenStorage _tokens;
  final Dio _dio;

  // Client séparé, SANS intercepteur, pour appeler /auth/refresh.
  // (Avec l'intercepteur, un refresh refusé déclencherait un autre refresh… à l'infini.)
  late final Dio _refreshDio = Dio(BaseOptions(
    baseUrl: _dio.options.baseUrl,
    connectTimeout: AppConfig.networkTimeout,
    receiveTimeout: AppConfig.networkTimeout,
  ));

  // Marque posée sur une requête déjà rejouée, pour ne pas réessayer en boucle.
  static const _retriedFlag = 'auth_retried';

  /// Avant chaque requête : ajoute `Authorization: Bearer <jeton>` si on est connecté.
  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final token = await _tokens.accessToken;
    if (token != null) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options); // on laisse partir la requête
  }

  /// Après une erreur : si c'est une 401, on renouvelle le jeton et on rejoue la requête.
  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;

    // On ne tente un renouvellement que si :
    //  - le serveur a répondu 401 (non autorisé),
    //  - la requête n'a pas déjà été rejouée,
    //  - ce n'est pas une route /auth/ (login, register… : une 401 y veut dire "mauvais mot de passe").
    final isUnauthorized = err.response?.statusCode == 401;
    final alreadyRetried = options.extra[_retriedFlag] == true;
    final isAuthRoute = options.path.startsWith('/auth/');
    if (!isUnauthorized || alreadyRetried || isAuthRoute) {
      return handler.next(err); // on transmet l'erreur telle quelle
    }

    final refreshToken = await _tokens.refreshToken;
    if (refreshToken == null) {
      return handler.next(err); // pas connecté : rien à renouveler
    }

    // 1. Demande d'une nouvelle paire de jetons
    final String newAccessToken;
    try {
      final res = await _refreshDio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refreshToken': refreshToken},
      );
      newAccessToken = res.data!['accessToken'] as String;
      await _tokens.save(accessToken: newAccessToken, refreshToken: res.data!['refreshToken'] as String);
    } on DioException {
      await _tokens.clear(); // refus du serveur : la session est terminée, on se déconnecte
      return handler.next(err);
    }

    // 2. On rejoue la requête de départ avec le nouveau jeton
    options.extra[_retriedFlag] = true;
    options.headers['Authorization'] = 'Bearer $newAccessToken';
    try {
      final response = await _dio.fetch<dynamic>(options);
      handler.resolve(response); // l'écran reçoit cette réponse comme si de rien n'était
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }
}

/// Méthodes ajoutées aux erreurs Dio pour les interpréter facilement.
/// Exemple : `on DioException catch (e) { if (e.isNetworkError) ... }`
extension DioExceptionX on DioException {
  /// Vrai si le serveur n'a pas pu être joint (pas de réseau, délai dépassé…).
  /// Dans ce cas, l'app utilise les données du cache.
  bool get isNetworkError {
    return type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.sendTimeout ||
        type == DioExceptionType.receiveTimeout ||
        type == DioExceptionType.connectionError;
  }

  /// Message à afficher à l'utilisateur : celui de l'API ({ error: { message } }) si possible.
  String get userMessage {
    if (isNetworkError) return 'Impossible de joindre le serveur';
    final data = response?.data;
    if (data is Map && data['error'] is Map) {
      return data['error']['message'] as String? ?? 'Erreur inconnue';
    }
    return 'Erreur inattendue (${response?.statusCode ?? '?'})';
  }

  /// Code d'erreur de l'API (ex. "DEADLINE_PASSED"), ou null.
  String? get apiErrorCode {
    final data = response?.data;
    if (data is Map && data['error'] is Map) {
      return data['error']['code'] as String?;
    }
    return null;
  }
}
