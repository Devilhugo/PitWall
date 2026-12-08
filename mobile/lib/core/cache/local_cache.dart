// local_cache.dart — la base de données du téléphone (Hive), pour fonctionner hors connexion.
//
// Hive range les données dans des "boîtes" (box), un peu comme des dictionnaires clé → valeur
// enregistrés sur le disque. Ici, toutes les valeurs sont des textes JSON.
//
// Les boîtes utilisées :
//  - une boîte par table synchronisée avec le serveur (races, sessions, results…) :
//      clé = id de la ligne, valeur = la ligne en JSON ;
//  - 'meta'                : date de la dernière synchronisation ;
//  - 'http_cache'          : dernières réponses de certaines routes (classements, ligues…) ;
//  - 'pending_predictions' : pronostics saisis hors connexion, en attente d'envoi ;
//  - 'favorites'           : pilotes et équipes favoris (restent sur le téléphone, jamais envoyés).

import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

class LocalCache {
  // Constructeur privé : on passe obligatoirement par LocalCache.open().
  LocalCache._();

  /// Tables reçues du serveur par la synchronisation (GET /sync).
  static const collections = [
    'series', 'seasons', 'categories', 'teams', 'drivers', 'entries', 'races', 'sessions', 'results',
  ];
  static const _metaBox = 'meta';
  static const _httpBox = 'http_cache';
  static const _pendingBox = 'pending_predictions';
  static const _favoritesBox = 'favorites';

  /// Ouvre toutes les boîtes. Appelé une fois au démarrage, dans main().
  static Future<LocalCache> open() async {
    await Hive.initFlutter();
    final allBoxes = [...collections, _metaBox, _httpBox, _pendingBox, _favoritesBox];
    for (final name in allBoxes) {
      await Hive.openBox<String>(name);
    }
    return LocalCache._();
  }

  Box<String> _box(String name) => Hive.box<String>(name);

  // ---------------------------------------------------------------------------
  // Tables synchronisées
  // ---------------------------------------------------------------------------

  /// Ajoute ou remplace des lignes (une ligne déjà présente avec le même id est écrasée).
  Future<void> upsertAll(String collection, List<dynamic> rows) {
    final values = <String, String>{};
    for (final row in rows) {
      final id = (row as Map)['id'].toString();
      values[id] = jsonEncode(row);
    }
    return _box(collection).putAll(values);
  }

  /// Vide toutes les tables synchronisées (quand le serveur demande une resynchronisation complète).
  Future<void> clearCollections() async {
    for (final name in collections) {
      await _box(name).clear();
    }
  }

  /// Supprime des lignes par leur id.
  Future<void> deleteIds(String collection, List<dynamic> ids) {
    final keys = ids.map((id) => id.toString());
    return _box(collection).deleteAll(keys);
  }

  /// Toutes les lignes d'une table, sous forme de Map (colonne → valeur).
  List<Map<String, dynamic>> getAll(String collection) {
    final rows = <Map<String, dynamic>>[];
    for (final json in _box(collection).values) {
      rows.add(jsonDecode(json) as Map<String, dynamic>);
    }
    return rows;
  }

  /// Les lignes d'une table rangées par id : { 12: {...}, 15: {...} }.
  /// Pratique pour retrouver vite une ligne (ex. l'équipe d'une voiture) sans parcourir toute la liste.
  Map<int, Map<String, dynamic>> indexById(String collection) {
    final index = <int, Map<String, dynamic>>{};
    for (final row in getAll(collection)) {
      index[row['id'] as int] = row;
    }
    return index;
  }

  /// Vrai si aucune course n'est en cache (première ouverture de l'app).
  bool get isEmpty => _box('races').isEmpty;

  // ---------------------------------------------------------------------------
  // Date de la dernière synchronisation
  // ---------------------------------------------------------------------------

  DateTime? get lastSync {
    final value = _box(_metaBox).get('last_sync');
    if (value == null) return null;
    return DateTime.parse(value);
  }

  /// La date exacte envoyée par le serveur, gardée telle quelle pour la lui renvoyer.
  String? get lastSyncRaw => _box(_metaBox).get('last_sync');

  Future<void> setLastSync(String serverTime) => _box(_metaBox).put('last_sync', serverTime);

  // ---------------------------------------------------------------------------
  // Réponses HTTP mémorisées (pour les afficher hors connexion)
  // ---------------------------------------------------------------------------

  Future<void> putResponse(String key, Object? data) => _box(_httpBox).put(key, jsonEncode(data));

  dynamic getResponse(String key) {
    final value = _box(_httpBox).get(key);
    if (value == null) return null;
    return jsonDecode(value);
  }

  // ---------------------------------------------------------------------------
  // Pronostics en attente d'envoi
  // ---------------------------------------------------------------------------

  /// Met un pronostic en attente. La clé est "ligue_course" : si l'utilisateur modifie
  /// son pronostic hors connexion, la nouvelle version REMPLACE l'ancienne.
  Future<void> enqueuePending(String key, Map<String, dynamic> body) {
    return _box(_pendingBox).put(key, jsonEncode(body));
  }

  /// Tous les pronostics en attente : { "3_42": {...}, ... }
  Map<String, Map<String, dynamic>> get pending {
    final box = _box(_pendingBox);
    final result = <String, Map<String, dynamic>>{};
    for (final key in box.keys) {
      result[key as String] = jsonDecode(box.get(key)!) as Map<String, dynamic>;
    }
    return result;
  }

  Future<void> removePending(String key) => _box(_pendingBox).delete(key);

  // ---------------------------------------------------------------------------
  // Favoris
  // ---------------------------------------------------------------------------

  /// Clés des favoris, de la forme "driver:12" ou "team:3".
  Set<String> get favorites => _box(_favoritesBox).keys.cast<String>().toSet();

  Future<void> setFavorite(String key, {required bool favorite}) {
    if (favorite) {
      return _box(_favoritesBox).put(key, '1');
    }
    return _box(_favoritesBox).delete(key);
  }

  /// Déconnexion : efface les données liées au compte. Les favoris, eux, restent sur le téléphone.
  Future<void> clearUserData() async {
    await _box(_httpBox).clear();
    await _box(_pendingBox).clear();
  }
}
