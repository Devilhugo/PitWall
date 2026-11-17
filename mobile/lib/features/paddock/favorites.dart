import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// Pilotes et équipes favoris, enregistrés sur le téléphone (Hive) : disponibles hors ligne,
/// sans compte, et jamais envoyés au serveur.
class FavoritesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => ref.watch(localCacheProvider).favorites;

  Future<void> toggle(String key) async {
    final favorite = !state.contains(key);
    // Mise à jour immédiate de l'écran, puis écriture sur disque.
    state = favorite ? {...state, key} : ({...state}..remove(key));
    await ref.read(localCacheProvider).setFavorite(key, favorite: favorite);
  }
}

final favoritesProvider = NotifierProvider<FavoritesNotifier, Set<String>>(FavoritesNotifier.new);
