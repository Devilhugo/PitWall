import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/cache/local_cache.dart';
import 'core/providers.dart';
import 'core/theme/app_theme.dart';
import 'features/splash/splash_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // La base locale est ouverte avant le premier écran : elle est donc disponible
  // même si la synchronisation du Splash Screen échoue.
  final cache = await LocalCache.open();
  runApp(ProviderScope(
    overrides: [localCacheProvider.overrideWithValue(cache)],
    child: const PitWallApp(),
  ));
}

class PitWallApp extends StatelessWidget {
  const PitWallApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PitWall',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.system,
        home: const SplashPage(),
      );
}
