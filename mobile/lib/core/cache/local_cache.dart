import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

/// Base de données locale (Hive) servant de cache hors ligne.
///
/// Organisation :
///  - une "box" par collection synchronisée (races, sessions, results…),
///    chaque ligne étant stockée en JSON sous la clé de son id ;
///  - `meta` : date de la dernière synchronisation ;
///  - `http_cache` : réponses complètes d'endpoints (classements, ligues…) ;
///  - `pending_predictions` : file d'attente des pronostics saisis hors ligne ;
///  - `favorites` : pilotes et équipes favoris (propres au téléphone, jamais envoyés au serveur).
class LocalCache {
  LocalCache._();

  static const collections = [
    'series', 'seasons', 'categories', 'teams', 'drivers', 'entries', 'races', 'sessions', 'results',
  ];
  static const _metaBox = 'meta';
  static const _httpBox = 'http_cache';
  static const _pendingBox = 'pending_predictions';
  static const _favoritesBox = 'favorites';

  /// Ouvre toutes les boxes au démarrage (avant le premier écran).
  static Future<LocalCache> open() async {
    await Hive.initFlutter();
    for (final name in [...collections, _metaBox, _httpBox, _pendingBox, _favoritesBox]) {
      await Hive.openBox<String>(name);
    }
    return LocalCache._();
  }

  Box<String> _box(String name) => Hive.box<String>(name);

  // ---------- Collections synchronisées ----------

  /// Insère ou remplace des lignes (opération idempotente).
  Future<void> upsertAll(String collection, List<dynamic> rows) => _box(collection).putAll({
        for (final row in rows) (row as Map)['id'].toString(): jsonEncode(row),
      });

  /// Vide toutes les collections synchronisées (resynchro complète demandée par le serveur).
  Future<void> clearCollections() async {
    for (final name in collections) {
      await _box(name).clear();
    }
  }

  Future<void> deleteIds(String collection, List<dynamic> ids) =>
      _box(collection).deleteAll(ids.map((id) => id.toString()));

  List<Map<String, dynamic>> getAll(String collection) =>
      _box(collection).values.map((v) => jsonDecode(v) as Map<String, dynamic>).toList();

  /// Index id -> ligne, pour faire des "jointures" en O(n) côté mobile.
  Map<int, Map<String, dynamic>> indexById(String collection) => {
        for (final row in getAll(collection)) (row['id'] as int): row,
      };

  bool get isEmpty => _box('races').isEmpty;

  // ---------- Métadonnées de synchronisation ----------

  DateTime? get lastSync {
    final value = _box(_metaBox).get('last_sync');
    return value == null ? null : DateTime.parse(value);
  }

  /// On stocke la chaîne exacte renvoyée par le serveur pour la renvoyer telle quelle.
  String? get lastSyncRaw => _box(_metaBox).get('last_sync');
  Future<void> setLastSync(String serverTime) => _box(_metaBox).put('last_sync', serverTime);

  // ---------- Cache de réponses HTTP ----------

  Future<void> putResponse(String key, Object? data) => _box(_httpBox).put(key, jsonEncode(data));

  dynamic getResponse(String key) {
    final value = _box(_httpBox).get(key);
    return value == null ? null : jsonDecode(value);
  }

  // ---------- File d'attente hors ligne ----------

  /// La clé (ligue + course) fait qu'un nouveau pronostic hors ligne REMPLACE le précédent :
  /// on n'envoie que la dernière version au retour du réseau.
  Future<void> enqueuePending(String key, Map<String, dynamic> body) => _box(_pendingBox).put(key, jsonEncode(body));

  Map<String, Map<String, dynamic>> get pending => {
        for (final key in _box(_pendingBox).keys)
          (key as String): jsonDecode(_box(_pendingBox).get(key)!) as Map<String, dynamic>,
      };

  Future<void> removePending(String key) => _box(_pendingBox).delete(key);

  // ---------- Favoris ----------

  /// Clés de la forme "driver:12" ou "team:3".
  Set<String> get favorites => _box(_favoritesBox).keys.cast<String>().toSet();

  Future<void> setFavorite(String key, {required bool favorite}) =>
      favorite ? _box(_favoritesBox).put(key, '1') : _box(_favoritesBox).delete(key);

  /// Vide les données liées au compte (déconnexion). Les favoris, propres au téléphone, sont conservés.
  Future<void> clearUserData() async {
    await _box(_httpBox).clear();
    await _box(_pendingBox).clear();
  }
}
