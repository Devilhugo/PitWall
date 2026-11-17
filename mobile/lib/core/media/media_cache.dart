import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

/// Cache disque des photos de voitures.
///
/// Une photo est téléchargée une seule fois (à son premier affichage), puis lue depuis le
/// téléphone : elle reste visible hors connexion. Le nom de fichier fourni par l'API change
/// quand la photo change, donc un fichier en cache n'est jamais périmé.
class MediaCache {
  MediaCache({Dio? dio}) : _dio = dio ?? Dio(BaseOptions(connectTimeout: AppConfig.networkTimeout));

  final Dio _dio;
  Directory? _dir;

  /// Téléchargements en cours : deux widgets qui demandent la même photo partagent la même requête.
  final _inFlight = <String, Future<File?>>{};

  Future<Directory> _directory() async {
    final dir = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}media');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Fichier local de la photo `path` (ex. "cars/wec-8-1a2b3c4d.jpg"), ou null si indisponible hors ligne.
  /// (Bloc `{ }` volontaire : `remove` renvoie ce même Future, et `whenComplete` attendrait alors
  /// un Future qui s'attend lui-même — un interblocage.)
  Future<File?> file(String path) => _inFlight.putIfAbsent(path, () => _load(path).whenComplete(() {
        _inFlight.remove(path);
      }));

  Future<File?> _load(String path) async {
    final file = File('${(await _directory()).path}${Platform.pathSeparator}${path.replaceAll('/', '_')}');
    if (await file.exists()) return file;
    try {
      final tmp = File('${file.path}.part');
      await _dio.download(AppConfig.mediaUrl(path), tmp.path);
      return await tmp.rename(file.path); // écriture atomique : jamais de fichier à moitié téléchargé
    } on DioException {
      return null; // hors ligne et jamais vue : l'écran affiche une icône à la place
    }
  }
}
