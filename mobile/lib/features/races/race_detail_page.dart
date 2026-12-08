// race_detail_page.dart — le détail d'une course : programme du week-end et résultats de chaque session.
//
//  - RaceDetailPage : page plein écran (téléphone) ;
//  - RaceDetailView : le contenu, aussi affiché à droite du calendrier sur tablette.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'race_models.dart';

class RaceDetailPage extends StatelessWidget {
  const RaceDetailPage({super.key, required this.view});

  final RaceView view;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(view.race.name)),
      body: ResponsiveBody(child: RaceDetailView(view: view)),
    );
  }
}

class RaceDetailView extends ConsumerWidget {
  const RaceDetailView({super.key, required this.view, this.showTitle = false});

  final RaceView view;
  final bool showTitle; // afficher le nom de la course en haut (utile sur tablette, sans barre de titre)

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(lastSyncProvider); // se redessine après chaque synchronisation
    final repo = ref.watch(racesRepositoryProvider);
    final race = view.race;

    return ListView(
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              race.name,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ListTile(
          leading: SeriesBadge(view.series),
          title: Text('Manche ${race.round} · ${race.circuit}, ${race.country}'),
          subtitle: const Text('Horaires affichés dans votre fuseau horaire'),
        ),
        const Divider(),
        for (final session in view.sessions)
          _SessionTile(
            session: session,
            results: repo.getResults(session.id),
            isWec: view.series == 'wec',
          ),
      ],
    );
  }
}

/// Une session : son heure, et ses résultats (dépliables) s'il y en a.
class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.results, required this.isWec});

  final RaceSession session;
  final List<ResultView> results;
  final bool isWec;

  @override
  Widget build(BuildContext context) {
    final title = Text(sessionLabel(session.type), style: const TextStyle(fontWeight: FontWeight.w600));
    final subtitle = Text(formatDateTime(session.startAt));

    // Pas encore de résultats : on affiche le compte à rebours.
    if (results.isEmpty) {
      return ListTile(title: title, subtitle: subtitle, trailing: Text(countdownLabel(session.startAt)));
    }

    // WEC : un sous-titre à chaque changement de catégorie (les résultats sont déjà triés par catégorie).
    final rows = <Widget>[];
    String? currentCategory;
    for (final result in results) {
      if (isWec && result.entry.category != currentCategory) {
        currentCategory = result.entry.category;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(categoryLabel(currentCategory ?? ''), style: Theme.of(context).textTheme.titleSmall),
          ),
        ));
      }
      rows.add(_ResultRow(result: result, showPoints: session.isRace));
    }

    // ExpansionTile = ligne qui se déplie au toucher. La course est dépliée d'office.
    return ExpansionTile(title: title, subtitle: subtitle, initiallyExpanded: session.isRace, children: rows);
  }
}

/// Une ligne de résultat : place, couleur de l'équipe, numéro + pilotes, équipe, points.
class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result, required this.showPoints});

  final ResultView result;
  final bool showPoints;

  @override
  Widget build(BuildContext context) {
    final entry = result.entry;
    final teamText = entry.carModel == null ? entry.team : '${entry.team} · ${entry.carModel}';

    return ListTile(
      dense: true,
      leading: SizedBox(
        width: 64,
        child: Row(
          children: [
            SizedBox(width: 40, child: Text(result.rankLabel, style: const TextStyle(fontWeight: FontWeight.bold))),
            TeamColorBar(entry.teamColor),
          ],
        ),
      ),
      title: Text('#${entry.carNumber} ${entry.drivers}'),
      subtitle: Text(teamText),
      trailing: showPoints ? Text('${formatPoints(result.points)} pts') : null,
    );
  }
}
