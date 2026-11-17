/// Modèles des fiches pilotes et équipes (calculés depuis le cache local).
library;

import '../races/race_models.dart';

/// Résultat d'un pilote ou d'une voiture sur une manche.
class SeasonResult {
  const SeasonResult({required this.round, required this.raceName, required this.result});

  final int round;
  final String raceName;
  final ResultView result;
}

/// Bilan de saison partagé par les pilotes et les équipes.
class SeasonStats {
  double points = 0;
  int wins = 0;
  int podiums = 0;
  int starts = 0;
  int? bestRank;

  void addRace(ResultView r) {
    starts++;
    if (!r.isClassified) return;
    final rank = r.rank!;
    if (rank == 1) wins++;
    if (rank <= 3) podiums++;
    if (bestRank == null || rank < bestRank!) bestRank = rank;
  }
}

class DriverProfile {
  DriverProfile({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.series,
    this.code,
    this.nationality,
    this.birthDate,
    this.entry,
  });

  final int id;
  final String firstName;
  final String lastName;
  final String series;
  final String? code;
  final String? nationality;
  final DateTime? birthDate;

  /// Voiture du pilote sur la saison (la plus récente s'il en a changé).
  EntryView? entry;

  /// Équipiers dans la même voiture (WEC) — vide en F1.
  final List<String> crewMates = [];
  final SeasonStats stats = SeasonStats();
  final List<SeasonResult> results = [];

  String get fullName => '$firstName $lastName';
  String get favoriteKey => 'driver:$id';

  int? ageAt(DateTime now) {
    final birth = birthDate;
    if (birth == null) return null;
    final hadBirthday = now.month > birth.month || (now.month == birth.month && now.day >= birth.day);
    return now.year - birth.year - (hadBirthday ? 0 : 1);
  }
}

class TeamProfile {
  TeamProfile({required this.id, required this.name, required this.color, required this.series, this.nationality});

  final int id;
  final String name;
  final String color;
  final String series;
  final String? nationality;

  final List<EntryView> cars = [];
  final SeasonStats stats = SeasonStats();

  String get favoriteKey => 'team:$id';

  /// Voiture représentant l'équipe dans les listes : la première qui a une photo.
  EntryView? get showcaseCar => cars.where((c) => c.imagePath != null).firstOrNull ?? cars.firstOrNull;

  /// Catégories des voitures engagées (WEC), ex. "Hypercar".
  Set<String> get categories => {for (final car in cars) if (car.category != null) car.category!};
}
