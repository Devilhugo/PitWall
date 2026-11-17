import '../../core/cache/local_cache.dart';
import 'race_models.dart';

/// Accès au calendrier et aux résultats, entièrement depuis la base locale :
/// ces écrans fonctionnent donc hors connexion. Les données sont tenues à jour par SyncService.
///
/// Les "jointures" se font par index (Map id -> ligne) : O(n + m) au lieu de O(n × m)
/// avec des boucles imbriquées, ce qui reste rapide même sur un téléphone d'entrée de gamme.
class RacesRepository {
  RacesRepository(this._cache);

  final LocalCache _cache;

  /// Code du championnat ('f1'/'wec') pour chaque saison.
  Map<int, String> _seriesBySeason() {
    final seriesCodes = {for (final s in _cache.getAll('series')) (s['id'] as int): s['code'] as String};
    return {for (final s in _cache.getAll('seasons')) (s['id'] as int): seriesCodes[s['series_id']] ?? '?'};
  }

  List<RaceView> getCalendar({String? series}) {
    final seriesBySeason = _seriesBySeason();
    final sessionsByRace = <int, List<RaceSession>>{};
    for (final session in _cache.getAll('sessions').map(RaceSession.fromJson)) {
      sessionsByRace.putIfAbsent(session.raceId, () => []).add(session);
    }

    final views = _cache.getAll('races').map(Race.fromJson).map((race) {
      final sessions = sessionsByRace[race.id] ?? []
        ..sort((a, b) => a.startAt.compareTo(b.startAt));
      return RaceView(race: race, series: seriesBySeason[race.seasonId] ?? '?', sessions: sessions);
    }).where((v) => series == null || v.series == series).toList()
      ..sort((a, b) => a.race.startAt.compareTo(b.race.startAt));
    return views;
  }

  /// Prochaine course encore ouverte aux pronostics pour un championnat.
  RaceView? nextOpenRace(String series, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    for (final view in getCalendar(series: series)) {
      if (view.predictionDeadline.isAfter(reference)) return view;
    }
    return null;
  }

  /// Vainqueur de la course (catégorie reine en WEC), ou null si pas encore de résultats.
  ResultView? winner(RaceView view) {
    final race = view.sessions.where((s) => s.isRace).lastOrNull;
    if (race == null) return null;
    final topCategory = view.series == 'wec' ? 'HYPERCAR' : null;
    return getResults(race.id).where((r) => r.isClassified && r.rank == 1 && r.entry.category == topCategory).firstOrNull;
  }

  /// Saison la plus récente présente dans le cache pour un championnat.
  int? latestYear(String series) {
    final seriesId = _cache.getAll('series').where((s) => s['code'] == series).map((s) => s['id']).firstOrNull;
    final years = _cache.getAll('seasons').where((s) => s['series_id'] == seriesId).map((s) => s['year'] as int);
    return years.isEmpty ? null : years.reduce((a, b) => a > b ? a : b);
  }

  /// Voitures engagées sur une saison, éventuellement d'une seule catégorie (formulaire de pronostic).
  List<EntryView> getEntries(int seasonId, {String? category}) {
    final builder = EntryBuilder(_cache);
    return _cache
        .getAll('entries')
        .where((e) => e['season_id'] == seasonId)
        .map(builder.build)
        .where((e) => category == null || e.category == category)
        .toList()
      ..sort((a, b) => (int.tryParse(a.carNumber) ?? 999).compareTo(int.tryParse(b.carNumber) ?? 999));
  }

  List<ResultView> getResults(int sessionId) {
    final entries = _cache.indexById('entries');
    final builder = EntryBuilder(_cache);
    final results = _cache.getAll('results').where((r) => r['session_id'] == sessionId && entries.containsKey(r['entry_id'])).map((r) {
      return ResultView(
        position: r['position'] as int?,
        classPosition: r['class_position'] as int?,
        points: (r['points'] as num?)?.toDouble() ?? 0,
        status: r['status'] as String? ?? '',
        entry: builder.build(entries[r['entry_id']]!),
      );
    }).toList();
    // Par catégorie (Hypercar avant LMGT3), puis par place ; les non-classés en fin de groupe.
    int order(ResultView r) => r.isClassified ? r.rank! : 9000 + (r.position ?? 999);
    results.sort((a, b) {
      final byCategory = (a.entry.category ?? '').compareTo(b.entry.category ?? '');
      return byCategory != 0 ? byCategory : order(a).compareTo(order(b));
    });
    return results;
  }
}

/// Construit des EntryView en réutilisant les index (créés une seule fois par appel).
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
    final driverIds = (entry['driver_ids'] as List?)?.cast<int>() ?? const [];
    final drivers = driverIds.map((id) => _drivers[id]).whereType<Map<String, dynamic>>().toList();
    // F1 : "L. Norris" ; WEC (équipage) : "Buemi / Hartley / Hirakawa"
    final label = drivers.length == 1
        ? '${(drivers.first['first_name'] as String)[0]}. ${drivers.first['last_name']}'
        : drivers.map((d) => d['last_name']).join(' / ');
    return EntryView(
      id: entry['id'] as int,
      carNumber: entry['car_number'] as String,
      drivers: label,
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
