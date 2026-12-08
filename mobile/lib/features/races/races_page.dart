// races_page.dart — l'onglet "Calendrier" : F1 et WEC réunis, selon l'heure réelle du téléphone.
//
//  - « À venir »   : la prochaine session en tête (avec compte à rebours), puis les épreuves dans l'ordre ;
//  - « Terminées » : les épreuves passées, la plus récente d'abord, avec leur vainqueur.
// Une épreuve passe de l'un à l'autre à son ARRIVÉE estimée (pas à son départ) :
// pendant la course, elle reste en tête, marquée « En cours ».
//
// Économie de batterie : pas de minuterie qui tourne en permanence. On programme UN seul réveil
// au prochain changement visible (début de session, fin de course, minute suivante du compte à rebours),
// et l'écran se recalcule aussi quand l'app revient au premier plan.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'race_detail_page.dart';
import 'race_models.dart';

/// Le calendrier lu dans le cache (un par filtre de championnat), recalculé après chaque synchro.
final calendarProvider = Provider.family<List<RaceView>, String?>((ref, series) {
  ref.watch(lastSyncProvider);
  return ref.watch(racesRepositoryProvider).getCalendar(series: series);
});

/// Les deux onglets du calendrier.
enum _Tab { upcoming, past }

/// La session à mettre en avant en haut de « À venir ».
typedef _Highlight = ({RaceView race, RaceSession session, bool live});

class RacesPage extends ConsumerStatefulWidget {
  const RacesPage({super.key});

  @override
  ConsumerState<RacesPage> createState() => _RacesPageState();
}

// "with WidgetsBindingObserver" : permet d'être prévenu quand l'app revient au premier plan.
class _RacesPageState extends ConsumerState<RacesPage> with WidgetsBindingObserver {
  String? _series; // null = tous les championnats
  _Tab _tab = _Tab.upcoming;
  int? _selectedRaceId; // course affichée à droite sur grand écran
  DateTime _now = DateTime.now(); // "l'heure" utilisée pour tout l'affichage
  Timer? _wakeUp; // le prochain réveil programmé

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

