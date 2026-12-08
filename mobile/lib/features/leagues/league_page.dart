// league_page.dart — le détail d'une ligue : code d'invitation, classement des membres,
// et bouton pour pronostiquer la prochaine course.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/cached_api.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../predictions/prediction_form_page.dart';
import 'leagues_repository.dart';

/// Classement d'une ligue (un provider par id de ligue grâce à .family).
final leagueRankingProvider = FutureProvider.family<CachedResult<List<LeagueMemberRank>>, int>((ref, leagueId) {
  ref.watch(lastSyncProvider); // recharge après chaque synchronisation
  return ref.watch(leaguesRepositoryProvider).ranking(leagueId);
});

class LeaguePage extends ConsumerWidget {
  const LeaguePage({super.key, required this.league});

  final League league;

  Future<void> _copyCode(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: league.code));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Code copié')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranking = ref.watch(leagueRankingProvider(league.id));
    // Prochaine course encore ouverte aux pronostics (null s'il n'y en a pas).
    final nextRace = ref.watch(racesRepositoryProvider).nextOpenRace(league.series);

    // Bouton "Pronostiquer" en bas à droite, seulement s'il y a une course ouverte.
    Widget? predictButton;
    if (nextRace != null) {
      predictButton = FloatingActionButton.extended(
        icon: const Icon(Icons.edit_note),
        label: Text('Pronostiquer : ${nextRace.race.name}'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => PredictionFormPage(league: league, race: nextRace)),
        ),
      );
    }

    // Lignes du classement selon l'état du chargement.
    final List<Widget> rankingRows = ranking.when(
      loading: () => [
        const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
      ],
      error: (error, stack) => [
        const EmptyState(icon: Icons.wifi_off, message: 'Classement indisponible hors connexion.'),
      ],
      data: (result) => [
        if (result.fromCache)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('Dernier classement connu (hors ligne)'),
          ),
        for (final member in result.data)
          ListTile(
            leading: CircleAvatar(child: Text('${member.rank}')),
            title: Text(member.username),
            subtitle: Text('${member.scoredPredictions} course(s) notée(s)'),
            trailing: Text('${member.points} pts', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(league.name)),
      floatingActionButton: predictButton,
      body: ResponsiveBody(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96), // place pour le bouton flottant
          children: [
            ListTile(
              leading: SeriesBadge(league.series),
              title: Text('Code d\'invitation : ${league.code}'),
              subtitle: nextRace == null
                  ? const Text('Aucune course ouverte aux pronostics')
                  : Text('Pronostics ouverts jusqu\'au ${formatDateTime(nextRace.predictionDeadline)}'),
              trailing: IconButton(
                tooltip: 'Copier le code',
                icon: const Icon(Icons.copy),
                onPressed: () => _copyCode(context),
              ),
            ),
            const Divider(),
            ...rankingRows, // "..." insère tous les éléments de la liste ici
          ],
        ),
      ),
    );
  }
}
