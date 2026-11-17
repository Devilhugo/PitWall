import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../utils/formatters.dart';

/// Fichier local d'une photo (téléchargé au besoin), partagé entre tous les widgets qui l'affichent.
final mediaFileProvider = FutureProvider.family<File?, String>((ref, path) => ref.watch(mediaCacheProvider).file(path));

/// Photo d'une voiture (Wikimedia Commons, licence libre), avec repli sur une icône
/// à la couleur de l'équipe si elle n'est pas disponible.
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
    final path = imagePath;
    final file = path == null ? null : ref.watch(mediaFileProvider(path)).valueOrNull;
    final color = hexColor(teamColor);
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border(bottom: BorderSide(color: color, width: 3)),
        ),
        child: file == null
            ? Icon(Icons.directions_car_filled, color: color, size: (height ?? 48) * 0.5)
            : Image.file(file, fit: BoxFit.cover, cacheWidth: 640),
      ),
    );
  }
}

/// Grande photo avec son crédit (auteur et licence), obligatoire pour les licences Creative Commons.
class CarPhoto extends StatelessWidget {
  const CarPhoto({super.key, required this.imagePath, required this.teamColor, this.credit});

  final String? imagePath;
  final String teamColor;
  final String? credit;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 16 / 9, child: CarImage(imagePath: imagePath, teamColor: teamColor)),
        if (credit != null && imagePath != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '$credit — Wikimedia Commons',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.outline),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ]);
}
