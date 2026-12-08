// media_cache.dart — garde les photos des voitures sur le téléphone.
//
// Une photo est téléchargée une seule fois (la première fois qu'elle s'affiche), puis lue
// depuis le téléphone : elle reste visible hors connexion.
// Le nom de fichier donné par l'API change quand la photo change : une photo en cache n'est jamais périmée.

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

class MediaCache {
  MediaCache({Dio? dio}) : _dio = dio ?? Dio(BaseOptions(connectTimeout: AppConfig.networkTimeout));

  final Dio _dio;
  Directory? _dir;

  /// Téléchargements en cours. Si deux widgets demandent la même photo en même temps,
  /// ils attendent le même téléchargement au lieu d'en lancer deux.
  final _inFlight = <String, Future<File?>>{};

  /// Dossier des photos (créé si besoin) : `<dossier de l'app>/media`
  Future<Directory> _directory() async {
    if (_dir == null) {
      final appFolder = await getApplicationSupportDirectory();
      _dir = Directory('${appFolder.path}${Platform.pathSeparator}media');
    }
    final dir = _dir!;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Fichier local de la photo `path` (ex. "cars/wec-8-1a2b3c4d.jpg"),
  /// ou null si elle n'a jamais été téléchargée et qu'on est hors connexion.
  Future<File?> file(String path) {
    final running = _inFlight[path];
    if (running != null) return running;

    // Une fois terminé (succès ou échec), le téléchargement est retiré de la liste.
    // (Le bloc { } est volontaire : `remove` renvoie ce même Future, et sans les accolades
    // whenComplete attendrait un Future qui s'attend lui-même : l'app resterait bloquée.)
    final download = _load(path).whenComplete(() {
      _inFlight.remove(path);
    });
    _inFlight[path] = download;
    return download;
  }

  Future<File?> _load(String path) async {
    final folder = await _directory();
    final fileName = path.replaceAll('/', '_'); // "cars/x.jpg" → "cars_x.jpg"
    final file = File('${folder.path}${Platform.pathSeparator}$fileName');
    if (await file.exists()) return file;

    try {
      // On télécharge dans un fichier temporaire ".part", puis on le renomme :
      // ainsi on n'a jamais de photo à moitié téléchargée si la connexion coupe.
      final tmp = File('${file.path}.part');
      await _dio.download(AppConfig.mediaUrl(path), tmp.path);
      return await tmp.rename(file.path);
    } on DioException {
      return null; // hors ligne et jamais vue : l'écran affiche une icône à la place
    }
  }
}
