// common_widgets.dart — petits widgets réutilisés par plusieurs écrans.
//
//  - OfflineBanner      : bandeau "Mode hors connexion"
//  - SeriesBadge        : pastille "F1" / "WEC"
//  - TeamColorBar       : petit trait à la couleur de l'équipe
//  - EmptyState         : message centré (liste vide, erreur)
//  - ResponsiveBody     : limite la largeur du contenu sur grand écran
//  - SeriesSelector     : boutons F1 / WEC (/ Tout)
//  - MasterDetailLayout : liste + détail côte à côte sur tablette
//  - FavoriteButton     : étoile des favoris

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/paddock/favorites.dart';
import '../providers.dart';
import '../sync/sync_service.dart';
import '../utils/formatters.dart';

/// Bandeau affiché quand la dernière synchronisation a échoué :
/// l'utilisateur sait que les données viennent du cache, et de quand elles datent.
/// Quand le cache est vide, il affiche aussi la cause (serveur absent, trop lent…) et un bouton "Réessayer".
class OfflineBanner extends ConsumerStatefulWidget {
  const OfflineBanner({super.key});

  @override
  ConsumerState<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends ConsumerState<OfflineBanner> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await refreshAll(ref);
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(lastSyncProvider);
    if (sync == null || sync.isOnline) {
      return const SizedBox.shrink(); // rien à afficher
    }

    final String date;
    if (sync.lastSync == null) {
      date = 'aucune donnée';
    } else {
      date = 'données du ${formatDateTime(sync.lastSync!.toLocal())}';
    }
    final reason = sync.status == SyncStatus.offline ? 'Mode hors connexion' : 'Serveur indisponible';
    // La cause n'est montrée que si le cache est vide : sinon l'app reste utilisable, inutile d'alarmer.
    final showDetail = sync.lastSync == null && sync.detail != null;

    final scheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(color: scheme.onTertiaryContainer);
    return Material(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(Icons.cloud_off, size: 18, color: scheme.onTertiaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$reason — $date', style: textStyle),
                  if (showDetail)
                    Text(sync.detail!, style: textStyle.copyWith(fontSize: 12)),
                ],
              ),
            ),
            if (_retrying)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              TextButton(onPressed: _retry, child: const Text('Réessayer')),
          ],
        ),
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
    final background = isF1 ? scheme.primaryContainer : scheme.secondaryContainer;
    final textColor = isF1 ? scheme.onPrimaryContainer : scheme.onSecondaryContainer;

    return Container(
      width: 48,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Text(
        seriesLabel(series),
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: FontWeight.bold, color: textColor),
      ),
    );
  }
}

/// Petit trait vertical à la couleur de l'équipe.
/// (On utilise les couleurs des équipes, pas leurs logos, qui sont protégés par le droit d'auteur.)
class TeamColorBar extends StatelessWidget {
  const TeamColorBar(this.hex, {super.key});

  final String hex;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 4,
      height: 32,
      decoration: BoxDecoration(color: hexColor(hex), borderRadius: BorderRadius.circular(2)),
    );
  }
}

/// Message centré avec une icône, pour les listes vides ou les erreurs.
/// `action` : un bouton facultatif sous le message.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Sur tablette ou ordinateur, limite la largeur du contenu (sinon les lignes sont trop longues à lire).
class ResponsiveBody extends StatelessWidget {
  const ResponsiveBody({super.key, required this.child, this.maxWidth = 760});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
    );
  }
}

/// Boutons pour choisir le championnat : F1 / WEC (et "Tout" si allowAll).
/// La valeur null signifie "Tout".
class SeriesSelector extends StatelessWidget {
  const SeriesSelector({super.key, required this.value, required this.onChanged, this.allowAll = false});

  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowAll;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<String?>(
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
}

/// Mise en page "liste + détail" qui s'adapte à la largeur de l'écran :
///  - téléphone : la liste seule (toucher un élément ouvre une nouvelle page) ;
///  - tablette / grand écran : la liste à gauche, le détail à droite.
///
/// `masterBuilder` construit la liste ; il reçoit `isWide` pour savoir si un toucher
/// doit "sélectionner" l'élément (grand écran) ou "ouvrir une page" (téléphone).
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
  final Widget? detail; // null si rien n'est sélectionné
  final Widget placeholder; // affiché à droite quand rien n'est sélectionné
  final double breakpoint; // largeur à partir de laquelle on passe en deux colonnes
  final double masterWidth; // largeur de la liste en mode deux colonnes

  @override
  Widget build(BuildContext context) {
    // LayoutBuilder donne la place disponible (constraints.maxWidth).
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= breakpoint;
        final master = masterBuilder(context, isWide);

        if (!isWide) {
          return ResponsiveBody(child: master);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: masterWidth, child: master),
            const VerticalDivider(width: 1),
            Expanded(child: detail ?? placeholder),
          ],
        );
      },
    );
  }
}

/// Étoile pour ajouter ou retirer un pilote / une équipe des favoris.
/// `favoriteKey` est de la forme "driver:12" ou "team:3".
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton(this.favoriteKey, {super.key});

  final String favoriteKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(favoritesProvider).contains(favoriteKey);
    return IconButton(
      tooltip: isFavorite ? 'Retirer des favoris' : 'Ajouter aux favoris',
      icon: Icon(
        isFavorite ? Icons.star : Icons.star_border,
        color: isFavorite ? Colors.amber.shade700 : null,
      ),
      onPressed: () => ref.read(favoritesProvider.notifier).toggle(favoriteKey),
    );
  }
}
