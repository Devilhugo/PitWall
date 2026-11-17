import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/paddock/favorites.dart';
import '../providers.dart';
import '../sync/sync_service.dart';
import '../utils/formatters.dart';

/// Bandeau affiché quand la dernière synchronisation a échoué : l'utilisateur sait
/// que les données viennent du cache et de quand elles datent.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(lastSyncProvider);
    if (sync == null || sync.isOnline) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final date = sync.lastSync == null ? 'aucune donnée' : 'données du ${formatDateTime(sync.lastSync!.toLocal())}';
    final reason = sync.status == SyncStatus.offline ? 'Mode hors connexion' : 'Serveur indisponible';
    return Material(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Icon(Icons.cloud_off, size: 18, color: scheme.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(child: Text('$reason — $date', style: TextStyle(color: scheme.onTertiaryContainer))),
        ]),
      ),
    );
  }
}

/// Pastille "F1" / "WEC".
class SeriesBadge extends StatelessWidget {
  const SeriesBadge(this.series, {super.key});

  final String series;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isF1 = series == 'f1';
    return Container(
      width: 48,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: isF1 ? scheme.primaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        seriesLabel(series),
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: FontWeight.bold, color: isF1 ? scheme.onPrimaryContainer : scheme.onSecondaryContainer),
      ),
    );
  }
}

/// Liseré de couleur d'équipe (on utilise les couleurs, pas les logos, qui sont protégés).
class TeamColorBar extends StatelessWidget {
  const TeamColorBar(this.hex, {super.key});

  final String hex;

  @override
  Widget build(BuildContext context) =>
      Container(width: 4, height: 32, decoration: BoxDecoration(color: hexColor(hex), borderRadius: BorderRadius.circular(2)));
}

/// Message centré pour les listes vides ou les erreurs.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

/// Limite la largeur du contenu sur tablette / grand écran pour garder des lignes lisibles.
class ResponsiveBody extends StatelessWidget {
  const ResponsiveBody({super.key, required this.child, this.maxWidth = 760});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}

/// Sélecteur de championnat réutilisé par plusieurs écrans.
class SeriesSelector extends StatelessWidget {
  const SeriesSelector({super.key, required this.value, required this.onChanged, this.allowAll = false});

  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowAll;

  @override
  Widget build(BuildContext context) => SegmentedButton<String?>(
        segments: [
          if (allowAll) const ButtonSegment(value: null, label: Text('Tout')),
          const ButtonSegment(value: 'f1', label: Text('F1')),
          const ButtonSegment(value: 'wec', label: Text('WEC')),
        ],
        selected: {value},
        onSelectionChanged: (selection) => onChanged(selection.first),
        showSelectedIcon: false,
      );
}

/// Vue maître/détail adaptative :
///  - téléphone : la liste seule (le détail s'ouvre dans une nouvelle page) ;
///  - tablette / grand écran : la liste à gauche, le détail à droite.
/// [masterBuilder] reçoit `isWide` pour choisir entre "sélectionner" et "naviguer" au toucher.
class MasterDetailLayout extends StatelessWidget {
  const MasterDetailLayout({
    super.key,
    required this.masterBuilder,
    required this.detail,
    this.placeholder = const EmptyState(icon: Icons.touch_app, message: 'Sélectionnez un élément dans la liste.'),
    this.breakpoint = 720,
    this.masterWidth = 380,
  });

  final Widget Function(BuildContext context, bool isWide) masterBuilder;
  final Widget? detail;
  final Widget placeholder;
  final double breakpoint;
  final double masterWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final isWide = constraints.maxWidth >= breakpoint;
        final master = masterBuilder(context, isWide);
        if (!isWide) return ResponsiveBody(child: master);
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: masterWidth, child: master),
          const VerticalDivider(width: 1),
          Expanded(child: detail ?? placeholder),
        ]);
      });
}

/// Étoile pour ajouter / retirer un pilote ou une équipe des favoris.
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton(this.favoriteKey, {super.key});

  final String favoriteKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(favoritesProvider).contains(favoriteKey);
    return IconButton(
      tooltip: isFavorite ? 'Retirer des favoris' : 'Ajouter aux favoris',
      icon: Icon(isFavorite ? Icons.star : Icons.star_border, color: isFavorite ? Colors.amber.shade700 : null),
      onPressed: () => ref.read(favoritesProvider.notifier).toggle(favoriteKey),
    );
  }
}
