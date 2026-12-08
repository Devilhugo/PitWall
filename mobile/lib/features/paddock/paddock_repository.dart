// paddock_repository.dart — calcule les fiches pilotes et équipes de la saison en cours,
// entièrement à partir du cache local (donc consultables hors connexion).
//
// Les points suivent les mêmes règles que le serveur :
//  - un pilote ne marque que sur les manches qu'il a disputées dans la voiture (équipages WEC) ;
//  - un résultat compte pour l'équipe du moment (team_id du résultat, sinon celle de la voiture).
//
// Étapes de load() :
//  1. trouver la saison la plus récente du championnat ;
//  2. créer une fiche par pilote à partir des voitures engagées (et de leurs équipages) ;
//  3. créer une fiche par équipe et y ranger ses voitures ;
//  4. parcourir tous les résultats de course et de sprint pour remplir les bilans ;
//  5. trier par points.

import '../../core/cache/local_cache.dart';
import '../races/race_models.dart';
import '../races/races_repository.dart';
import 'paddock_models.dart';

/// Le résultat de load() : les pilotes et les équipes, triés par points.
typedef Paddock = ({List<DriverProfile> drivers, List<TeamProfile> teams});

class PaddockRepository {
  PaddockRepository(this._cache, this._races);

  final LocalCache _cache;
  final RacesRepository _races;

  /// Sessions qui rapportent des points au championnat.
  static const _pointsSessions = {'RACE', 'SPRINT'};

  /// id de la saison la plus récente d'un championnat, ou null.
  int? _seasonId(String series) {
    final year = _races.latestYear(series);

    Object? seriesId;
    for (final row in _cache.getAll('series')) {
      if (row['code'] == series) {
        seriesId = row['id'];
        break;
      }
    }

    for (final season in _cache.getAll('seasons')) {
      if (season['series_id'] == seriesId && season['year'] == year) {
        return season['id'] as int;
      }
    }
    return null;
  }

