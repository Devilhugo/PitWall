// cached_api.dart — lecture "réseau d'abord, cache si hors connexion".
//
// Utilisé pour les routes qui ne passent pas par la synchronisation (classements, ligues…) :
//  - en ligne : on interroge le serveur et on garde une copie de la réponse ;
//  - hors ligne : on renvoie la dernière copie connue (avec fromCache = true pour le signaler).

import 'package:dio/dio.dart';

import '../cache/local_cache.dart';
import 'api_client.dart';

/// Une donnée + d'où elle vient (réseau ou cache).
class CachedResult<T> {
  const CachedResult(this.data, {required this.fromCache});

  final T data;
  final bool fromCache;
}

class CachedApi {
  CachedApi(this._api, this._cache);

  final ApiClient _api;
  final LocalCache _cache;

  /// GET `path` avec des paramètres facultatifs `query`.
  /// `parse` transforme le JSON reçu en objets Dart (ex. une liste de League).
  Future<CachedResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? query,
    required T Function(dynamic json) parse,
  }) async {
    // Clé de cache = chemin + paramètres, ex. "/standings/f1?year=2026&type=drivers"
    final queryAsText = query?.map((key, value) => MapEntry(key, '$value'));
    final cacheKey = Uri(path: path, queryParameters: queryAsText).toString();

    try {
      final res = await _api.dio.get<dynamic>(path, queryParameters: query);
      await _cache.putResponse(cacheKey, res.data);
      return CachedResult(parse(res.data), fromCache: false);
    } on DioException catch (e) {
      // Seulement si le serveur est injoignable : une vraie erreur (403, 404…) doit être affichée.
      if (!e.isNetworkError) rethrow;
      final cached = _cache.getResponse(cacheKey);
      if (cached == null) rethrow; // jamais consulté en ligne : rien à montrer
      return CachedResult(parse(cached), fromCache: true);
    }
  }
}
