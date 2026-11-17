import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'race_detail_page.dart';
import 'race_models.dart';

/// Calendrier lu depuis le cache local ; recalculé automatiquement après chaque synchro.
final calendarProvider = Provider.family<List<RaceView>, String?>((ref, series) {
  ref.watch(lastSyncProvider);
  return ref.watch(racesRepositoryProvider).getCalendar(series: series);
});

enum _Tab { upcoming, past }

/// Calendrier unifié F1 + WEC, calé sur la date et l'heure réelles du téléphone :
///  - « À venir » : la prochaine session en tête (compte à rebours), puis les épreuves dans l'ordre ;
///  - « Terminées » : les épreuves passées, la plus récente d'abord, avec leur vainqueur.
/// Une épreuve passe de l'un à l'autre à son arrivée estimée (et non à son départ) : pendant la
/// course elle reste en tête, marquée « En cours ».
///
/// Économie d'énergie : pas de minuterie permanente. Un seul réveil est programmé au prochain
/// changement visible (début de session, fin de course, minute suivante du compte à rebours),
/// et l'écran se recalcule aussi quand l'app revient au premier plan.
class RacesPage extends ConsumerStatefulWidget {
  const RacesPage({super.key});

  @override
  ConsumerState<RacesPage> createState() => _RacesPageState();
}

class _RacesPageState extends ConsumerState<RacesPage> with WidgetsBindingObserver {
  String? _series;
  _Tab _tab = _Tab.upcoming;
  int? _selectedRaceId; // course affichée à droite sur grand écran
  DateTime _now = DateTime.now();
  Timer? _wakeUp;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wakeUp?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshClock();
  }

  void _refreshClock() {
    if (mounted) setState(() => _now = DateTime.now());
  }

  /// Programme UN réveil au prochain instant où l'affichage change.
  void _scheduleWakeUp(List<RaceView> races) {
    final events = [
      for (final r in races) ...[r.race.startAt, r.estimatedEnd, for (final s in r.sessions) s.startAt],
    ].where((d) => d.isAfter(_now));
    if (events.isEmpty) return;
    final next = events.reduce((a, b) => a.isBefore(b) ? a : b);
    // Compte à rebours à la minute près le dernier jour, à l'heure près avant.
    final untilNext = next.difference(_now);
    final step = untilNext < const Duration(days: 1) ? const Duration(minutes: 1) : const Duration(hours: 1);
    _wakeUp?.cancel();
    _wakeUp = Timer(untilNext < step ? untilNext + const Duration(seconds: 1) : step, _refreshClock);
  }

  void _changeSeries(String? series) => setState(() {
        _series = series;
        _selectedRaceId = null;
      });

  void _changeTab(_Tab tab) => setState(() {
        _tab = tab;
        _selectedRaceId = null;
      });

  @override
  Widget build(BuildContext context) {
    final races = ref.watch(calendarProvider(_series));
    final repo = ref.watch(racesRepositoryProvider);
    _scheduleWakeUp(races);

    final upcoming = races.where((r) => !r.isFinished(_now)).toList();
    final past = races.where((r) => r.isFinished(_now)).toList().reversed.toList(); // plus récente d'abord
    final shown = _tab == _Tab.upcoming ? upcoming : past;
    final selected = shown.where((r) => r.race.id == _selectedRaceId).firstOrNull ?? shown.firstOrNull;
    final nextSession = _nextSession(upcoming);

    return MasterDetailLayout(
      breakpoint: 760,
      masterWidth: 440,
      detail: selected == null ? null : RaceDetailView(key: ValueKey(selected.race.id), view: selected, showTitle: true),
      masterBuilder: (context, isWide) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: [
            SeriesSelector(value: _series, allowAll: true, onChanged: _changeSeries),
            SegmentedButton<_Tab>(
              segments: [
                ButtonSegment(value: _Tab.upcoming, label: Text('À venir (${upcoming.length})')),
                ButtonSegment(value: _Tab.past, label: Text('Terminées (${past.length})')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => _changeTab(s.first),
              showSelectedIcon: false,
            ),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await refreshAll(ref);
              _refreshClock();
            },
            child: shown.isEmpty
                ? ListView(children: [
                    const SizedBox(height: 80),
                    EmptyState(
                      icon: Icons.event_busy,
                      message: races.isEmpty
                          ? 'Aucune course en cache.\nTirez vers le bas pour synchroniser.'
                          : _tab == _Tab.upcoming
                              ? 'Saison terminée : aucune épreuve à venir.'
                              : 'Aucune épreuve terminée pour l\'instant.',
                    ),
                  ])
                : ListView(padding: const EdgeInsets.only(bottom: 16), children: [
                    if (_tab == _Tab.upcoming && nextSession != null) _NextSessionCard(next: nextSession, now: _now),
                    for (final view in shown)
                      RaceCard(
                        view: view,
                        now: _now,
                        winner: _tab == _Tab.past ? repo.winner(view) : null,
                        selected: isWide && view.race.id == selected?.race.id,
                        onTap: isWide ? () => setState(() => _selectedRaceId = view.race.id) : null,
                      ),
                  ]),
          ),
        ),
      ]),
    );
  }

  /// Session en cours, sinon la prochaine à commencer, toutes épreuves confondues.
  ({RaceView race, RaceSession session, bool live})? _nextSession(List<RaceView> upcoming) {
    for (final race in upcoming) {
      final live = race.liveSession(_now);
      if (live != null) return (race: race, session: live, live: true);
    }
    ({RaceView race, RaceSession session, bool live})? best;
    for (final race in upcoming) {
      final session = race.nextSession(_now);
      if (session != null && (best == null || session.startAt.isBefore(best.session.startAt))) {
        best = (race: race, session: session, live: false);
      }
    }
    return best;
  }
}

