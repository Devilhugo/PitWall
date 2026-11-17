/// Modèles de données du calendrier et des résultats (construits depuis le cache local).
library;

class Race {
  const Race({
    required this.id,
    required this.seasonId,
    required this.round,
    required this.name,
    required this.circuit,
    required this.country,
    required this.startAt,
  });

  factory Race.fromJson(Map<String, dynamic> json) => Race(
        id: json['id'] as int,
        seasonId: json['season_id'] as int,
        round: json['round'] as int,
        name: json['name'] as String,
        circuit: json['circuit'] as String? ?? '',
        country: json['country'] as String? ?? '',
        // L'API renvoie de l'UTC : on convertit dans le fuseau du téléphone.
        startAt: DateTime.parse(json['start_at'] as String).toLocal(),
      );

  final int id;
  final int seasonId;
  final int round;
  final String name;
  final String circuit;
  final String country;
  final DateTime startAt;
}

class RaceSession {
  const RaceSession(
      {required this.id,
      required this.raceId,
      required this.type,
      required this.startAt});

  factory RaceSession.fromJson(Map<String, dynamic> json) => RaceSession(
        id: json['id'] as int,
        raceId: json['race_id'] as int,
        type: json['type'] as String,
        startAt: DateTime.parse(json['start_at'] as String).toLocal(),
      );

  final int id;
  final int raceId;
  final String type;
  final DateTime startAt;

  bool get isRace => type == 'RACE';
}

/// Une course enrichie de son championnat et de ses sessions, prête à afficher.
class RaceView {
  const RaceView(
      {required this.race, required this.series, required this.sessions});

  final Race race;
  final String series; // 'f1' ou 'wec'
  final List<RaceSession> sessions;

  /// Durée de la course : un Grand Prix dure ~2 h, une manche WEC 6 h (24 h au Mans).
  Duration get raceDuration {
    if (series != 'wec') return const Duration(hours: 2);
    final hours = RegExp(r'^(\d+) Hours').firstMatch(race.name)?.group(1);
    return Duration(hours: int.tryParse(hours ?? '') ?? 6);
  }

  /// Arrivée estimée : la course passe dans "Terminées" à ce moment-là, pas à son départ.
  DateTime get estimatedEnd => race.startAt.add(raceDuration);

  bool isFinished(DateTime now) => !estimatedEnd.isAfter(now);
  bool isLive(DateTime now) => !race.startAt.isAfter(now) && estimatedEnd.isAfter(now);

  /// Prochaine session pas encore commencée (pour le compte à rebours), ou null.
  RaceSession? nextSession(DateTime now) => sessions.where((s) => s.startAt.isAfter(now)).firstOrNull;

  /// Session en cours (estimation : 1 h, sauf la course), ou null.
  RaceSession? liveSession(DateTime now) => sessions.where((s) {
        final end = s.startAt.add(s.isRace ? raceDuration : const Duration(hours: 1));
        return !s.startAt.isAfter(now) && end.isAfter(now);
      }).lastOrNull;

  /// Deadline des pronostics : début des qualifications / Hyperpole, sinon départ de la course.
  /// (Même règle que côté serveur, qui reste l'arbitre final.)
  DateTime get predictionDeadline => sessions
      .where((s) => s.type == 'QUALIFYING' || s.type == 'HYPERPOLE')
      .map((s) => s.startAt)
      .fold(race.startAt, (earliest, d) => d.isBefore(earliest) ? d : earliest);
}

/// Voiture engagée, avec un libellé lisible ("#4 L. Norris — McLaren").
class EntryView {
  const EntryView(
      {required this.id,
      required this.carNumber,
      required this.drivers,
      required this.driverIds,
      required this.teamId,
      required this.team,
      required this.teamColor,
      this.category,
      this.carModel,
      this.imagePath,
      this.imageCredit});

  final int id;
  final String carNumber;
  final String drivers;
  final List<int> driverIds;
  final int? teamId;
  final String team;
  final String teamColor;
  final String? category; // 'HYPERCAR' / 'LMGT3' en WEC, null en F1
  final String? carModel;

  /// Photo libre de la voiture (chemin relatif servi par l'API sous /media) et son crédit.
  final String? imagePath;
  final String? imageCredit;

  String get label => '#$carNumber $drivers — $team';
}

class ResultView {
  const ResultView(
      {required this.position,
      required this.classPosition,
      required this.points,
      required this.status,
      required this.entry});

  final int? position;
  final int? classPosition;
  final double points;
  final String status;
  final EntryView entry;

  /// Place utile à l'affichage : dans la catégorie en WEC, au général en F1.
  int? get rank => entry.category == null ? position : classPosition;

  bool get isClassified => status == 'FINISHED' && rank != null;

  /// "P1", "Abandon", "NC"…
  String get rankLabel => isClassified ? '$rank' : (_statusLabels[status] ?? status);

  static const _statusLabels = {
    'RET': 'Ab.', 'DSQ': 'DSQ', 'NC': 'NC', 'DNS': 'NP', 'DNQ': 'NQ', 'EXCLUDED': 'Excl.',
  };
}
