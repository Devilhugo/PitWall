// leagues_page.dart — l'onglet "Pronostics".
//
//  - pas connecté → formulaire de connexion ;
//  - connecté     → liste de mes ligues + bouton pour en créer / rejoindre une.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/cached_api.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../auth/login_form.dart';
import 'league_page.dart';
import 'leagues_repository.dart';

/// Mes ligues. FutureProvider = la valeur arrive plus tard (appel réseau) :
/// on l'affiche avec .when(loading: ..., error: ..., data: ...).
final myLeaguesProvider = FutureProvider<CachedResult<List<League>>>((ref) {
  ref.watch(lastSyncProvider); // recharge après chaque synchronisation
  return ref.watch(leaguesRepositoryProvider).myLeagues();
});

class LeaguesPage extends ConsumerWidget {
  const LeaguesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loggedIn = ref.watch(isLoggedInProvider);
    return loggedIn.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => const SizedBox.shrink(),
      data: (isLoggedIn) {
        if (isLoggedIn) {
          return const _LeaguesList();
        }
        return const ResponsiveBody(
          maxWidth: 460,
          child: SingleChildScrollView(padding: EdgeInsets.all(24), child: LoginForm()),
        );
      },
    );
  }
}

/// Liste de mes ligues (utilisateur connecté).
class _LeaguesList extends ConsumerWidget {
  const _LeaguesList();

  Future<void> _logout(WidgetRef ref) async {
    await ref.read(authRepositoryProvider).logout();
    ref.invalidate(isLoggedInProvider); // l'onglet repasse sur le formulaire de connexion
  }

  void _openLeague(BuildContext context, League league) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LeaguePage(league: league)));
  }

  void _openActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _LeagueActionsSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leagues = ref.watch(myLeaguesProvider);

    // Contenu de la liste selon l'état du chargement.
    // (On renvoie toujours un ListView pour que le geste "tirer pour actualiser" fonctionne.)
    final Widget content = leagues.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) {
        final message = error is DioException ? error.userMessage : 'Erreur inattendue';
        return ListView(
          children: [
            const SizedBox(height: 80),
            EmptyState(icon: Icons.error_outline, message: message),
          ],
        );
      },
      data: (result) {
        if (result.data.isEmpty) {
          return ListView(
            children: const [
              SizedBox(height: 80),
              EmptyState(icon: Icons.groups, message: 'Aucune ligue pour l\'instant.\nCréez-en une et partagez son code !'),
            ],
          );
        }
        return ListView(
          children: [
            for (final league in result.data)
              Card(
                child: ListTile(
                  leading: SeriesBadge(league.series),
                  title: Text(league.name),
                  subtitle: Text('Code ${league.code} · ${league.memberCount} membre(s)'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openLeague(context, league),
                ),
              ),
          ],
        );
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes ligues'),
        actions: [
          IconButton(tooltip: 'Déconnexion', icon: const Icon(Icons.logout), onPressed: () => _logout(ref)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openActions(context),
        icon: const Icon(Icons.group_add),
        label: const Text('Créer / rejoindre'),
      ),
      body: ResponsiveBody(
        child: RefreshIndicator(
          onRefresh: () => refreshAll(ref),
          child: content,
        ),
      ),
    );
  }
}

/// Panneau qui monte du bas de l'écran : rejoindre une ligue par son code, ou en créer une.
class _LeagueActionsSheet extends ConsumerStatefulWidget {
  const _LeagueActionsSheet();

  @override
  ConsumerState<_LeagueActionsSheet> createState() => _LeagueActionsSheetState();
}

class _LeagueActionsSheetState extends ConsumerState<_LeagueActionsSheet> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  String _series = 'f1';
  bool _loading = false;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  /// Partie commune aux deux actions : indicateur de chargement, affichage de l'erreur,
  /// fermeture du panneau et rechargement de la liste en cas de succès.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _loading = true);
    try {
      await action();
      ref.invalidate(myLeaguesProvider);
      if (mounted) Navigator.of(context).pop(); // ferme le panneau
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(leaguesRepositoryProvider);
    final titleStyle = Theme.of(context).textTheme.titleLarge;

    return Padding(
      // Le "+ viewInsets.bottom" fait remonter le panneau au-dessus du clavier.
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // --- Rejoindre ---
          Text('Rejoindre une ligue', style: titleStyle),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  decoration: const InputDecoration(labelText: 'Code d\'invitation', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: _loading ? null : () => _run(() => repo.join(_code.text.trim())),
                child: const Text('Rejoindre'),
              ),
            ],
          ),
          const Divider(height: 32),

          // --- Créer ---
          Text('Créer une ligue', style: titleStyle),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nom de la ligue', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          SeriesSelector(value: _series, onChanged: (s) => setState(() => _series = s ?? 'f1')),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: _loading ? null : () => _run(() => repo.create(name: _name.text.trim(), series: _series)),
            child: const Text('Créer'),
          ),
        ],
      ),
    );
  }
}
