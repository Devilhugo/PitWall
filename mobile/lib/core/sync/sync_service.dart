import 'package:dio/dio.dart';

import '../cache/local_cache.dart';
import '../network/api_client.dart';
import '../../features/predictions/predictions_repository.dart';

enum SyncStatus { synced, offline, error }

class SyncResult {
  const SyncResult(this.status, {this.lastSync, this.sentPredictions = 0, this.rejectedPredictions = 0});

  final SyncStatus status;
  final DateTime? lastSync;
  final int sentPredictions;
  final int rejectedPredictions;

  bool get isOnline => status == SyncStatus.synced;
}

/// Synchronisation du cache local avec l'API, lancée au Splash Screen et au "tirer pour actualiser".
///
/// Étapes :
///  1. `GET /sync?since=<dernière synchro>` → uniquement ce qui a changé (synchro incrémentale) ;
///  2. upsert des lignes reçues puis suppression des lignes supprimées côté serveur ;
///  3. mémorisation de serverTime pour la prochaine fois ;
///  4. envoi des pronostics saisis hors connexion.
/// En cas d'échec réseau, rien n'est modifié : l'app continue avec le cache existant.
class SyncService {
  SyncService(this._api, this._cache, this._predictions);

  final ApiClient _api;
  final LocalCache _cache;
  final PredictionsRepository _predictions;

  Future<SyncResult> run() async {
    try {
      final since = _cache.lastSyncRaw;
      final res = await _api.dio.get<Map<String, dynamic>>(
        '/sync',
        queryParameters: {if (since != null) 'since': since},
      );
      await _apply(res.data!);
      final flush = await _predictions.flushPending();
      return SyncResult(SyncStatus.synced, lastSync: _cache.lastSync, sentPredictions: flush.sent, rejectedPredictions: flush.rejected);
    } on DioException catch (e) {
      return SyncResult(e.isNetworkError ? SyncStatus.offline : SyncStatus.error, lastSync: _cache.lastSync);
    }
  }

  Future<void> _apply(Map<String, dynamic> body) async {
    final data = body['data'] as Map<String, dynamic>;
    final deleted = body['deleted'] as Map<String, dynamic>;

    // Base serveur réinitialisée depuis la dernière synchro : le cache n'est plus fiable.
    if (body['reset'] == true) await _cache.clearCollections();

    for (final collection in LocalCache.collections) {
      final rows = data[collection] as List<dynamic>? ?? const [];
      if (rows.isNotEmpty) await _cache.upsertAll(collection, rows);
    }
    for (final entry in deleted.entries) {
      if (LocalCache.collections.contains(entry.key)) await _cache.deleteIds(entry.key, entry.value as List<dynamic>);
    }
    // Enregistré en dernier : si l'app est tuée en cours de route, la synchro sera rejouée.
    await _cache.setLastSync(body['serverTime'] as String);
  }
}
