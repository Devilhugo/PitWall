import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'race_models.dart';

/// Page plein écran (téléphone) ; sur tablette, [RaceDetailView] est affichée à côté du calendrier.
class RaceDetailPage extends StatelessWidget {
  const RaceDetailPage({super.key, required this.view});

  final RaceView view;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(view.race.name)),
        body: ResponsiveBody(child: RaceDetailView(view: view)),
      );
}

/// Programme du week-end et résultats de chaque session (depuis le cache local).
class RaceDetailView extends ConsumerWidget {
  const RaceDetailView({super.key, required this.view, this.showTitle = false});

  final RaceView view;
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(lastSyncProvider);
    final repo = ref.watch(racesRepositoryProvider);

    return ListView(children: [
      if (showTitle)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(view.race.name, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
      ListTile(
        leading: SeriesBadge(view.series),
        title: Text('Manche ${view.race.round} · ${view.race.circuit}, ${view.race.country}'),
        subtitle: const Text('Horaires affichés dans votre fuseau horaire'),
      ),
      const Divider(),
      for (final session in view.sessions)
        _SessionTile(session: session, results: repo.getResults(session.id), isWec: view.series == 'wec'),
    ]);
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.results, required this.isWec});

  final RaceSession session;
  final List<ResultView> results;
  final bool isWec;

  @override
  Widget build(BuildContext context) {
    final title = Text(sessionLabel(session.type), style: const TextStyle(fontWeight: FontWeight.w600));
    final subtitle = Text(formatDateTime(session.startAt));
    if (results.isEmpty) return ListTile(title: title, subtitle: subtitle, trailing: Text(countdownLabel(session.startAt)));

    // WEC : un sous-classement par catégorie (Hypercar puis LMGT3), déjà triés par le repository.
    final children = <Widget>[];
    String? currentCategory;
    for (final r in results) {
      if (isWec && r.entry.category != currentCategory) {
        currentCategory = r.entry.category;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(categoryLabel(currentCategory ?? ''), style: Theme.of(context).textTheme.titleSmall),
          ),
        ));
      }
      children.add(_ResultRow(result: r, showPoints: session.isRace));
    }

    return ExpansionTile(title: title, subtitle: subtitle, initiallyExpanded: session.isRace, children: children);
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result, required this.showPoints});

  final ResultView result;
  final bool showPoints;

  @override
  Widget build(BuildContext context) {
    final entry = result.entry;
    return ListTile(
      dense: true,
      leading: SizedBox(
        width: 64,
        child: Row(children: [
          SizedBox(width: 40, child: Text(result.rankLabel, style: const TextStyle(fontWeight: FontWeight.bold))),
          TeamColorBar(entry.teamColor),
        ]),
      ),
      title: Text('#${entry.carNumber} ${entry.drivers}'),
      subtitle: Text(entry.carModel == null ? entry.team : '${entry.team} · ${entry.carModel}'),
      trailing: showPoints ? Text('${formatPoints(result.points)} pts') : null,
    );
  }
}
