/// Configuration globale de l'application.
class AppConfig {
  const AppConfig._();

  /// URL de l'API. 10.0.2.2 = "localhost" de la machine hôte vu depuis l'émulateur Android.
  /// Surchargeable au lancement : flutter run --dart-define=API_URL=http://192.168.1.20:3000/api
  static const apiBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:3000/api');

  /// Fichiers servis par le même serveur (photos des voitures) : http://hôte:3000/media/…
  static String mediaUrl(String path) => '${apiBaseUrl.replaceFirst(RegExp(r'/api/?$'), '')}/media/$path';

  /// Délai court : au Splash Screen, on préfère basculer vite en mode hors ligne
  /// plutôt que de faire attendre l'utilisateur (et vider la batterie) sur un réseau faible.
  static const networkTimeout = Duration(seconds: 5);

  /// Durée minimale d'affichage du Splash Screen, pour éviter un simple "flash".
  static const splashMinDuration = Duration(milliseconds: 800);
}
