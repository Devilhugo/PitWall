import '../../core/network/api_client.dart';
import '../../core/network/cached_api.dart';

class League {
  const League({required this.id, required this.name, required this.code, required this.series, this.memberCount = 1});

  factory League.fromJson(Map<String, dynamic> json) => League(
        id: json['id'] as int,
        name: json['name'] as String,
        code: json['code'] as String,
        series: json['series'] as String,
        memberCount: json['member_count'] as int? ?? 1,
      );

  final int id;
  final String name;
  final String code;
  final String series;
  final int memberCount;
}

class LeagueMemberRank {
  const LeagueMemberRank({required this.rank, required this.username, required this.points, required this.scoredPredictions});

  factory LeagueMemberRank.fromJson(Map<String, dynamic> json) => LeagueMemberRank(
        rank: json['rank'] as int,
        username: json['username'] as String,
        points: json['points'] as int,
        scoredPredictions: json['scored_predictions'] as int,
      );

  final int rank;
  final String username;
  final int points;
  final int scoredPredictions;
}

/// Ligues de pronostics. Lectures mises en cache (consultables hors ligne),
/// écritures (création, adhésion) uniquement en ligne.
class LeaguesRepository {
  LeaguesRepository(this._api, this._cachedApi);

  final ApiClient _api;
  final CachedApi _cachedApi;

  Future<CachedResult<List<League>>> myLeagues() => _cachedApi.get(
        '/leagues',
        parse: (json) => (json as List).cast<Map<String, dynamic>>().map(League.fromJson).toList(),
      );

  Future<CachedResult<List<LeagueMemberRank>>> ranking(int leagueId) => _cachedApi.get(
        '/leagues/$leagueId/ranking',
        parse: (json) => ((json as Map)['ranking'] as List).cast<Map<String, dynamic>>().map(LeagueMemberRank.fromJson).toList(),
      );

  Future<void> create({required String name, required String series}) =>
      _api.dio.post<void>('/leagues', data: {'name': name, 'series': series});

  Future<void> join(String code) => _api.dio.post<void>('/leagues/join', data: {'code': code});
}
