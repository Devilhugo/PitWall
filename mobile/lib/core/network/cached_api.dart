import 'package:dio/dio.dart';

import '../cache/local_cache.dart';
import 'api_client.dart';

/// Résultat d'une lecture : la donnée et sa provenance (réseau ou cache).
class CachedResult<T> {
  const CachedResult(this.data, {required this.fromCache});
  final T data;
  final bool fromCache;
}

/// Lecture "réseau d'abord, cache en secours" pour les endpoints non couverts par /sync
/// (classements, ligues…). Chaque réponse réussie est mémorisée ; hors ligne, on renvoie
/// la dernière réponse connue.
class CachedApi {
  CachedApi(this._api, this._cache);

  final ApiClient _api;
  final LocalCache _cache;

  Future<CachedResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic json) parse,
  }) async {
    final key = Uri(path: path, queryParameters: query?.map((k, v) => MapEntry(k, '$v'))).toString();
    try {
      final res = await _api.dio.get<dynamic>(path, queryParameters: query);
      await _cache.putResponse(key, res.data);
      return CachedResult(parse(res.data), fromCache: false);
    } on DioException catch (e) {
      final cached = e.isNetworkError ? _cache.getResponse(key) : null;
      if (cached == null) rethrow;
      return CachedResult(parse(cached), fromCache: true);
    }
  }
}
