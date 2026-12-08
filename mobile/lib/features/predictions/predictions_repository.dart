// predictions_repository.dart — envoi des pronostics, avec une file d'attente hors connexion.
//
// Hors connexion, le pronostic est rangé dans Hive ; il sera envoyé à la prochaine synchronisation.
// Le serveur fait un "upsert" (créer ou remplacer) : envoyer deux fois le même pronostic est sans danger.

import 'package:dio/dio.dart';

import '../../core/cache/local_cache.dart';
import '../../core/network/api_client.dart';
import '../../core/network/token_storage.dart';

/// Un pronostic, au format attendu par POST /predictions.
/// Les valeurs sont des id de voitures (engagements).
class PredictionDraft {
  const PredictionDraft({
    required this.leagueId,
    required this.raceId,
    required this.p1,
    required this.p2,
    required this.p3,
    this.pole,
    this.classWinner,
  });

  final int leagueId;
  final int raceId;
  final int p1; // 1er
  final int p2; // 2e
  final int p3; // 3e
  final int? pole; // pole position (facultatif)

  /// WEC : vainqueur de la catégorie LMGT3 (facultatif).
  final int? classWinner;

  /// Clé dans la file d'attente : un seul pronostic en attente par (ligue, course).
  String get queueKey => '${leagueId}_$raceId';

  Map<String, dynamic> toJson() {
    return {
      'leagueId': leagueId,
      'raceId': raceId,
      'p1EntryId': p1,
      'p2EntryId': p2,
      'p3EntryId': p3,
      'poleEntryId': pole,
      'classWinnerEntryId': classWinner,
    };
  }
}

/// sent = envoyé au serveur ; queued = gardé sur le téléphone en attendant le réseau.
enum SubmitOutcome { sent, queued }

class PredictionsRepository {
  PredictionsRepository(this._api, this._cache, this._tokens);

  final ApiClient _api;
  final LocalCache _cache;
  final TokenStorage _tokens;

  /// Envoie un pronostic, ou le met en attente si le serveur est injoignable.
  /// Une erreur du serveur (ex. date limite dépassée) est relancée pour que l'écran l'affiche.
  Future<SubmitOutcome> submit(PredictionDraft draft) async {
    try {
      await _api.dio.post<dynamic>('/predictions', data: draft.toJson());
      // Une ancienne version restée en attente est maintenant périmée.
      await _cache.removePending(draft.queueKey);
      return SubmitOutcome.sent;
    } on DioException catch (e) {
      if (!e.isNetworkError) rethrow;
      await _cache.enqueuePending(draft.queueKey, draft.toJson());
      return SubmitOutcome.queued;
    }
  }

  /// Nombre de pronostics en attente.
  int get pendingCount => _cache.pending.length;

  /// Pronostic déjà saisi, pour pré-remplir le formulaire :
  /// d'abord la version en attente (plus récente), sinon celle du serveur ; null si aucun ou hors ligne.
  Future<PredictionDraft?> existing(int leagueId, int raceId) async {
    final pending = _cache.pending['${leagueId}_$raceId'];
    if (pending != null) {
      return _fromQueueJson(pending);
    }

    try {
      final res = await _api.dio.get<List<dynamic>>(
        '/predictions',
        queryParameters: {'leagueId': leagueId, 'raceId': raceId},
      );
      final rows = res.data ?? const [];
      if (rows.isEmpty) return null;
      return _fromServerJson(rows.first as Map<String, dynamic>);
    } on DioException {
      return null;
    }
  }

  /// La file d'attente garde le format envoyé (noms en camelCase : p1EntryId…).
  PredictionDraft _fromQueueJson(Map<String, dynamic> json) {
    return PredictionDraft(
      leagueId: json['leagueId'] as int,
      raceId: json['raceId'] as int,
      p1: json['p1EntryId'] as int,
      p2: json['p2EntryId'] as int,
      p3: json['p3EntryId'] as int,
      pole: json['poleEntryId'] as int?,
      classWinner: json['classWinnerEntryId'] as int?,
    );
  }

  /// Le serveur renvoie les colonnes SQL (noms en snake_case : p1_entry_id…).
  PredictionDraft _fromServerJson(Map<String, dynamic> json) {
    return PredictionDraft(
      leagueId: json['league_id'] as int,
      raceId: json['race_id'] as int,
      p1: json['p1_entry_id'] as int,
      p2: json['p2_entry_id'] as int,
      p3: json['p3_entry_id'] as int,
      pole: json['pole_entry_id'] as int?,
      classWinner: json['class_winner_entry_id'] as int?,
    );
  }

  /// Envoie les pronostics en attente (appelé par la synchronisation).
  ///  - si le réseau coupe : on s'arrête (inutile d'insister), les suivants restent en attente ;
  ///  - si le serveur refuse (date limite dépassée…) : le pronostic est retiré définitivement.
  Future<({int sent, int rejected})> flushPending() async {
    final refreshToken = await _tokens.refreshToken;
    if (refreshToken == null) {
      return (sent: 0, rejected: 0); // pas connecté : rien à envoyer
    }

    var sent = 0;
    var rejected = 0;
    for (final item in _cache.pending.entries) {
      try {
        await _api.dio.post<dynamic>('/predictions', data: item.value);
        sent++;
      } on DioException catch (e) {
        if (e.isNetworkError) break; // on garde celui-ci et les suivants pour plus tard
        rejected++;
      }
      await _cache.removePending(item.key);
    }
    return (sent: sent, rejected: rejected);
  }
}
