// car_image.dart — widgets qui affichent la photo d'une voiture.
//
// Si la photo n'est pas disponible (pas de photo libre, ou hors connexion et jamais vue),
// on affiche une icône de voiture à la couleur de l'équipe.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../utils/formatters.dart';

/// Fichier local d'une photo, téléchargé au besoin.
/// ".family" = un provider par valeur du paramètre (ici, un par chemin de photo).
/// Plusieurs widgets qui affichent la même photo partagent donc le même résultat.
final mediaFileProvider = FutureProvider.family<File?, String>((ref, path) {
  return ref.watch(mediaCacheProvider).file(path);
});

/// Photo d'une voiture (ou icône de remplacement), avec un liseré à la couleur de l'équipe.
class CarImage extends ConsumerWidget {
  const CarImage({
    super.key,
    required this.imagePath,
    required this.teamColor,
    this.width,
    this.height,
    this.borderRadius = 8,
  });

  final String? imagePath;
  final String teamColor;
  final double? width;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = hexColor(teamColor);

    // Le fichier n'est connu qu'une fois téléchargé : en attendant, file vaut null.
    File? file;
    final path = imagePath;
    if (path != null) {
      file = ref.watch(mediaFileProvider(path)).valueOrNull;
    }

    final Widget content;
    if (file == null) {
      content = Icon(Icons.directions_car_filled, color: color, size: (height ?? 48) * 0.5);
    } else {
      content = Image.file(file, fit: BoxFit.cover, cacheWidth: 640);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border(bottom: BorderSide(color: color, width: 3)),
        ),
        child: content,
      ),
    );
  }
}

/// Grande photo avec son crédit (auteur et licence) en dessous.
/// Citer l'auteur est obligatoire pour les licences Creative Commons.
class CarPhoto extends StatelessWidget {
  const CarPhoto({super.key, required this.imagePath, required this.teamColor, this.credit});

  final String? imagePath;
  final String teamColor;
  final String? credit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(aspectRatio: 16 / 9, child: CarImage(imagePath: imagePath, teamColor: teamColor)),
        if (credit != null && imagePath != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '$credit — Wikimedia Commons',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}
