// notification_service.dart — rappels 15 minutes avant les sessions importantes.
//
// Économie de batterie : pas de tâche qui tourne en fond, pas de requête réseau.
// Après chaque synchronisation, on confie quelques alarmes au système (Android / iOS),
// qui affichera la notification au bon moment, même si l'app est fermée.
// Mode "inexact" : Android peut regrouper les réveils, ce qui ménage encore la batterie.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../features/races/race_models.dart';
import '../utils/formatters.dart';

/// Un rappel à programmer : la course et la session concernées.
typedef Reminder = ({RaceView race, RaceSession session});

class NotificationService {
  /// Délai entre le rappel et le début de la session.
  static const reminderBefore = Duration(minutes: 15);

  /// On ne programme que les rappels des 7 prochains jours.
  static const horizon = Duration(days: 7);

  /// Sessions qui méritent un rappel (pas les essais libres).
  static const _sessionTypes = {'QUALIFYING', 'HYPERPOLE', 'SPRINT', 'RACE'};

  /// Apparence de la notification sur Android et iOS.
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

  /// Les rappels ne fonctionnent que sur téléphone (pas sur Windows ni sur le web).
  static bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Prépare le plugin (une seule fois).
  Future<void> _init() async {
    if (_ready) return;
    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );
    // Android 13+ : on demande la permission d'afficher des notifications.
    // Le système ne pose la question qu'une fois et retient la réponse.
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  /// Liste des rappels à programmer : sessions importantes dont le rappel tombe dans les 7 prochains jours.
  /// Fonction "pure" (pas de plugin) : on peut la tester facilement.
  static List<Reminder> upcomingReminders(List<RaceView> races, DateTime now) {
    final reminders = <Reminder>[];
    final limit = now.add(horizon);
    for (final race in races) {
      for (final session in race.sessions) {
        if (!_sessionTypes.contains(session.type)) continue;
        final reminderTime = session.startAt.subtract(reminderBefore);
        if (reminderTime.isAfter(now) && reminderTime.isBefore(limit)) {
          reminders.add((race: race, session: session));
        }
      }
    }
    return reminders;
  }

  /// Annule tous les rappels puis programme ceux de la semaine à venir.
  /// Renvoie le nombre de rappels programmés.
  Future<int> reschedule(List<RaceView> races, {DateTime? now}) async {
    if (!isSupported) return 0;
    await _init();
    await _plugin.cancelAll();

    final reminders = upcomingReminders(races, now ?? DateTime.now());
    for (final reminder in reminders) {
      final race = reminder.race;
      final session = reminder.session;
      await _plugin.zonedSchedule(
        id: session.id, // l'id de la session est unique et ne change pas d'une synchro à l'autre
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
