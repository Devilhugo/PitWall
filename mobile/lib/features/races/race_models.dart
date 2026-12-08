/// race_models.dart — les "modèles" du calendrier et des résultats.
///
/// Un modèle est une simple classe qui regroupe des données (une course, une session…),
/// construite à partir des lignes JSON du cache local.
library;

/// Une course (un week-end de course), ex. "6 Hours of Imola".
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

  factory Race.fromJson(Map<String, dynamic> json) {
    return Race(
      id: json['id'] as int,
      seasonId: json['season_id'] as int,
      round: json['round'] as int,
      name: json['name'] as String,
      circuit: json['circuit'] as String? ?? '',
      country: json['country'] as String? ?? '',
      // Le serveur donne l'heure UTC : on la convertit dans le fuseau horaire du téléphone.
      startAt: DateTime.parse(json['start_at'] as String).toLocal(),
    );
  }

  final int id;
  final int seasonId;
  final int round; // numéro de manche (1, 2, 3…)
  final String name;
  final String circuit;
  final String country;
  final DateTime startAt; // départ de la course
}

/// Une session du week-end : essais, qualifications, Hyperpole, sprint ou course.
class RaceSession {
  const RaceSession({required this.id, required this.raceId, required this.type, required this.startAt});

  factory RaceSession.fromJson(Map<String, dynamic> json) {
    return RaceSession(
      id: json['id'] as int,
      raceId: json['race_id'] as int,
      type: json['type'] as String,
      startAt: DateTime.parse(json['start_at'] as String).toLocal(),
    );
  }

  final int id;
  final int raceId;
  final String type; // 'PRACTICE', 'QUALIFYING', 'HYPERPOLE', 'SPRINT', 'RACE'…
  final DateTime startAt;

  bool get isRace => type == 'RACE';
}

/// Une course prête à afficher : la course + son championnat + ses sessions (triées par heure).
class RaceView {
  const RaceView({required this.race, required this.series, required this.sessions});

  final Race race;
  final String series; // 'f1' ou 'wec'
  final List<RaceSession> sessions;

  /// Durée estimée de la course : 2 h pour un Grand Prix, sinon le nombre d'heures
  /// écrit dans le nom en WEC ("6 Hours of…", "24 Hours of Le Mans"), 6 h par défaut.
  Duration get raceDuration {
    if (series != 'wec') return const Duration(hours: 2);
    final match = RegExp(r'^(\d+) Hours').firstMatch(race.name);
    final hours = int.tryParse(match?.group(1) ?? '') ?? 6;
    return Duration(hours: hours);
  }

  /// Heure d'arrivée estimée. La course passe dans "Terminées" à ce moment-là (pas à son départ).
  DateTime get estimatedEnd => race.startAt.add(raceDuration);

  /// La course est-elle terminée ? (arrivée estimée atteinte)
  bool isFinished(DateTime now) => !estimatedEnd.isAfter(now);

  /// La course est-elle en cours ? (départ donné, arrivée pas encore atteinte)
  bool isLive(DateTime now) => !race.startAt.isAfter(now) && estimatedEnd.isAfter(now);

  /// Prochaine session pas encore commencée (pour le compte à rebours), ou null.
  RaceSession? nextSession(DateTime now) {
    for (final session in sessions) {
      if (session.startAt.isAfter(now)) return session;
    }
    return null;
  }

  /// Session en cours, ou null. On estime qu'une session dure 1 h, sauf la course.
  /// S'il y en a plusieurs, on prend la dernière commencée.
  RaceSession? liveSession(DateTime now) {
    RaceSession? live;
    for (final session in sessions) {
      final duration = session.isRace ? raceDuration : const Duration(hours: 1);
      final end = session.startAt.add(duration);
      final started = !session.startAt.isAfter(now);
      if (started && end.isAfter(now)) {
        live = session;
      }
    }
    return live;
  }

  /// Date limite des pronostics : début des qualifications (ou de l'Hyperpole), sinon départ de la course.
  /// C'est la même règle que sur le serveur (qui a de toute façon le dernier mot).
  DateTime get predictionDeadline {
    var deadline = race.startAt;
    for (final session in sessions) {
      final isQualifying = session.type == 'QUALIFYING' || session.type == 'HYPERPOLE';
      if (isQualifying && session.startAt.isBefore(deadline)) {
        deadline = session.startAt;
      }
    }
    return deadline;
  }
}

/// Une voiture engagée, prête à afficher.
class EntryView {
  const EntryView({
    required this.id,
    required this.carNumber,
    required this.drivers,
    required this.driverIds,
    required this.teamId,
    required this.team,
    required this.teamColor,
    this.category,
    this.carModel,
    this.imagePath,
    this.imageCredit,
  });

  final int id;
  final String carNumber;
  final String drivers; // texte : "L. Norris" (F1) ou "Buemi / Hartley / Hirakawa" (WEC)
  final List<int> driverIds;
  final int? teamId;
  final String team;
  final String teamColor; // "#RRGGBB"
  final String? category; // 'HYPERCAR' / 'LMGT3' en WEC, null en F1
  final String? carModel;

  /// Photo libre de la voiture (chemin servi par l'API sous /media) et son crédit.
  final String? imagePath;
  final String? imageCredit;

  /// Libellé complet : "#4 L. Norris — McLaren"
  String get label => '#$carNumber $drivers — $team';
}

/// Le résultat d'une voiture dans une session.
class ResultView {
  const ResultView({
    required this.position,
    required this.classPosition,
    required this.points,
    required this.status,
    required this.entry,
  });

  final int? position; // place au général
  final int? classPosition; // place dans la catégorie (WEC)
  final double points;
  final String status; // 'FINISHED', 'RET' (abandon), 'DSQ'…
  final EntryView entry;

  /// La place qu'on affiche : dans la catégorie en WEC, au général en F1.
  int? get rank => entry.category == null ? position : classPosition;

  /// Vrai si la voiture a été classée (arrivée et place connue).
  bool get isClassified => status == 'FINISHED' && rank != null;

  /// Texte de la colonne "place" : "1", "2"… ou "Ab.", "NC"… si non classée.
  String get rankLabel {
    if (isClassified) return '$rank';
    return _statusLabels[status] ?? status;
  }

  static const _statusLabels = {
    'RET': 'Ab.', // abandon
    'DSQ': 'DSQ', // disqualifié
    'NC': 'NC', // non classé
    'DNS': 'NP', // non partant
    'DNQ': 'NQ', // non qualifié
    'EXCLUDED': 'Excl.',
  };
}
