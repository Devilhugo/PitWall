// leagues_repository.dart — les ligues de pronostics : modèles de données et appels à l'API.
//
// Les lectures (mes ligues, classement) passent par CachedApi : elles restent consultables hors connexion.
// Les écritures (créer, rejoindre) nécessitent le réseau.

import '../../core/network/api_client.dart';
import '../../core/network/cached_api.dart';

/// Une ligue, telle que renvoyée par GET /leagues.
class League {
  const League({required this.id, required this.name, required this.code, required this.series, this.memberCount = 1});

  /// Construit une League à partir du JSON du serveur (noms de colonnes en snake_case).
  factory League.fromJson(Map<String, dynamic> json) {
    return League(
      id: json['id'] as int,
      name: json['name'] as String,
      code: json['code'] as String,
      series: json['series'] as String,
      memberCount: json['member_count'] as int? ?? 1,
    );
  }

  final int id;
  final String name;
  final String code; // code d'invitation, ex. "K7MQ2X"
  final String series; // 'f1' ou 'wec'
  final int memberCount;
}

/// Une ligne du classement d'une ligue.
class LeagueMemberRank {
  const LeagueMemberRank({required this.rank, required this.username, required this.points, required this.scoredPredictions});

  factory LeagueMemberRank.fromJson(Map<String, dynamic> json) {
    return LeagueMemberRank(
      rank: json['rank'] as int,
      username: json['username'] as String,
      points: json['points'] as int,
      scoredPredictions: json['scored_predictions'] as int,
    );
  }

  final int rank;
  final String username;
  final int points;
  final int scoredPredictions; // nombre de courses déjà notées
}

class LeaguesRepository {
  LeaguesRepository(this._api, this._cachedApi);

  final ApiClient _api;
  final CachedApi _cachedApi;

  /// Mes ligues.
  Future<CachedResult<List<League>>> myLeagues() {
    return _cachedApi.get(
      '/leagues',
      parse: (json) {
        final rows = (json as List).cast<Map<String, dynamic>>();
        return rows.map(League.fromJson).toList();
      },
    );
  }

  /// Classement des membres d'une ligue.
  Future<CachedResult<List<LeagueMemberRank>>> ranking(int leagueId) {
    return _cachedApi.get(
      '/leagues/$leagueId/ranking',
      parse: (json) {
        // Réponse : { league: {...}, ranking: [...] } — seul "ranking" nous intéresse ici.
        final rows = ((json as Map)['ranking'] as List).cast<Map<String, dynamic>>();
        return rows.map(LeagueMemberRank.fromJson).toList();
      },
    );
  }

  Future<void> create({required String name, required String series}) {
    return _api.dio.post<void>('/leagues', data: {'name': name, 'series': series});
  }

  Future<void> join(String code) {
    return _api.dio.post<void>('/leagues/join', data: {'code': code});
  }
}
