// providers.dart — la "boîte à outils" partagée par tous les écrans.
//
// Chaque service (cache, client HTTP, dépôts de données…) est créé UNE seule fois ici,
// puis récupéré par les écrans avec ref.watch(...) ou ref.read(...).
// Les écrans ne créent jamais eux-mêmes ces objets : on peut donc facilement
// les remplacer par des faux dans les tests.
//
// Qui dépend de qui :
//   TokenStorage ──► ApiClient ──► CachedApi
//   LocalCache ─────────────────┘
//   LocalCache ──► RacesRepository ──► PaddockRepository
//   ApiClient + LocalCache + TokenStorage ──► AuthRepository, PredictionsRepository ──► SyncService

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_repository.dart';
import '../features/leagues/leagues_repository.dart';
import '../features/paddock/paddock_repository.dart';
import '../features/predictions/predictions_repository.dart';
import '../features/races/races_repository.dart';
import 'cache/local_cache.dart';
import 'media/media_cache.dart';
import 'network/api_client.dart';
import 'network/cached_api.dart';
import 'network/token_storage.dart';
import 'notifications/notification_service.dart';
import 'sync/sync_service.dart';

// ---------------------------------------------------------------------------
// Services de base
// ---------------------------------------------------------------------------

/// Base de données locale. Elle est ouverte dans main() puis injectée avec overrideWithValue :
/// si on arrive ici, c'est qu'on a oublié de le faire.
final localCacheProvider = Provider<LocalCache>((ref) {
  throw UnimplementedError('Initialisé dans main()');
});

/// Jetons de connexion (stockage chiffré du téléphone).
final tokenStorageProvider = Provider<TokenStorage>((ref) {
  return TokenStorage();
});

/// Client HTTP vers notre API.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(tokenStorageProvider));
});

/// Lecture "réseau d'abord, cache si hors ligne".
final cachedApiProvider = Provider<CachedApi>((ref) {
  return CachedApi(ref.watch(apiClientProvider), ref.watch(localCacheProvider));
});

/// Rappels avant les sessions.
final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});

/// Photos des voitures gardées sur le téléphone.
final mediaCacheProvider = Provider<MediaCache>((ref) {
  return MediaCache();
});

// ---------------------------------------------------------------------------
// Dépôts de données ("repositories") : une classe par sujet
// ---------------------------------------------------------------------------

final racesRepositoryProvider = Provider<RacesRepository>((ref) {
  return RacesRepository(ref.watch(localCacheProvider));
});

final paddockRepositoryProvider = Provider<PaddockRepository>((ref) {
  return PaddockRepository(ref.watch(localCacheProvider), ref.watch(racesRepositoryProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    ref.watch(apiClientProvider),
    ref.watch(tokenStorageProvider),
    ref.watch(localCacheProvider),
  );
});

final leaguesRepositoryProvider = Provider<LeaguesRepository>((ref) {
  return LeaguesRepository(ref.watch(apiClientProvider), ref.watch(cachedApiProvider));
});

final predictionsRepositoryProvider = Provider<PredictionsRepository>((ref) {
  return PredictionsRepository(
    ref.watch(apiClientProvider),
    ref.watch(localCacheProvider),
    ref.watch(tokenStorageProvider),
  );
});

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    ref.watch(apiClientProvider),
    ref.watch(localCacheProvider),
    ref.watch(predictionsRepositoryProvider),
  );
});

// ---------------------------------------------------------------------------
// États partagés
// ---------------------------------------------------------------------------

/// Résultat de la dernière synchronisation (null tant qu'il n'y en a pas eu).
/// Astuce : les écrans qui lisent le cache font ref.watch(lastSyncProvider).
/// Quand une synchro se termine, cette valeur change, et ces écrans se redessinent
/// automatiquement avec les nouvelles données.
final lastSyncProvider = StateProvider<SyncResult?>((ref) => null);

/// Vrai si un utilisateur est connecté (on a un refresh token).
/// On "l'invalide" après une connexion ou une déconnexion pour qu'il soit recalculé.
final isLoggedInProvider = FutureProvider<bool>((ref) async {
  final refreshToken = await ref.watch(tokenStorageProvider).refreshToken;
  return refreshToken != null;
});

// ---------------------------------------------------------------------------
// Actions
// ---------------------------------------------------------------------------

/// Relance une synchronisation complète (utilisé par le geste "tirer pour actualiser").
Future<SyncResult> refreshAll(WidgetRef ref) async {
  final result = await ref.read(syncServiceProvider).run();
  onSynced(ref, result);
  return result;
}

/// À appeler après CHAQUE synchronisation (Splash Screen et "tirer pour actualiser") :
///  1. prévient les écrans qu'il y a de nouvelles données ;
///  2. reprogramme les rappels de session à partir du calendrier.
void onSynced(WidgetRef ref, SyncResult result) {
  ref.read(lastSyncProvider.notifier).state = result;

  final calendar = ref.read(racesRepositoryProvider).getCalendar();
  // On ne l'attend pas (pas de await) : si l'utilisateur refuse les notifications
  // ou si le plugin plante, l'app ne doit pas être bloquée.
  ref.read(notificationServiceProvider).reschedule(calendar).catchError((Object error) => 0);
}
