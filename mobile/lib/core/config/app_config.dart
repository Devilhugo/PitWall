// app_config.dart — réglages généraux de l'application.

class AppConfig {
  const AppConfig._(); // pas d'instance : on utilise directement AppConfig.apiBaseUrl, etc.

  /// Adresse de l'API.
  /// Par défaut 10.0.2.2, qui est le "localhost" de l'ordinateur vu depuis l'émulateur Android.
  /// On peut la changer au lancement :
  ///   flutter run --dart-define=API_URL=http://192.168.1.20:3000/api
  static const apiBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:3000/api');

  /// Adresse d'une photo servie par le même serveur.
  /// Exemple : mediaUrl('cars/wec-8.jpg') → http://10.0.2.2:3000/media/cars/wec-8.jpg
  static String mediaUrl(String path) {
    final serverUrl = apiBaseUrl.replaceFirst(RegExp(r'/api/?$'), ''); // on retire le "/api" final
    return '$serverUrl/media/$path';
  }

  /// Temps d'attente maximum d'une requête. Volontairement court : au démarrage, on préfère passer
  /// vite en mode hors connexion plutôt que de faire attendre l'utilisateur sur un réseau faible.
  static const networkTimeout = Duration(seconds: 5);

  /// Temps d'attente de la RÉPONSE de GET /sync.
  /// La première synchro télécharge toute la saison (courses, sessions, résultats…) : sur un émulateur,
  /// le serveur peut mettre plus de 5 s à tout envoyer. La connexion, elle, garde le délai court ci-dessus.
  static const syncReceiveTimeout = Duration(seconds: 60);

  /// Durée minimale d'affichage du Splash Screen (pour éviter un simple "flash" à l'écran).
  static const splashMinDuration = Duration(milliseconds: 800);
}
