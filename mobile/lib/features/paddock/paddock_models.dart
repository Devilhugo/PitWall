/// paddock_models.dart — modèles des fiches pilotes et équipes (calculées depuis le cache local
/// par PaddockRepository).
library;

import '../races/race_models.dart';

/// Résultat d'un pilote ou d'une voiture à une manche.
class SeasonResult {
  const SeasonResult({required this.round, required this.raceName, required this.result});

  final int round;
  final String raceName;
  final ResultView result;
}

/// Bilan de la saison (même format pour un pilote et pour une équipe).
class SeasonStats {
  double points = 0;
  int wins = 0; // victoires
  int podiums = 0; // top 3
  int starts = 0; // courses disputées
  int? bestRank; // meilleure place

  /// Ajoute une course au bilan.
  void addRace(ResultView result) {
    starts++;
    if (!result.isClassified) return; // abandon, disqualification… : pas de place à compter

    final rank = result.rank!;
    if (rank == 1) wins++;
    if (rank <= 3) podiums++;
    if (bestRank == null || rank < bestRank!) bestRank = rank;
  }
}

/// Fiche d'un pilote.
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
  final String series; // 'f1' ou 'wec'
  final String? code; // ex. "VER"
  final String? nationality;
  final DateTime? birthDate;

  /// Voiture du pilote cette saison (la plus récente s'il en a changé).
  EntryView? entry;

  /// Noms des équipiers dans la même voiture (WEC). Vide en F1.
  final List<String> crewMates = [];

  final SeasonStats stats = SeasonStats();
  final List<SeasonResult> results = [];

  String get fullName => '$firstName $lastName';

  /// Clé utilisée pour les favoris.
  String get favoriteKey => 'driver:$id';

  /// Âge à la date `now` (null si la date de naissance est inconnue).
  int? ageAt(DateTime now) {
    final birth = birthDate;
    if (birth == null) return null;
    final birthdayPassedThisYear = now.month > birth.month || (now.month == birth.month && now.day >= birth.day);
    final age = now.year - birth.year;
    return birthdayPassedThisYear ? age : age - 1;
  }
}

/// Fiche d'une équipe.
class TeamProfile {
  TeamProfile({required this.id, required this.name, required this.color, required this.series, this.nationality});

  final int id;
  final String name;
  final String color;
  final String series;
  final String? nationality;

  /// Voitures engagées cette saison.
  final List<EntryView> cars = [];
  final SeasonStats stats = SeasonStats();

  String get favoriteKey => 'team:$id';

  /// La voiture qui représente l'équipe dans les listes : la première qui a une photo,
  /// sinon la première tout court (null si l'équipe n'a pas de voiture).
  EntryView? get showcaseCar {
    for (final car in cars) {
      if (car.imagePath != null) return car;
    }
    return cars.isEmpty ? null : cars.first;
  }

  /// Catégories des voitures engagées (WEC), ex. {'HYPERCAR'}.
  Set<String> get categories {
    final result = <String>{};
    for (final car in cars) {
      if (car.category != null) result.add(car.category!);
    }
    return result;
  }
}
