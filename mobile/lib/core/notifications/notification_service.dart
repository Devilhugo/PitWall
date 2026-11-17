import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../features/races/race_models.dart';
import '../utils/formatters.dart';

/// Rappels locaux avant le début des sessions importantes.
///
/// Économie d'énergie : aucune tâche de fond ni requête réseau. Après chaque synchronisation,
/// on (re)programme quelques alarmes auprès du système, qui réveille l'app au bon moment.
/// Mode "inexact" : Android peut regrouper les réveils, ce qui ménage la batterie.
class NotificationService {
  static const reminderBefore = Duration(minutes: 15);
  static const horizon = Duration(days: 7);
  static const _sessionTypes = {'QUALIFYING', 'HYPERPOLE', 'SPRINT', 'RACE'};

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'session_reminders',
      'Débuts de session',
      channelDescription: 'Rappel 15 minutes avant les qualifications et les courses',
      importance: Importance.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Les rappels programmés ne sont gérés que sur mobile.
  static bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> _init() async {
    if (_ready) return;
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );
    // Android 13+ : la permission est demandée une seule fois, le système mémorise la réponse.
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  /// Sessions à rappeler : types importants, rappel dans la fenêtre [now, now + horizon].
  /// Fonction pure, testable sans plugin.
  static List<({RaceView race, RaceSession session})> upcomingReminders(List<RaceView> races, DateTime now) => [
        for (final race in races)
          for (final session in race.sessions)
            if (_sessionTypes.contains(session.type) &&
                session.startAt.subtract(reminderBefore).isAfter(now) &&
                session.startAt.subtract(reminderBefore).isBefore(now.add(horizon)))
              (race: race, session: session),
      ];

  /// Remplace tous les rappels programmés par ceux de la semaine à venir.
  /// @returns nombre de rappels programmés
  Future<int> reschedule(List<RaceView> races, {DateTime? now}) async {
    if (!isSupported) return 0;
    await _init();
    await _plugin.cancelAll();
    final reminders = upcomingReminders(races, now ?? DateTime.now());
    for (final (:race, :session) in reminders) {
      await _plugin.zonedSchedule(
        id: session.id, // id de session : unique et stable d'une synchro à l'autre
        scheduledDate: tz.TZDateTime.from(session.startAt.subtract(reminderBefore), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: '${seriesLabel(race.series)} · ${sessionLabel(session.type)} dans 15 min',
        body: race.race.name,
      );
    }
    return reminders.length;
  }
}
