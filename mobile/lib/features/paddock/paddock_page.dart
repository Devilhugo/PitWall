// paddock_page.dart — l'onglet "Paddock" : liste des pilotes ou des équipes, favoris en tête.
//
//  - téléphone : la liste, puis la fiche en plein écran ;
//  - tablette  : la liste à gauche et la fiche à droite.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media/car_image.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'favorites.dart';
import 'paddock_models.dart';
import 'profile_views.dart';

class PaddockPage extends ConsumerStatefulWidget {
  const PaddockPage({super.key});

  @override
  ConsumerState<PaddockPage> createState() => _PaddockPageState();
}

class _PaddockPageState extends ConsumerState<PaddockPage> {
  String _series = 'f1';
  bool _showTeams = false; // false = pilotes, true = équipes
  String? _selectedKey; // élément affiché à droite sur grand écran (sa clé de favori, ex. "driver:12")

  /// Remet les favoris en tête, sans changer l'ordre (par points) à l'intérieur de chaque groupe.
  List<T> _favoritesFirst<T>(List<T> items, Set<String> favorites, String Function(T item) keyOf) {
    final favoriteItems = <T>[];
    final otherItems = <T>[];
    for (final item in items) {
      if (favorites.contains(keyOf(item))) {
        favoriteItems.add(item);
      } else {
        otherItems.add(item);
      }
    }
    return [...favoriteItems, ...otherItems];
  }

  /// Fiche à afficher à droite (grand écran), ou null si rien n'est sélectionné.
  Widget? _detailView(List<DriverProfile> drivers, List<TeamProfile> teams) {
    for (final driver in drivers) {
      if (driver.favoriteKey == _selectedKey) {
        return DriverDetailView(key: ValueKey(_selectedKey), driver: driver);
      }
    }
    for (final team in teams) {
      if (team.favoriteKey == _selectedKey) {
        return TeamDetailView(key: ValueKey(_selectedKey), team: team);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final paddock = ref.watch(paddockProvider(_series));
    final favorites = ref.watch(favoritesProvider);

    final drivers = _favoritesFirst<DriverProfile>(paddock.drivers, favorites, (d) => d.favoriteKey);
    final teams = _favoritesFirst<TeamProfile>(paddock.teams, favorites, (t) => t.favoriteKey);

    return MasterDetailLayout(
      detail: _detailView(drivers, teams),
      placeholder: const EmptyState(icon: Icons.badge_outlined, message: 'Choisissez un pilote ou une équipe.'),
      masterBuilder: (context, isWide) {
        // Toucher un élément : le sélectionner (grand écran) ou ouvrir sa fiche (téléphone).
        void open({DriverProfile? driver, TeamProfile? team}) {
          if (isWide) {
            final key = driver != null ? driver.favoriteKey : team!.favoriteKey;
            setState(() => _selectedKey = key);
          } else {
            openProfile(context, driver: driver, team: team);
          }
        }

        final List<Widget> items;
        if (_showTeams) {
          items = [
            for (final team in teams)
              _TeamTile(
                team: team,
                selected: isWide && team.favoriteKey == _selectedKey,
                onTap: () => open(team: team),
              ),
          ];
        } else {
          items = [
            for (final driver in drivers)
              _DriverTile(
                driver: driver,
                selected: isWide && driver.favoriteKey == _selectedKey,
                onTap: () => open(driver: driver),
              ),
          ];
        }

        final Widget list;
        if (items.isEmpty) {
          list = ListView(
            children: const [
              SizedBox(height: 80),
              EmptyState(icon: Icons.person_search, message: 'Aucune fiche en cache.\nTirez vers le bas pour synchroniser.'),
            ],
          );
        } else {
          list = ListView(children: items);
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  SeriesSelector(value: _series, onChanged: (s) => setState(() => _series = s ?? 'f1')),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Pilotes')),
                      ButtonSegment(value: true, label: Text('Équipes')),
                    ],
                    selected: {_showTeams},
                    onSelectionChanged: (selection) => setState(() => _showTeams = selection.first),
                    showSelectedIcon: false,
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(onRefresh: () => refreshAll(ref), child: list),
            ),
          ],
        );
      },
    );
  }
}

/// Une ligne pilote : couleur + numéro, nom, équipe · catégorie · nationalité, points, étoile.
class _DriverTile extends StatelessWidget {
  const _DriverTile({required this.driver, required this.selected, required this.onTap});

  final DriverProfile driver;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entry = driver.entry;

    final details = <String>[
      if (entry != null) entry.team,
      if (entry?.category != null) categoryLabel(entry!.category!),
      if (driver.nationality != null) driver.nationality!,
    ].join(' · ');

    return ListTile(
      selected: selected,
      leading: SizedBox(
        width: 52,
        child: Row(
          children: [
            TeamColorBar(entry?.teamColor ?? '#888888'),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                entry == null ? '' : '#${entry.carNumber}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
      title: Text(driver.fullName),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${formatPoints(driver.stats.points)} pts'),
          FavoriteButton(driver.favoriteKey),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// Une ligne équipe : photo de la voiture, nom, catégories · numéros, points, étoile.
class _TeamTile extends StatelessWidget {
  const _TeamTile({required this.team, required this.selected, required this.onTap});

  final TeamProfile team;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final categories = team.categories.map(categoryLabel).join(', '); // "Hypercar"
    final carNumbers = team.cars.map((car) => '#${car.carNumber}').join(' '); // "#7 #8"
    final details = [categories, carNumbers].where((text) => text.isNotEmpty).join(' · ');
    final car = team.showcaseCar;

    return ListTile(
      selected: selected,
      leading: CarImage(imagePath: car?.imagePath, teamColor: team.color, width: 76, height: 48),
      title: Text(team.name),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${formatPoints(team.stats.points)} pts'),
          FavoriteButton(team.favoriteKey),
        ],
      ),
      onTap: onTap,
    );
  }
}
