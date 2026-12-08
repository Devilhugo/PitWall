// favorites.dart — pilotes et équipes favoris.
//
// Ils sont enregistrés sur le téléphone (Hive) : disponibles hors connexion, sans compte,
// et jamais envoyés au serveur.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// Un "Notifier" garde un état (ici l'ensemble des favoris) et des méthodes pour le modifier.
/// Chaque fois que `state` change, les widgets qui font ref.watch(favoritesProvider) se redessinent.
class FavoritesNotifier extends Notifier<Set<String>> {
  /// Valeur de départ : les favoris enregistrés sur le téléphone.
  @override
  Set<String> build() => ref.watch(localCacheProvider).favorites;

  /// Ajoute le favori s'il n'y est pas, le retire sinon.
  /// `key` est de la forme "driver:12" ou "team:3".
  Future<void> toggle(String key) async {
    final becomesFavorite = !state.contains(key);

    // 1. Mise à jour immédiate de l'écran (on crée un NOUVEL ensemble pour que Riverpod voie le changement)
    final updated = {...state};
    if (becomesFavorite) {
      updated.add(key);
    } else {
      updated.remove(key);
    }
    state = updated;

    // 2. Enregistrement sur le téléphone
    await ref.read(localCacheProvider).setFavorite(key, favorite: becomesFavorite);
  }
}

final favoritesProvider = NotifierProvider<FavoritesNotifier, Set<String>>(FavoritesNotifier.new);
