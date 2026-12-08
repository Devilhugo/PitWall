// races_repository.dart — calendrier, résultats et voitures, lus UNIQUEMENT dans la base du téléphone.
//
// Ces écrans fonctionnent donc hors connexion ; les données sont tenues à jour par SyncService.
//
// Pour relier les tables entre elles (une voiture → son équipe, ses pilotes…), on construit d'abord
// un index "id → ligne" (voir LocalCache.indexById). Retrouver une ligne dans un index est immédiat,
// alors que la chercher dans une liste obligerait à tout parcourir à chaque fois.

import '../../core/cache/local_cache.dart';
import 'race_models.dart';

class RacesRepository {
  RacesRepository(this._cache);

  final LocalCache _cache;

  /// Pour chaque saison, le code de son championnat : { idSaison: 'f1' | 'wec' }.
  Map<int, String> _seriesBySeason() {
    final seriesCodes = <int, String>{};
    for (final series in _cache.getAll('series')) {
      seriesCodes[series['id'] as int] = series['code'] as String;
    }

    final result = <int, String>{};
    for (final season in _cache.getAll('seasons')) {
      result[season['id'] as int] = seriesCodes[season['series_id']] ?? '?';
    }
    return result;
  }

  /// id du championnat 'f1' ou 'wec' dans le cache (null s'il est absent).
  Object? _seriesId(String series) {
    for (final row in _cache.getAll('series')) {
      if (row['code'] == series) return row['id'];
    }
    return null;
  }

  /// Le calendrier, trié par date. `series` = 'f1', 'wec', ou null pour tout.
  List<RaceView> getCalendar({String? series}) {
    final seriesBySeason = _seriesBySeason();

    // Sessions rangées par course : { idCourse: [sessions…] }
    final sessionsByRace = <int, List<RaceSession>>{};
    for (final json in _cache.getAll('sessions')) {
      final session = RaceSession.fromJson(json);
      sessionsByRace.putIfAbsent(session.raceId, () => []).add(session);
    }

    final views = <RaceView>[];
    for (final json in _cache.getAll('races')) {
      final race = Race.fromJson(json);
      final raceSeries = seriesBySeason[race.seasonId] ?? '?';
      if (series != null && raceSeries != series) continue;

      final sessions = sessionsByRace[race.id] ?? [];
      sessions.sort((a, b) => a.startAt.compareTo(b.startAt));
      views.add(RaceView(race: race, series: raceSeries, sessions: sessions));
    }

    views.sort((a, b) => a.race.startAt.compareTo(b.race.startAt));
    return views;
  }

  /// Prochaine course d'un championnat encore ouverte aux pronostics, ou null.
  RaceView? nextOpenRace(String series, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    for (final view in getCalendar(series: series)) {
      if (view.predictionDeadline.isAfter(reference)) return view;
    }
    return null;
  }

  /// Vainqueur d'une course (dans la catégorie Hypercar en WEC), ou null s'il n'y a pas encore de résultats.
  ResultView? winner(RaceView view) {
    RaceSession? raceSession;
    for (final session in view.sessions) {
      if (session.isRace) raceSession = session; // on garde la dernière session "course"
    }
    if (raceSession == null) return null;

    final topCategory = view.series == 'wec' ? 'HYPERCAR' : null;
    for (final result in getResults(raceSession.id)) {
      if (result.isClassified && result.rank == 1 && result.entry.category == topCategory) {
        return result;
      }
    }
    return null;
  }

  /// Année la plus récente en cache pour un championnat (ex. 2026), ou null.
  int? latestYear(String series) {
    final seriesId = _seriesId(series);
    int? latest;
    for (final season in _cache.getAll('seasons')) {
      if (season['series_id'] != seriesId) continue;
      final year = season['year'] as int;
      if (latest == null || year > latest) latest = year;
    }
    return latest;
  }

