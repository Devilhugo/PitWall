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

/// Injection de dépendances : chaque service est créé une seule fois et partagé.
/// Les écrans dépendent de ces providers, jamais des implémentations directement,
/// ce qui permet de les remplacer facilement (tests, mocks).

/// Ouvert dans main() avant runApp, puis injecté via overrideWithValue.
final localCacheProvider = Provider<LocalCache>((ref) => throw UnimplementedError('Initialisé dans main()'));

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());
final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(tokenStorageProvider)));
final cachedApiProvider = Provider<CachedApi>((ref) => CachedApi(ref.watch(apiClientProvider), ref.watch(localCacheProvider)));

final racesRepositoryProvider = Provider<RacesRepository>((ref) => RacesRepository(ref.watch(localCacheProvider)));
final paddockRepositoryProvider = Provider<PaddockRepository>(
  (ref) => PaddockRepository(ref.watch(localCacheProvider), ref.watch(racesRepositoryProvider)),
);
final notificationServiceProvider = Provider<NotificationService>((ref) => NotificationService());
final mediaCacheProvider = Provider<MediaCache>((ref) => MediaCache());
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(apiClientProvider), ref.watch(tokenStorageProvider), ref.watch(localCacheProvider)),
);
final leaguesRepositoryProvider = Provider<LeaguesRepository>(
  (ref) => LeaguesRepository(ref.watch(apiClientProvider), ref.watch(cachedApiProvider)),
);
final predictionsRepositoryProvider = Provider<PredictionsRepository>(
  (ref) => PredictionsRepository(ref.watch(apiClientProvider), ref.watch(localCacheProvider), ref.watch(tokenStorageProvider)),
);
final syncServiceProvider = Provider<SyncService>(
  (ref) => SyncService(ref.watch(apiClientProvider), ref.watch(localCacheProvider), ref.watch(predictionsRepositoryProvider)),
);

/// Résultat de la dernière synchronisation (affiché dans le bandeau hors ligne).
/// Les écrans qui lisent le cache le "watch" pour se rafraîchir après chaque synchro.
final lastSyncProvider = StateProvider<SyncResult?>((ref) => null);

/// Vrai si un utilisateur est connecté. Invalidé après login / logout.
final isLoggedInProvider = FutureProvider<bool>((ref) async => await ref.watch(tokenStorageProvider).refreshToken != null);

/// Relance une synchronisation et notifie les écrans. Utilisé par le "tirer pour actualiser".
Future<SyncResult> refreshAll(WidgetRef ref) async {
  final result = await ref.read(syncServiceProvider).run();
  onSynced(ref, result);
  return result;
}

/// À appeler après chaque synchronisation (Splash Screen et "tirer pour actualiser") :
/// rafraîchit les écrans, puis reprogramme les rappels de session à partir du calendrier en cache.
void onSynced(WidgetRef ref, SyncResult result) {
  ref.read(lastSyncProvider.notifier).state = result;
  final calendar = ref.read(racesRepositoryProvider).getCalendar();
  // Sans attendre : un refus de permission ou une erreur de plugin ne doit pas bloquer l'app.
  ref.read(notificationServiceProvider).reschedule(calendar).catchError((Object _) => 0);
}
