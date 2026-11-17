import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_service.dart';
import '../home/home_shell.dart';

/// Splash Screen : lance la synchronisation du cache local avec le back
/// (exigence du sujet), puis ouvre l'application — en ligne ou hors ligne.
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    // Synchro et durée minimale d'affichage en parallèle : le splash dure
    // max(synchro, 800 ms) et non leur somme.
    final results = await Future.wait<Object?>([
      ref.read(syncServiceProvider).run(),
      Future<void>.delayed(AppConfig.splashMinDuration),
    ]);
    if (!mounted) return;
    onSynced(ref, results.first as SyncResult);
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const HomeShell()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.sports_score, size: 96, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text('PitWall', style: theme.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 32),
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text('Synchronisation des données…', style: theme.textTheme.bodyMedium),
        ]),
      ),
    );
  }
}