  Paddock load(String series) {
    // --- 1. Saison ---
    final seasonId = _seasonId(series);
    if (seasonId == null) {
      return (drivers: const <DriverProfile>[], teams: const <TeamProfile>[]);
    }

    // Voitures de la saison : lignes brutes et versions "prêtes à afficher" (EntryView), par id
    final builder = EntryBuilder(_cache);
    final rawEntries = <Map<String, dynamic>>[];
    final entries = <int, EntryView>{};
    for (final raw in _cache.getAll('entries')) {
      if (raw['season_id'] != seasonId) continue;
      rawEntries.add(raw);
      entries[raw['id'] as int] = builder.build(raw);
    }
    final allDrivers = _cache.indexById('drivers');

    // --- 2. Pilotes et équipages ---
    final drivers = <int, DriverProfile>{}; // id pilote → fiche
    final crewRounds = <int, Map<int, List<int>?>>{}; // id voiture → (id pilote → manches, null = toutes)

    for (final raw in rawEntries) {
      final entryId = raw['id'] as int;
      final crew = _crewOf(raw);
      crewRounds[entryId] = crew;

      for (final driverId in crew.keys) {
        final driverRow = allDrivers[driverId];
        if (driverRow == null) continue;

        // Crée la fiche la première fois qu'on rencontre ce pilote
        final profile = drivers.putIfAbsent(driverId, () {
          return DriverProfile(
            id: driverId,
            firstName: driverRow['first_name'] as String,
            lastName: driverRow['last_name'] as String,
            code: driverRow['code'] as String?,
            nationality: driverRow['nationality'] as String?,
            birthDate: DateTime.tryParse(driverRow['birth_date'] as String? ?? ''),
            series: series,
          );
        });

        // S'il a changé de voiture, c'est la dernière rencontrée qui compte
        profile.entry = entries[entryId];
        profile.crewMates.clear();
        for (final mateId in crew.keys) {
          if (mateId == driverId) continue;
          profile.crewMates.add(allDrivers[mateId]?['last_name'] as String? ?? '?');
        }
      }
    }

    // --- 3. Équipes ---
    final teams = <int, TeamProfile>{}; // id équipe → fiche
    final allTeams = _cache.indexById('teams');

    /// Fiche de l'équipe `id` (créée au premier appel), ou null si l'équipe est inconnue.
    TeamProfile? teamOf(int? id) {
      if (id == null) return null;
      final teamRow = allTeams[id];
      if (teamRow == null) return null;
      return teams.putIfAbsent(id, () {
        return TeamProfile(
          id: id,
          name: teamRow['name'] as String,
          color: teamRow['color'] as String? ?? '#888888',
          nationality: teamRow['nationality'] as String?,
          series: series,
        );
      });
    }

    for (final entry in entries.values) {
      teamOf(entry.teamId)?.cars.add(entry);
    }

    // --- 4. Résultats de la saison ---
    // Courses de la saison (id → ligne) et sessions qui rapportent des points (id → ligne)
    final races = <int, Map<String, dynamic>>{};
    for (final race in _cache.getAll('races')) {
      if (race['season_id'] == seasonId) races[race['id'] as int] = race;
    }
    final sessions = <int, Map<String, dynamic>>{};
    for (final session in _cache.getAll('sessions')) {
      if (races.containsKey(session['race_id']) && _pointsSessions.contains(session['type'])) {
        sessions[session['id'] as int] = session;
      }
    }

    for (final row in _cache.getAll('results')) {
      final session = sessions[row['session_id']];
      final entry = entries[row['entry_id']];
      if (session == null || entry == null) continue; // pas un résultat de cette saison

      final race = races[session['race_id']]!;
      final round = race['round'] as int;
      final isRace = session['type'] == 'RACE';
      final result = ResultView(
        position: row['position'] as int?,
        classPosition: row['class_position'] as int?,
        points: (row['points'] as num?)?.toDouble() ?? 0,
        status: row['status'] as String? ?? '',
        entry: entry,
      );
      final seasonResult = SeasonResult(round: round, raceName: race['name'] as String, result: result);

      // Pour chaque pilote de la voiture présent à cette manche
      final crew = crewRounds[entry.id]!;
      for (final driverId in crew.keys) {
        final rounds = crew[driverId];
        if (rounds != null && !rounds.contains(round)) continue; // absent à cette manche
        final driver = drivers[driverId];
        if (driver == null) continue;

        driver.stats.points += result.points;
        if (isRace) {
          driver.stats.addRace(result);
          driver.results.add(seasonResult);
        }
      }

      // Pour l'équipe du moment
      final teamId = row['team_id'] as int? ?? entry.teamId;
      final team = teamOf(teamId);
      if (team != null) {
        team.stats.points += result.points;
        if (isRace) team.stats.addRace(result);
      }
    }

    // --- 5. Tris ---
    // Pilotes : plus de points d'abord, puis par nom de famille.
    final driverList = drivers.values.toList();
    driverList.sort((a, b) {
      final byPoints = b.stats.points.compareTo(a.stats.points);
      if (byPoints != 0) return byPoints;
      return a.lastName.compareTo(b.lastName);
    });
    for (final driver in driverList) {
      driver.results.sort((a, b) => a.round.compareTo(b.round));
    }

    // Équipes : plus de points d'abord, puis par nom.
    // (Une équipe sans voiture cette saison, ex. l'ancienne écurie d'un pilote transféré,
    // reste dans la liste si elle a marqué des points.)
    final teamList = teams.values.toList();
    teamList.sort((a, b) {
      final byPoints = b.stats.points.compareTo(a.stats.points);
      if (byPoints != 0) return byPoints;
      return a.name.compareTo(b.name);
    });

    return (drivers: driverList, teams: teamList);
  }

  /// Équipage d'une voiture : id pilote → manches disputées (null = toute la saison).
  Map<int, List<int>?> _crewOf(Map<String, dynamic> entry) {
    final crew = entry['crew'] as List?;
    final result = <int, List<int>?>{};

    if (crew != null && crew.isNotEmpty) {
      for (final member in crew.cast<Map<String, dynamic>>()) {
        final rounds = (member['rounds'] as List?)?.cast<int>();
        result[member['driver_id'] as int] = rounds;
      }
      return result;
    }

    // Ancien format sans détail d'équipage : tous les pilotes, toute la saison.
    final driverIds = (entry['driver_ids'] as List? ?? const []).cast<int>();
    for (final id in driverIds) {
      result[id] = null;
    }
    return result;
  }
}
