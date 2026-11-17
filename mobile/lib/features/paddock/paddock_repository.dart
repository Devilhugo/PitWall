import '../../core/cache/local_cache.dart';
import '../races/race_models.dart';
import '../races/races_repository.dart';
import 'paddock_models.dart';

/// Fiches pilotes et équipes de la saison en cours, calculées entièrement depuis le cache local
/// (consultables hors connexion).
///
/// Les points suivent les mêmes règles que le serveur :
///  - un pilote ne marque que sur les manches qu'il a disputées dans la voiture (équipage WEC) ;
///  - un résultat compte pour l'équipe du moment (`team_id` du résultat, sinon celle de l'engagement).
class PaddockRepository {
  PaddockRepository(this._cache, this._races);

  final LocalCache _cache;
  final RacesRepository _races;

  static const _pointsSessions = {'RACE', 'SPRINT'};

  int? _seasonId(String series) {
    final year = _races.latestYear(series);
    final seriesId = _cache.getAll('series').where((s) => s['code'] == series).map((s) => s['id']).firstOrNull;
    return _cache
        .getAll('seasons')
        .where((s) => s['series_id'] == seriesId && s['year'] == year)
        .map((s) => s['id'] as int)
        .firstOrNull;
  }

  /// Calcule pilotes et équipes en un seul passage sur les résultats (O(résultats + engagements)).
  ({List<DriverProfile> drivers, List<TeamProfile> teams}) load(String series) {
    final seasonId = _seasonId(series);
    if (seasonId == null) return (drivers: const [], teams: const []);

    final builder = EntryBuilder(_cache);
    final rawEntries = _cache.getAll('entries').where((e) => e['season_id'] == seasonId).toList();
    final entries = {for (final e in rawEntries) e['id'] as int: builder.build(e)};
    final allDrivers = _cache.indexById('drivers');

    // --- Pilotes et équipages ---
    final drivers = <int, DriverProfile>{};
    final crewRounds = <int, Map<int, List<int>?>>{}; // entry -> pilote -> manches (null = toutes)
    for (final raw in rawEntries) {
      final entryId = raw['id'] as int;
      final crew = _crewOf(raw);
      crewRounds[entryId] = crew;
      for (final driverId in crew.keys) {
        final d = allDrivers[driverId];
        if (d == null) continue;
        final profile = drivers.putIfAbsent(driverId, () => DriverProfile(
              id: driverId,
              firstName: d['first_name'] as String,
              lastName: d['last_name'] as String,
              code: d['code'] as String?,
              nationality: d['nationality'] as String?,
              birthDate: DateTime.tryParse(d['birth_date'] as String? ?? ''),
              series: series,
            ));
        profile.entry = entries[entryId];
        profile.crewMates
          ..clear()
          ..addAll(crew.keys.where((id) => id != driverId).map((id) => allDrivers[id]?['last_name'] as String? ?? '?'));
      }
    }

    // --- Équipes ---
    final teams = <int, TeamProfile>{};
    final allTeams = _cache.indexById('teams');
    TeamProfile? teamOf(int? id) {
      final t = id == null ? null : allTeams[id];
      if (t == null) return null;
      return teams.putIfAbsent(id!, () => TeamProfile(
            id: id,
            name: t['name'] as String,
            color: t['color'] as String? ?? '#888888',
            nationality: t['nationality'] as String?,
            series: series,
          ));
    }

    for (final entry in entries.values) {
      teamOf(entry.teamId)?.cars.add(entry);
    }

    // --- Résultats de la saison ---
    final races = {for (final r in _cache.getAll('races').where((r) => r['season_id'] == seasonId)) r['id'] as int: r};
    final sessions = {
      for (final s in _cache.getAll('sessions').where((s) => races.containsKey(s['race_id']) && _pointsSessions.contains(s['type'])))
        s['id'] as int: s,
    };

    for (final r in _cache.getAll('results')) {
      final session = sessions[r['session_id']];
      final entry = entries[r['entry_id']];
      if (session == null || entry == null) continue;
      final race = races[session['race_id']]!;
      final round = race['round'] as int;
      final isRace = session['type'] == 'RACE';
      final result = ResultView(
        position: r['position'] as int?,
        classPosition: r['class_position'] as int?,
        points: (r['points'] as num?)?.toDouble() ?? 0,
        status: r['status'] as String? ?? '',
        entry: entry,
      );
      final seasonResult = SeasonResult(round: round, raceName: race['name'] as String, result: result);

      for (final MapEntry(key: driverId, value: rounds) in crewRounds[entry.id]!.entries) {
        if (rounds != null && !rounds.contains(round)) continue; // pilote absent sur cette manche
        final driver = drivers[driverId];
        if (driver == null) continue;
        driver.stats.points += result.points;
        if (isRace) {
          driver.stats.addRace(result);
          driver.results.add(seasonResult);
        }
      }

      final team = teamOf(r['team_id'] as int? ?? entry.teamId);
      if (team != null) {
        team.stats.points += result.points;
        if (isRace) team.stats.addRace(result);
      }
    }

    int byPoints(SeasonStats a, SeasonStats b) => b.points.compareTo(a.points);
    final driverList = drivers.values.toList()
      ..sort((a, b) {
        final c = byPoints(a.stats, b.stats);
        return c != 0 ? c : a.lastName.compareTo(b.lastName);
      });
    for (final d in driverList) {
      d.results.sort((a, b) => a.round.compareTo(b.round));
    }
    // Les équipes sans voiture cette saison (ex. ancienne écurie d'un pilote transféré) restent listées si elles ont marqué.
    final teamList = teams.values.toList()
      ..sort((a, b) {
        final c = byPoints(a.stats, b.stats);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    return (drivers: driverList, teams: teamList);
  }

  /// Équipage d'un engagement : pilote -> manches disputées (null = toute la saison).
  Map<int, List<int>?> _crewOf(Map<String, dynamic> entry) {
    final crew = entry['crew'] as List?;
    if (crew != null && crew.isNotEmpty) {
      return {
        for (final member in crew.cast<Map<String, dynamic>>())
          member['driver_id'] as int: (member['rounds'] as List?)?.cast<int>(),
      };
    }
    return {for (final id in (entry['driver_ids'] as List? ?? const []).cast<int>()) id: null};
  }
}