  /// Appelé quand l'app passe au premier plan, en arrière-plan, etc.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshClock();
  }

  /// Met à jour l'heure et redessine l'écran.
  void _refreshClock() {
    if (mounted) setState(() => _now = DateTime.now());
  }

  /// Programme UN réveil au prochain moment où l'affichage doit changer.
  void _scheduleWakeUp(List<RaceView> races) {
    // Tous les moments futurs qui changent l'affichage : départs, arrivées, débuts de session.
    final futureEvents = <DateTime>[];
    for (final race in races) {
      final moments = [race.race.startAt, race.estimatedEnd, for (final s in race.sessions) s.startAt];
      for (final moment in moments) {
        if (moment.isAfter(_now)) futureEvents.add(moment);
      }
    }
    if (futureEvents.isEmpty) return;

    // Le plus proche
    var next = futureEvents.first;
    for (final event in futureEvents) {
      if (event.isBefore(next)) next = event;
    }

    // Le compte à rebours change chaque minute le dernier jour, chaque heure avant.
    final untilNext = next.difference(_now);
    final step = untilNext < const Duration(days: 1) ? const Duration(minutes: 1) : const Duration(hours: 1);
    // Si l'évènement arrive avant le prochain "pas", on se réveille juste après lui.
    final delay = untilNext < step ? untilNext + const Duration(seconds: 1) : step;

    _wakeUp?.cancel();
    _wakeUp = Timer(delay, _refreshClock);
  }

  void _changeSeries(String? series) {
    setState(() {
      _series = series;
      _selectedRaceId = null;
    });
  }

  void _changeTab(_Tab tab) {
    setState(() {
      _tab = tab;
      _selectedRaceId = null;
    });
  }

  /// La session en cours s'il y en a une, sinon la prochaine à commencer, toutes épreuves confondues.
  _Highlight? _highlightedSession(List<RaceView> upcoming) {
    for (final race in upcoming) {
      final live = race.liveSession(_now);
      if (live != null) return (race: race, session: live, live: true);
    }

    _Highlight? best;
    for (final race in upcoming) {
      final session = race.nextSession(_now);
      if (session == null) continue;
      if (best == null || session.startAt.isBefore(best.session.startAt)) {
        best = (race: race, session: session, live: false);
      }
    }
    return best;
  }

  /// Message quand la liste est vide.
  String _emptyMessage(List<RaceView> allRaces) {
    if (allRaces.isEmpty) return 'Aucune course en cache.\nTirez vers le bas pour synchroniser.';
    if (_tab == _Tab.upcoming) return 'Saison terminée : aucune épreuve à venir.';
    return 'Aucune épreuve terminée pour l\'instant.';
  }

  @override
  Widget build(BuildContext context) {
    final races = ref.watch(calendarProvider(_series));
    final repo = ref.watch(racesRepositoryProvider);
    _scheduleWakeUp(races);

    // Répartition en "à venir" / "terminées"
    final upcoming = <RaceView>[];
    final past = <RaceView>[];
    for (final race in races) {
      if (race.isFinished(_now)) {
        past.add(race);
      } else {
        upcoming.add(race);
      }
    }
    final pastNewestFirst = past.reversed.toList();

    final shown = _tab == _Tab.upcoming ? upcoming : pastNewestFirst;

    // Course affichée à droite (grand écran) : celle choisie, sinon la première de la liste.
    RaceView? selected;
    for (final race in shown) {
      if (race.race.id == _selectedRaceId) selected = race;
    }
    selected ??= shown.isEmpty ? null : shown.first;

    final highlight = _highlightedSession(upcoming);

    return MasterDetailLayout(
      breakpoint: 760,
      masterWidth: 440,
      detail: selected == null
          ? null
          : RaceDetailView(key: ValueKey(selected.race.id), view: selected, showTitle: true),
      masterBuilder: (context, isWide) {
        final Widget list;
        if (shown.isEmpty) {
          list = ListView(
            children: [
              const SizedBox(height: 80),
              EmptyState(icon: Icons.event_busy, message: _emptyMessage(races)),
            ],
          );
        } else {
          list = ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              if (_tab == _Tab.upcoming && highlight != null) _NextSessionCard(next: highlight, now: _now),
              for (final view in shown)
                RaceCard(
                  view: view,
                  now: _now,
                  winner: _tab == _Tab.past ? repo.winner(view) : null,
                  selected: isWide && view.race.id == selected?.race.id,
                  // Grand écran : toucher = sélectionner. Téléphone : null = ouvrir la page (comportement par défaut).
                  onTap: isWide ? () => setState(() => _selectedRaceId = view.race.id) : null,
                ),
            ],
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  SeriesSelector(value: _series, allowAll: true, onChanged: _changeSeries),
                  SegmentedButton<_Tab>(
                    segments: [
                      ButtonSegment(value: _Tab.upcoming, label: Text('À venir (${upcoming.length})')),
                      ButtonSegment(value: _Tab.past, label: Text('Terminées (${past.length})')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (selection) => _changeTab(selection.first),
                    showSelectedIcon: false,
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  await refreshAll(ref);
                  _refreshClock();
                },
                child: list,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Carte en haut de « À venir » : la prochaine session (ou celle en cours) avec son compte à rebours.
class _NextSessionCard extends StatelessWidget {
  const _NextSessionCard({required this.next, required this.now});

  final _Highlight next;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textColor = theme.colorScheme.onPrimaryContainer;

    return Card(
      color: theme.colorScheme.primaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SeriesBadge(next.race.series),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    next.live ? 'EN COURS' : 'PROCHAINE SESSION',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: textColor,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${sessionLabel(next.session.type)} · ${next.race.race.name}',
                    style: theme.textTheme.titleMedium?.copyWith(color: textColor, fontWeight: FontWeight.w700),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(formatLongDateTime(next.session.startAt), style: TextStyle(color: textColor)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              next.live ? 'Live' : countdownLabel(next.session.startAt, now: now),
              textAlign: TextAlign.end,
              style: theme.textTheme.titleMedium?.copyWith(color: textColor, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}

/// Une course dans la liste du calendrier.
class RaceCard extends StatelessWidget {
  const RaceCard({super.key, required this.view, required this.now, this.winner, this.selected = false, this.onTap});

  final RaceView view;
  final DateTime now;
  final ResultView? winner; // vainqueur (épreuves terminées uniquement)
  final bool selected;

  /// Action au toucher. Par défaut (null), ouvre la fiche de la course en plein écran.
  final VoidCallback? onTap;

  /// À droite de la carte : "EN COURS", "Terminé", "Résultats à venir", ou le compte à rebours.
  Widget _statusWidget(ColorScheme scheme) {
    if (view.isLive(now)) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(4)),
        child: Text('EN COURS', style: TextStyle(color: scheme.onError, fontWeight: FontWeight.bold, fontSize: 11)),
      );
    }

    final finished = view.isFinished(now);
    final String text;
    if (!finished) {
      text = countdownLabel(view.race.startAt, now: now);
    } else if (winner == null) {
      text = 'Résultats à venir';
    } else {
      text = 'Terminé';
    }
    return Text(
      text,
      style: TextStyle(color: finished ? scheme.outline : scheme.primary, fontWeight: FontWeight.bold),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final race = view.race;
    final winnerEntry = winner?.entry;

    return Card(
      elevation: view.isLive(now) ? 3 : 0, // la course en cours ressort un peu
      child: ListTile(
        selected: selected,
        leading: SeriesBadge(view.series),
        title: Text(race.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        // Le circuit tient sur une ligne (coupé si besoin) pour que la date reste toujours visible.
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Manche ${race.round} · ${race.circuit}, ${race.country}', maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(formatLongDateTime(race.startAt)),
            if (winnerEntry != null)
              Row(
                children: [
                  Icon(Icons.emoji_events, size: 16, color: Colors.amber.shade700),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '#${winnerEntry.carNumber} ${winnerEntry.drivers} — ${winnerEntry.team}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
          ],
        ),
        trailing: _statusWidget(scheme),
        onTap: onTap ?? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RaceDetailPage(view: view))),
      ),
    );
  }
}
