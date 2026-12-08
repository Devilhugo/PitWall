// main.dart — point de départ de l'application.
//
// Petit rappel Flutter pour lire ce projet :
//  - Tout ce qui s'affiche est un "widget" (un bouton, un texte, une page entière…).
//    Un widget décrit l'écran dans sa méthode build().
//  - StatelessWidget : widget sans état interne (il affiche seulement ce qu'on lui donne).
//  - StatefulWidget  : widget avec un état qui peut changer (ex. l'onglet sélectionné) ;
//    on appelle setState(() { ... }) pour modifier l'état et redessiner.
//
// Et Riverpod (la bibliothèque qui partage les services entre les écrans) :
//  - un "provider" fournit un objet (le cache, le client HTTP, la liste des courses…) ;
//  - ref.watch(provider) : lit la valeur ET redessine le widget quand elle change ;
//  - ref.read(provider)  : lit la valeur une seule fois (dans un clic de bouton par exemple).
//  - ConsumerWidget / ConsumerStatefulWidget : versions des widgets qui ont accès à `ref`.
// Tous les providers "de base" sont déclarés dans core/providers.dart.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/cache/local_cache.dart';
import 'core/providers.dart';
import 'core/theme/app_theme.dart';
import 'features/splash/splash_page.dart';

Future<void> main() async {
  // Obligatoire avant d'utiliser des plugins (stockage, notifications…) avant runApp.
  WidgetsFlutterBinding.ensureInitialized();

  // On ouvre la base locale AVANT le premier écran : ainsi elle est disponible
  // même si la synchronisation avec le serveur échoue (mode hors connexion).
  final cache = await LocalCache.open();

  runApp(
    // ProviderScope rend les providers accessibles dans toute l'application.
    ProviderScope(
      // Le cache vient d'être ouvert : on le "branche" dans son provider.
      overrides: [localCacheProvider.overrideWithValue(cache)],
      child: const PitWallApp(),
    ),
  );
}

/// L'application : titre, thèmes clair/sombre, et premier écran (le Splash Screen).
class PitWallApp extends StatelessWidget {
  const PitWallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PitWall',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system, // suit le réglage clair/sombre du téléphone
      home: const SplashPage(),
    );
  }
}
