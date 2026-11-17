import 'package:flutter_test/flutter_test.dart';
import 'package:pitwall/core/notifications/notification_service.dart';
import 'package:pitwall/core/utils/formatters.dart';
import 'package:pitwall/features/races/race_models.dart';

EntryView _entry({String? category}) => EntryView(
      id: 1, carNumber: '8', drivers: 'Buemi / Hartley / Hirakawa', driverIds: const [1, 2, 3],
      teamId: 1, team: 'Toyota Racing', teamColor: '#EB0A1E', category: category,
    );

RaceView _race(DateTime start, List<RaceSession> sessions) => RaceView(
      race: Race(id: 1, seasonId: 1, round: 8, name: '6 Hours of Monza', circuit: 'Monza', country: 'Italie', startAt: start),
      series: 'wec',
      sessions: sessions,
    );

void main() {
  group('ResultView', () {
    test('WEC : la place affichée est celle dans la catégorie', () {
      final r = ResultView(position: 5, classPosition: 1, points: 25, status: 'FINISHED', entry: _entry(category: 'HYPERCAR'));
      expect(r.rank, 1);
      expect(r.rankLabel, '1');
    });

    test('F1 : place au général ; un abandon est libellé', () {
      final r = ResultView(position: 18, classPosition: null, points: 0, status: 'RET', entry: _entry());
      expect(r.rank, 18);
      expect(r.isClassified, isFalse);
      expect(r.rankLabel, 'Ab.');
    });
  });

  test('deadline du pronostic : début de la première séance qualificative', () {
    final race = DateTime.utc(2026, 11, 8, 10);
    final view = _race(race, [
      RaceSession(id: 1, raceId: 1, type: 'QUALIFYING', startAt: DateTime.utc(2026, 11, 7, 14)),
      RaceSession(id: 2, raceId: 1, type: 'HYPERPOLE', startAt: DateTime.utc(2026, 11, 7, 14, 20)),
      RaceSession(id: 3, raceId: 1, type: 'RACE', startAt: race),
    ]);
    expect(view.predictionDeadline, DateTime.utc(2026, 11, 7, 14));
  });

  test('rappels : seulement les sessions importantes de la semaine à venir', () {
    final now = DateTime.utc(2026, 11, 4, 12);
    final view = _race(DateTime.utc(2026, 11, 8, 10), [
      RaceSession(id: 1, raceId: 1, type: 'PRACTICE', startAt: DateTime.utc(2026, 11, 6, 9)), // essais : ignorés
      RaceSession(id: 2, raceId: 1, type: 'HYPERPOLE', startAt: DateTime.utc(2026, 11, 7, 14)),
      RaceSession(id: 3, raceId: 1, type: 'RACE', startAt: DateTime.utc(2026, 11, 8, 10)),
      RaceSession(id: 4, raceId: 1, type: 'RACE', startAt: DateTime.utc(2026, 11, 20, 10)), // hors fenêtre
      RaceSession(id: 5, raceId: 1, type: 'RACE', startAt: DateTime.utc(2026, 11, 4, 12, 10)), // rappel déjà passé
    ]);
    final ids = NotificationService.upcomingReminders([view], now).map((r) => r.session.id);
    expect(ids, [2, 3]);
  });

  group("statut d'une épreuve (calendrier calé sur l'heure réelle)", () {
    final start = DateTime.utc(2026, 11, 8, 10);
    final monza = _race(start, [RaceSession(id: 3, raceId: 1, type: 'RACE', startAt: start)]);

    test("une manche WEC de 6 h reste « en cours » jusqu'à son arrivée", () {
      expect(monza.raceDuration, const Duration(hours: 6));
      expect(monza.isLive(start.add(const Duration(hours: 5))), isTrue);
      expect(monza.isFinished(start.add(const Duration(hours: 5))), isFalse);
      expect(monza.isFinished(start.add(const Duration(hours: 6))), isTrue);
    });

    test('les 24 Heures du Mans durent 24 h', () {
      final lm = RaceView(
        race: Race(id: 2, seasonId: 1, round: 3, name: '24 Hours of Le Mans', circuit: 'La Sarthe', country: 'France', startAt: start),
        series: 'wec',
        sessions: const [],
      );
      expect(lm.raceDuration, const Duration(hours: 24));
    });

    test('compte à rebours lisible', () {
      expect(countdownLabel(start, now: start.subtract(const Duration(days: 2, hours: 5, minutes: 3))), 'dans 2 j 5 h');
      expect(countdownLabel(start, now: start.subtract(const Duration(hours: 3, minutes: 7))), 'dans 3 h 07');
      expect(countdownLabel(start, now: start.subtract(const Duration(minutes: 12))), 'dans 12 min');
      expect(countdownLabel(start, now: start.add(const Duration(minutes: 1))), 'Terminé');
    });
  });
}