/// En tête de « À venir » : la prochaine session (ou celle en cours) avec son compte à rebours.
class _NextSessionCard extends StatelessWidget {
  const _NextSessionCard({required this.next, required this.now});

  final ({RaceView race, RaceSession session, bool live}) next;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.primaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          SeriesBadge(next.race.series),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(next.live ? 'EN COURS' : 'PROCHAINE SESSION',
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onPrimaryContainer, letterSpacing: 1.2, fontWeight: FontWeight.bold)),
              Text('${sessionLabel(next.session.type)} · ${next.race.race.name}',
                  style: theme.textTheme.titleMedium?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              Text(formatLongDateTime(next.session.startAt), style: TextStyle(color: scheme.onPrimaryContainer)),
            ]),
          ),
          const SizedBox(width: 12),
          Text(
            next.live ? 'Live' : countdownLabel(next.session.startAt, now: now),
            textAlign: TextAlign.end,
            style: theme.textTheme.titleMedium?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w800),
          ),
        ]),
      ),
    );
  }
}

class RaceCard extends StatelessWidget {
  const RaceCard({super.key, required this.view, required this.now, this.winner, this.selected = false, this.onTap});

  final RaceView view;
  final DateTime now;
  final ResultView? winner; // épreuves terminées
  final bool selected;

  /// Par défaut (téléphone), ouvre la fiche de la course en plein écran.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final race = view.race;
    final live = view.isLive(now);
    final finished = view.isFinished(now);
    final status = live
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(4)),
            child: Text('EN COURS', style: TextStyle(color: scheme.onError, fontWeight: FontWeight.bold, fontSize: 11)),
          )
        : Text(
            finished ? (winner == null ? 'Résultats à venir' : 'Terminé') : countdownLabel(race.startAt, now: now),
            style: TextStyle(color: finished ? scheme.outline : scheme.primary, fontWeight: FontWeight.bold),
          );

    return Card(
      elevation: live ? 3 : 0,
      child: ListTile(
        selected: selected,
        leading: SeriesBadge(view.series),
        title: Text(race.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        // Circuit sur une ligne (tronqué si besoin) pour que la date reste toujours visible.
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Manche ${race.round} · ${race.circuit}, ${race.country}', maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(formatLongDateTime(race.startAt)),
          if (winner != null)
            Row(children: [
              Icon(Icons.emoji_events, size: 16, color: Colors.amber.shade700),
              const SizedBox(width: 4),
              Expanded(
                child: Text('#${winner!.entry.carNumber} ${winner!.entry.drivers} — ${winner!.entry.team}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
        ]),
        trailing: status,
        onTap: onTap ?? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RaceDetailPage(view: view))),
      ),
    );
  }
}
