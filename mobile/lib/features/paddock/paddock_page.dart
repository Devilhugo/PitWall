import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media/car_image.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'favorites.dart';
import 'paddock_models.dart';
import 'profile_views.dart';

/// Onglet Paddock : fiches pilotes et équipes, favoris en tête de liste.
/// Téléphone : liste puis fiche en plein écran. Tablette : liste et fiche côte à côte.
class PaddockPage extends ConsumerStatefulWidget {
  const PaddockPage({super.key});

  @override
  ConsumerState<PaddockPage> createState() => _PaddockPageState();
}

class _PaddockPageState extends ConsumerState<PaddockPage> {
  String _series = 'f1';
  bool _showTeams = false;
  String? _selectedKey; // clé favori de l'élément affiché à droite (grand écran)

  @override
  Widget build(BuildContext context) {
    final paddock = ref.watch(paddockProvider(_series));
    final favorites = ref.watch(favoritesProvider);

    // Favoris d'abord ; l'ordre (points) est conservé à l'intérieur de chaque groupe.
    List<T> favoritesFirst<T>(List<T> items, String Function(T) key) =>
        [...items.where((i) => favorites.contains(key(i))), ...items.where((i) => !favorites.contains(key(i)))];
    final drivers = favoritesFirst(paddock.drivers, (d) => d.favoriteKey);
    final teams = favoritesFirst(paddock.teams, (t) => t.favoriteKey);

    final selectedDriver = drivers.where((d) => d.favoriteKey == _selectedKey).firstOrNull;
    final selectedTeam = teams.where((t) => t.favoriteKey == _selectedKey).firstOrNull;
    final detail = selectedDriver != null
        ? DriverDetailView(key: ValueKey(_selectedKey), driver: selectedDriver)
        : selectedTeam != null
            ? TeamDetailView(key: ValueKey(_selectedKey), team: selectedTeam)
            : null;

    return MasterDetailLayout(
      detail: detail,
      placeholder: const EmptyState(icon: Icons.badge_outlined, message: 'Choisissez un pilote ou une équipe.'),
      masterBuilder: (context, isWide) {
        void open({DriverProfile? driver, TeamProfile? team}) {
          if (isWide) {
            setState(() => _selectedKey = driver?.favoriteKey ?? team!.favoriteKey);
          } else {
            openProfile(context, driver: driver, team: team);
          }
        }

        final items = _showTeams
            ? [for (final t in teams) _TeamTile(team: t, selected: isWide && t.favoriteKey == _selectedKey, onTap: () => open(team: t))]
            : [for (final d in drivers) _DriverTile(driver: d, selected: isWide && d.favoriteKey == _selectedKey, onTap: () => open(driver: d))];

        return Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: [
              SeriesSelector(value: _series, onChanged: (s) => setState(() => _series = s ?? 'f1')),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Pilotes')),
                  ButtonSegment(value: true, label: Text('Équipes')),
                ],
                selected: {_showTeams},
                onSelectionChanged: (s) => setState(() => _showTeams = s.first),
                showSelectedIcon: false,
              ),
            ]),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => refreshAll(ref),
              child: items.isEmpty
                  ? ListView(children: const [
                      SizedBox(height: 80),
                      EmptyState(icon: Icons.person_search, message: 'Aucune fiche en cache.\nTirez vers le bas pour synchroniser.'),
                    ])
                  : ListView(children: items),
            ),
          ),
        ]);
      },
    );
  }
}

class _DriverTile extends StatelessWidget {
  const _DriverTile({required this.driver, required this.selected, required this.onTap});

  final DriverProfile driver;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entry = driver.entry;
    final details = [
      entry?.team,
      if (entry?.category != null) categoryLabel(entry!.category!),
      driver.nationality,
    ].whereType<String>().join(' · ');
    return ListTile(
      selected: selected,
      leading: SizedBox(
        width: 52,
        child: Row(children: [
          TeamColorBar(entry?.teamColor ?? '#888888'),
          const SizedBox(width: 6),
          Expanded(child: Text(entry == null ? '' : '#${entry.carNumber}', style: const TextStyle(fontWeight: FontWeight.bold))),
        ]),
      ),
      title: Text(driver.fullName),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${formatPoints(driver.stats.points)} pts'),
        FavoriteButton(driver.favoriteKey),
      ]),
      onTap: onTap,
    );
  }
}

class _TeamTile extends StatelessWidget {
  const _TeamTile({required this.team, required this.selected, required this.onTap});

  final TeamProfile team;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cars = team.cars.map((c) => '#${c.carNumber}').join(' ');
    final details = [team.categories.map(categoryLabel).join(', '), cars].where((s) => s.isNotEmpty).join(' · ');
    final car = team.showcaseCar;
    return ListTile(
      selected: selected,
      leading: CarImage(imagePath: car?.imagePath, teamColor: team.color, width: 76, height: 48),
      title: Text(team.name),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${formatPoints(team.stats.points)} pts'),
        FavoriteButton(team.favoriteKey),
      ]),
      onTap: onTap,
    );
  }
}
