import 'package:dio/dio.dart';

import '../../core/cache/local_cache.dart';
import '../../core/network/api_client.dart';
import '../../core/network/token_storage.dart';

/// Pronostic en cours de saisie (format attendu par POST /predictions).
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
  final int p1;
  final int p2;
  final int p3;
  final int? pole;

  /// WEC : vainqueur pronostiqué de la catégorie LMGT3.
  final int? classWinner;

  /// Un seul pronostic en attente par (ligue, course).
  String get queueKey => '${leagueId}_$raceId';

  Map<String, dynamic> toJson() => {
        'leagueId': leagueId,
        'raceId': raceId,
        'p1EntryId': p1,
        'p2EntryId': p2,
        'p3EntryId': p3,
        'poleEntryId': pole,
        'classWinnerEntryId': classWinner,
      };
}

enum SubmitOutcome { sent, queued }

/// Envoi des pronostics avec file d'attente hors ligne.
///
/// Hors connexion, le pronostic est mis en file dans Hive ; il sera envoyé à la prochaine
/// synchronisation. L'API fait un upsert, donc un renvoi en double est sans danger.
class PredictionsRepository {
  PredictionsRepository(this._api, this._cache, this._tokens);

  final ApiClient _api;
  final LocalCache _cache;
  final TokenStorage _tokens;

  Future<SubmitOutcome> submit(PredictionDraft draft) async {
    try {
      await _api.dio.post<dynamic>('/predictions', data: draft.toJson());
      await _cache.removePending(draft.queueKey); // une éventuelle ancienne version en file est obsolète
      return SubmitOutcome.sent;
    } on DioException catch (e) {
      if (!e.isNetworkError) rethrow; // erreur métier (deadline…) : on l'affiche
      await _cache.enqueuePending(draft.queueKey, draft.toJson());
      return SubmitOutcome.queued;
    }
  }

  int get pendingCount => _cache.pending.length;

  /// Pronostic déjà saisi pour pré-remplir le formulaire : d'abord la version en attente
  /// (plus récente que celle du serveur), sinon celle du serveur ; null si aucun ou hors ligne.
  Future<PredictionDraft?> existing(int leagueId, int raceId) async {
    final pending = _cache.pending['${leagueId}_$raceId'];
    if (pending != null) return _fromJson(pending, camelCase: true);
    try {
      final res = await _api.dio.get<List<dynamic>>('/predictions', queryParameters: {'leagueId': leagueId, 'raceId': raceId});
      final rows = res.data ?? const [];
      return rows.isEmpty ? null : _fromJson(rows.first as Map<String, dynamic>, camelCase: false);
    } on DioException {
      return null;
    }
  }

  /// La file d'attente stocke le format envoyé (camelCase), l'API renvoie les colonnes SQL (snake_case).
  PredictionDraft _fromJson(Map<String, dynamic> json, {required bool camelCase}) {
    int? read(String camel, String snake) => json[camelCase ? camel : snake] as int?;
    return PredictionDraft(
      leagueId: read('leagueId', 'league_id')!,
      raceId: read('raceId', 'race_id')!,
      p1: read('p1EntryId', 'p1_entry_id')!,
      p2: read('p2EntryId', 'p2_entry_id')!,
      p3: read('p3EntryId', 'p3_entry_id')!,
      pole: read('poleEntryId', 'pole_entry_id'),
      classWinner: read('classWinnerEntryId', 'class_winner_entry_id'),
    );
  }

  /// Rejoue la file d'attente. S'arrête au premier échec réseau (inutile d'insister) ;
  /// un refus métier (deadline dépassée…) retire définitivement le pronostic de la file.
  Future<({int sent, int rejected})> flushPending() async {
    if (await _tokens.refreshToken == null) return (sent: 0, rejected: 0);
    var sent = 0;
    var rejected = 0;
    for (final item in _cache.pending.entries) {
      try {
        await _api.dio.post<dynamic>('/predictions', data: item.value);
        sent++;
      } on DioException catch (e) {
        if (e.isNetworkError) break;
        rejected++;
      }
      await _cache.removePending(item.key);
    }
    return (sent: sent, rejected: rejected);
  }
}
