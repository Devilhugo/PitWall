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

final myLeaguesProvider = FutureProvider<CachedResult<List<League>>>((ref) {
  ref.watch(lastSyncProvider);
  return ref.watch(leaguesRepositoryProvider).myLeagues();
});

/// Onglet Pronostics : connexion si nécessaire, puis liste des ligues.
class LeaguesPage extends ConsumerWidget {
  const LeaguesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loggedIn = ref.watch(isLoggedInProvider);
    return loggedIn.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const SizedBox.shrink(),
      data: (isLoggedIn) => isLoggedIn
          ? const _LeaguesList()
          : const ResponsiveBody(maxWidth: 460, child: SingleChildScrollView(padding: EdgeInsets.all(24), child: LoginForm())),
    );
  }
}

class _LeaguesList extends ConsumerWidget {
  const _LeaguesList();

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    await ref.read(authRepositoryProvider).logout();
    ref.invalidate(isLoggedInProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leagues = ref.watch(myLeaguesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mes ligues'), actions: [
        IconButton(tooltip: 'Déconnexion', icon: const Icon(Icons.logout), onPressed: () => _logout(context, ref)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _LeagueActionsSheet()),
        icon: const Icon(Icons.group_add),
        label: const Text('Créer / rejoindre'),
      ),
      body: ResponsiveBody(
        child: RefreshIndicator(
          onRefresh: () => refreshAll(ref),
          child: leagues.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(children: [
              const SizedBox(height: 80),
              EmptyState(icon: Icons.error_outline, message: e is DioException ? e.userMessage : 'Erreur inattendue'),
            ]),
            data: (result) => result.data.isEmpty
                ? ListView(children: const [
                    SizedBox(height: 80),
                    EmptyState(icon: Icons.groups, message: 'Aucune ligue pour l\'instant.\nCréez-en une et partagez son code !'),
                  ])
                : ListView(children: [
                    for (final league in result.data)
                      Card(
                        child: ListTile(
                          leading: SeriesBadge(league.series),
                          title: Text(league.name),
                          subtitle: Text('Code ${league.code} · ${league.memberCount} membre(s)'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LeaguePage(league: league))),
                        ),
                      ),
                  ]),
          ),
        ),
      ),
    );
  }
}

/// Feuille du bas : créer une ligue ou en rejoindre une par code.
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

  /// Code commun aux deux actions : chargement, gestion d'erreur, fermeture, rafraîchissement.
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _loading = true);
    try {
      await action();
      ref.invalidate(myLeaguesProvider);
      if (mounted) Navigator.of(context).pop();
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(leaguesRepositoryProvider);
    return Padding(
      // Remonte la feuille au-dessus du clavier.
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Rejoindre une ligue', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
              decoration: const InputDecoration(labelText: 'Code d\'invitation', border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(onPressed: _loading ? null : () => _run(() => repo.join(_code.text.trim())), child: const Text('Rejoindre')),
        ]),
        const Divider(height: 32),
        Text('Créer une ligue', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nom de la ligue', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        SeriesSelector(value: _series, onChanged: (s) => setState(() => _series = s ?? 'f1')),
        const SizedBox(height: 12),
        FilledButton.tonal(
          onPressed: _loading ? null : () => _run(() => repo.create(name: _name.text.trim(), series: _series)),
          child: const Text('Créer'),
        ),
      ]),
    );
  }
}