  /// Voitures engagées sur une saison, triées par numéro.
  /// `category` : pour ne garder qu'une catégorie (ex. 'HYPERCAR' dans le formulaire de pronostic).
  List<EntryView> getEntries(int seasonId, {String? category}) {
    final builder = EntryBuilder(_cache);
    final entries = <EntryView>[];
    for (final json in _cache.getAll('entries')) {
      if (json['season_id'] != seasonId) continue;
      final entry = builder.build(json);
      if (category != null && entry.category != category) continue;
      entries.add(entry);
    }

    // Tri par numéro de voiture (un numéro non numérique passe à la fin)
    int carNumberValue(EntryView e) => int.tryParse(e.carNumber) ?? 999;
    entries.sort((a, b) => carNumberValue(a).compareTo(carNumberValue(b)));
    return entries;
  }

  /// Résultats d'une session, triés par catégorie (Hypercar avant LMGT3) puis par place.
  /// Les voitures non classées (abandons…) sont à la fin de leur catégorie.
  List<ResultView> getResults(int sessionId) {
    final entries = _cache.indexById('entries');
    final builder = EntryBuilder(_cache);

    final results = <ResultView>[];
    for (final row in _cache.getAll('results')) {
      if (row['session_id'] != sessionId) continue;
      final entry = entries[row['entry_id']];
      if (entry == null) continue; // voiture inconnue du cache : on l'ignore
      results.add(ResultView(
        position: row['position'] as int?,
        classPosition: row['class_position'] as int?,
        points: (row['points'] as num?)?.toDouble() ?? 0,
        status: row['status'] as String? ?? '',
        entry: builder.build(entry),
      ));
    }

    // Ordre dans la catégorie : la place si classé, sinon un grand nombre (donc à la fin).
    int order(ResultView r) {
      if (r.isClassified) return r.rank!;
      return 9000 + (r.position ?? 999);
    }

    results.sort((a, b) {
      final byCategory = (a.entry.category ?? '').compareTo(b.entry.category ?? '');
      if (byCategory != 0) return byCategory;
      return order(a).compareTo(order(b));
    });
    return results;
  }
}

/// Fabrique des EntryView (voitures prêtes à afficher) à partir des lignes "entries" du cache.
/// Les index des équipes, pilotes et catégories sont construits une seule fois, à la création.
class EntryBuilder {
  EntryBuilder(LocalCache cache)
      : _teams = cache.indexById('teams'),
        _drivers = cache.indexById('drivers'),
        _categories = cache.indexById('categories');

  final Map<int, Map<String, dynamic>> _teams;
  final Map<int, Map<String, dynamic>> _drivers;
  final Map<int, Map<String, dynamic>> _categories;

  EntryView build(Map<String, dynamic> entry) {
    final team = _teams[entry['team_id']];
    final driverIds = (entry['driver_ids'] as List?)?.cast<int>() ?? const <int>[];

    // Les pilotes connus de cette voiture
    final drivers = <Map<String, dynamic>>[];
    for (final id in driverIds) {
      final driver = _drivers[id];
      if (driver != null) drivers.add(driver);
    }

    // Texte des pilotes : F1 (un pilote) → "L. Norris" ; WEC (équipage) → "Buemi / Hartley / Hirakawa"
    final String driversLabel;
    if (drivers.length == 1) {
      final firstName = drivers.first['first_name'] as String;
      driversLabel = '${firstName[0]}. ${drivers.first['last_name']}';
    } else {
      driversLabel = drivers.map((d) => d['last_name']).join(' / ');
    }

    return EntryView(
      id: entry['id'] as int,
      carNumber: entry['car_number'] as String,
      drivers: driversLabel,
      driverIds: driverIds,
      teamId: entry['team_id'] as int?,
      team: team?['name'] as String? ?? '?',
      teamColor: team?['color'] as String? ?? '#888888',
      category: _categories[entry['category_id']]?['code'] as String?,
      carModel: entry['car_model'] as String?,
      imagePath: entry['image_path'] as String?,
      imageCredit: entry['image_credit'] as String?,
    );
  }
}
