import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'token_storage.dart';

/// Client HTTP unique de l'application.
/// Ajoute automatiquement le JWT et le renouvelle de façon transparente quand il expire.
class ApiClient {
  ApiClient(this._tokens)
      : dio = Dio(BaseOptions(
          baseUrl: AppConfig.apiBaseUrl,
          connectTimeout: AppConfig.networkTimeout,
          receiveTimeout: AppConfig.networkTimeout,
          contentType: Headers.jsonContentType,
        )) {
    dio.interceptors.add(_AuthInterceptor(_tokens, dio));
  }

  final TokenStorage _tokens;
  final Dio dio;
}

/// Intercepteur JWT.
///
/// - onRequest : ajoute `Authorization: Bearer <accessToken>`.
/// - onError   : sur une 401 (token expiré), appelle /auth/refresh UNE fois,
///               enregistre la nouvelle paire de jetons puis rejoue la requête initiale.
/// QueuedInterceptor garantit que plusieurs requêtes en échec simultané
/// ne déclenchent pas plusieurs rafraîchissements en parallèle.
class _AuthInterceptor extends QueuedInterceptor {
  _AuthInterceptor(this._tokens, this._dio);

  final TokenStorage _tokens;
  final Dio _dio;

  // Client séparé, sans intercepteur, pour éviter une boucle infinie lors du refresh.
  late final Dio _refreshDio = Dio(BaseOptions(
    baseUrl: _dio.options.baseUrl,
    connectTimeout: AppConfig.networkTimeout,
    receiveTimeout: AppConfig.networkTimeout,
  ));

  static const _retriedFlag = 'auth_retried';

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final token = await _tokens.accessToken;
    if (token != null) options.headers['Authorization'] = 'Bearer $token';
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final canRefresh = err.response?.statusCode == 401 &&
        options.extra[_retriedFlag] != true &&
        !options.path.startsWith('/auth/');
    final refreshToken = canRefresh ? await _tokens.refreshToken : null;
    if (refreshToken == null) return handler.next(err);

    // 1. Renouvellement des jetons
    final String newAccessToken;
    try {
      final res = await _refreshDio.post<Map<String, dynamic>>('/auth/refresh', data: {'refreshToken': refreshToken});
      newAccessToken = res.data!['accessToken'] as String;
      await _tokens.save(accessToken: newAccessToken, refreshToken: res.data!['refreshToken'] as String);
    } on DioException {
      await _tokens.clear(); // refresh refusé : la session est terminée
      return handler.next(err);
    }

    // 2. Nouvelle tentative de la requête initiale
    options.extra[_retriedFlag] = true;
    options.headers['Authorization'] = 'Bearer $newAccessToken';
    try {
      handler.resolve(await _dio.fetch(options));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }
}

/// Helpers communs pour interpréter les erreurs réseau.
extension DioExceptionX on DioException {
  /// Vrai si le serveur n'a pas pu être joint (pas de réseau, délai dépassé…) :
  /// dans ce cas on bascule sur le cache local.
  bool get isNetworkError => const {
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.connectionError,
      }.contains(type);

  /// Message lisible renvoyé par l'API ({ error: { message } }), sinon message générique.
  String get userMessage {
    if (isNetworkError) return 'Impossible de joindre le serveur';
    final data = response?.data;
    if (data is Map && data['error'] is Map) return data['error']['message'] as String? ?? 'Erreur inconnue';
    return 'Erreur inattendue (${response?.statusCode ?? '?'})';
  }

  String? get apiErrorCode {
    final data = response?.data;
    return data is Map && data['error'] is Map ? data['error']['code'] as String? : null;
  }
}
