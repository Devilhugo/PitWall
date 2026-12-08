// sync_service.dart — met à jour la base du téléphone avec les données du serveur.
//
// Lancé au démarrage (Splash Screen) et quand l'utilisateur "tire pour actualiser".
//
// Étapes :
//  1. GET /sync?since=<date de la dernière synchro> : le serveur renvoie seulement ce qui a changé ;
//  2. on enregistre les lignes reçues, puis on supprime celles que le serveur a supprimées ;
//  3. on mémorise la date du serveur, qui servira de "since" la prochaine fois ;
//  4. on envoie les pronostics saisis hors connexion.
// Si le réseau ne répond pas, rien n'est modifié : l'app continue avec les données déjà en cache.

import 'package:dio/dio.dart';

import '../cache/local_cache.dart';
import '../network/api_client.dart';
import '../../features/predictions/predictions_repository.dart';

/// synced = tout s'est bien passé ; offline = serveur injoignable ; error = le serveur a répondu une erreur.
enum SyncStatus { synced, offline, error }

/// Bilan d'une synchronisation (affiché par le bandeau "hors connexion").
class SyncResult {
  const SyncResult(this.status, {this.lastSync, this.sentPredictions = 0, this.rejectedPredictions = 0});

  final SyncStatus status;

  /// Date des données en cache (dernière synchro réussie).
  final DateTime? lastSync;

  /// Pronostics en attente envoyés / refusés par le serveur pendant cette synchro.
  final int sentPredictions;
  final int rejectedPredictions;

  bool get isOnline => status == SyncStatus.synced;
}

class SyncService {
  SyncService(this._api, this._cache, this._predictions);

  final ApiClient _api;
  final LocalCache _cache;
  final PredictionsRepository _predictions;

  Future<SyncResult> run() async {
    try {
      // 1. Demande des changements
      final since = _cache.lastSyncRaw;
      final queryParameters = <String, dynamic>{};
      if (since != null) {
        queryParameters['since'] = since;
      }
      final res = await _api.dio.get<Map<String, dynamic>>('/sync', queryParameters: queryParameters);

      // 2 et 3. Enregistrement
      await _apply(res.data!);

      // 4. Envoi des pronostics en attente
      final flush = await _predictions.flushPending();

      return SyncResult(
        SyncStatus.synced,
        lastSync: _cache.lastSync,
        sentPredictions: flush.sent,
        rejectedPredictions: flush.rejected,
      );
    } on DioException catch (e) {
      final status = e.isNetworkError ? SyncStatus.offline : SyncStatus.error;
      return SyncResult(status, lastSync: _cache.lastSync);
    }
  }

  /// Enregistre la réponse de GET /sync dans le cache.
  /// Format reçu : { serverTime, reset, data: { races: [...], ... }, deleted: { races: [id, ...], ... } }
  Future<void> _apply(Map<String, dynamic> body) async {
    final data = body['data'] as Map<String, dynamic>;
    final deleted = body['deleted'] as Map<String, dynamic>;

    // La base du serveur a été réinitialisée : notre cache n'est plus fiable, on repart de zéro.
    if (body['reset'] == true) {
      await _cache.clearCollections();
    }

    // Lignes nouvelles ou modifiées
    for (final collection in LocalCache.collections) {
      final rows = data[collection] as List<dynamic>? ?? const [];
      if (rows.isNotEmpty) {
        await _cache.upsertAll(collection, rows);
      }
    }

    // Lignes supprimées
    for (final entry in deleted.entries) {
      final tableName = entry.key;
      final ids = entry.value as List<dynamic>;
      if (LocalCache.collections.contains(tableName)) {
        await _cache.deleteIds(tableName, ids);
      }
    }

    // Enregistré EN DERNIER : si l'app est fermée au milieu, la même synchro sera simplement refaite.
    await _cache.setLastSync(body['serverTime'] as String);
  }
}
