// splash_page.dart — l'écran de démarrage.
//
// Il synchronise la base du téléphone avec le serveur, puis ouvre l'application,
// que la synchronisation ait réussi ou non (dans ce cas, on passe en mode hors connexion).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_service.dart';
import '../home/home_shell.dart';

class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    // On attend que le premier écran soit dessiné avant de lancer le travail.
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    // La synchro et l'attente minimale tournent EN MÊME TEMPS :
    // le splash dure le plus long des deux (et pas la somme).
    final syncFuture = ref.read(syncServiceProvider).run();
    final minimumDisplay = Future<void>.delayed(AppConfig.splashMinDuration);
    final SyncResult result = await syncFuture;
    await minimumDisplay;

    if (!mounted) return;
    onSynced(ref, result);

    // pushReplacement : on remplace le splash (le bouton "retour" n'y ramènera pas).
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const HomeShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sports_score, size: 96, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('PitWall', style: theme.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 32),
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text('Synchronisation des données…', style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
