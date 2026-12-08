// profile_views.dart — les fiches détaillées d'un pilote et d'une équipe.
//
//  - DriverDetailView / TeamDetailView : le contenu d'une fiche ;
//  - openProfile() : ouvre une fiche dans une nouvelle page ;
//  - paddockProvider : les pilotes et équipes d'un championnat (utilisé aussi par d'autres écrans).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media/car_image.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../races/race_models.dart';
import 'paddock_models.dart';
import 'paddock_repository.dart';

/// Pilotes et équipes d'un championnat ('f1' ou 'wec'), recalculés après chaque synchronisation.
final paddockProvider = Provider.family<Paddock, String>((ref, series) {
  ref.watch(lastSyncProvider);
  return ref.watch(paddockRepositoryProvider).load(series);
});

/// Ouvre la fiche d'un pilote OU d'une équipe dans une nouvelle page.
/// (Sur téléphone, ou en touchant un pilote depuis la fiche de son équipe.)
void openProfile(BuildContext context, {DriverProfile? driver, TeamProfile? team}) {
  final String title;
  final Widget content;
  if (driver != null) {
    title = driver.fullName;
    content = DriverDetailView(driver: driver);
  } else {
    title = team!.name;
    content = TeamDetailView(team: team);
  }

  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ResponsiveBody(child: content),
    ),
  ));
}

/// En-tête d'une fiche : liseré de couleur, numéro (facultatif), titre, sous-titre et étoile des favoris.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.color,
    required this.title,
    required this.subtitle,
    required this.favoriteKey,
    this.badge,
  });

  final String color;
  final String title;
  final String subtitle;
  final String favoriteKey;
  final String? badge; // ex. "#8"

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(border: Border(left: BorderSide(color: hexColor(color), width: 8))),
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Row(
        children: [
          if (badge != null) ...[
            Text(
              badge!,
              style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, color: hexColor(color)),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(subtitle, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
          FavoriteButton(favoriteKey),
        ],
      ),
    );
  }
}

/// Quatre cases : points, victoires, podiums, départs.
class _StatsRow extends StatelessWidget {
  const _StatsRow(this.stats);

  final SeasonStats stats;

  Widget _statCard(BuildContext context, String label, String value) {
    final textTheme = Theme.of(context).textTheme;
    return Expanded(
      child: Card(
        margin: const EdgeInsets.all(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Text(value, style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              Text(label, style: textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          _statCard(context, 'Points', formatPoints(stats.points)),
          _statCard(context, 'Victoires', '${stats.wins}'),
          _statCard(context, 'Podiums', '${stats.podiums}'),
          _statCard(context, 'Départs', '${stats.starts}'),
        ],
      ),
    );
  }
}

/// Titre de section ("Résultats de la saison"…).
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// Fiche d'un pilote.
class DriverDetailView extends StatelessWidget {
  const DriverDetailView({super.key, required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final entry = driver.entry; // sa voiture (null s'il n'en a pas)
    final age = driver.ageAt(DateTime.now());

    // Sous-titre : "Toyota Gazoo Racing · Hypercar"
    var subtitle = entry?.team ?? 'Sans volant';
    if (entry?.category != null) {
      subtitle += ' · ${categoryLabel(entry!.category!)}';
    }

    return ListView(
      children: [
        _ProfileHeader(
          color: entry?.teamColor ?? '#888888',
          badge: entry == null ? null : '#${entry.carNumber}',
          title: driver.fullName,
          subtitle: subtitle,
          favoriteKey: driver.favoriteKey,
        ),
        if (entry != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: CarPhoto(imagePath: entry.imagePath, teamColor: entry.teamColor, credit: entry.imageCredit),
          ),
        _StatsRow(driver.stats),

        // Informations (chaque ligne n'apparaît que si l'information est connue)
        if (driver.nationality != null)
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: Text(driver.nationality!),
            subtitle: const Text('Nationalité'),
          ),
        if (driver.birthDate != null)
          ListTile(
            leading: const Icon(Icons.cake_outlined),
            title: Text('${formatDate(driver.birthDate!)}${age == null ? '' : ' ($age ans)'}'),
            subtitle: const Text('Date de naissance'),
          ),
        if (entry?.carModel != null)
          ListTile(
            leading: const Icon(Icons.directions_car_outlined),
            title: Text(entry!.carModel!),
            subtitle: const Text('Voiture'),
          ),
        if (driver.crewMates.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.groups_outlined),
            title: Text(driver.crewMates.join(' / ')),
            subtitle: const Text('Équipiers'),
          ),

        // Résultats course par course
        const _SectionTitle('Résultats de la saison'),
        if (driver.results.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('Aucune course disputée pour l\'instant.'))
        else
          for (final result in driver.results) _SeasonResultTile(result),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// Une ligne "manche · nom de la course · place · points".
class _SeasonResultTile extends StatelessWidget {
  const _SeasonResultTile(this.result);

  final SeasonResult result;

  @override
  Widget build(BuildContext context) {
    final r = result.result;
    final place = r.isClassified ? 'P${r.rank}' : r.rankLabel; // "P1" ou "Ab."
    final isWin = r.rank == 1 && r.isClassified;

    return ListTile(
      dense: true,
      leading: CircleAvatar(radius: 16, child: Text('${result.round}', style: const TextStyle(fontSize: 12))),
      title: Text(result.raceName),
      trailing: Text(
        '$place  ·  ${formatPoints(r.points)} pts',
        style: TextStyle(fontWeight: isWin ? FontWeight.bold : null), // victoire en gras
      ),
    );
  }
}

/// Fiche d'une équipe : bilan, puis chaque voiture avec sa photo et ses pilotes.
class TeamDetailView extends ConsumerWidget {
  const TeamDetailView({super.key, required this.team});

  final TeamProfile team;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Fiches des pilotes du championnat, rangées par id, pour pouvoir les ouvrir.
    final driversById = <int, DriverProfile>{};
    for (final driver in ref.watch(paddockProvider(team.series)).drivers) {
      driversById[driver.id] = driver;
    }

    // Sous-titre : "Japon · Hypercar"
    final categories = team.categories.map(categoryLabel).join(', ');
    final subtitleParts = <String>[
      if (team.nationality != null) team.nationality!,
      if (categories.isNotEmpty) categories,
    ];

    return ListView(
      children: [
        _ProfileHeader(
          color: team.color,
          title: team.name,
          subtitle: subtitleParts.join(' · '),
          favoriteKey: team.favoriteKey,
        ),
        _StatsRow(team.stats),
        _SectionTitle(team.cars.length > 1 ? 'Voitures engagées' : 'Voiture engagée'),
        if (team.cars.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('Aucune voiture engagée actuellement.')),
        for (final car in team.cars) ..._carSection(context, car, driversById),
        const SizedBox(height: 24),
      ],
    );
  }

  /// Une voiture : titre, photo, puis la liste de ses pilotes (qu'on peut toucher pour ouvrir leur fiche).
  List<Widget> _carSection(BuildContext context, EntryView car, Map<int, DriverProfile> driversById) {
    final title = car.carModel == null ? '#${car.carNumber}' : '#${car.carNumber} · ${car.carModel}';

    final widgets = <Widget>[
      ListTile(
        leading: TeamColorBar(car.teamColor),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: car.category == null ? null : Text(categoryLabel(car.category!)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: CarPhoto(imagePath: car.imagePath, teamColor: car.teamColor, credit: car.imageCredit),
      ),
    ];

    for (final driverId in car.driverIds) {
      final driver = driversById[driverId];
      if (driver == null) continue;
      widgets.add(ListTile(
        contentPadding: const EdgeInsets.only(left: 48, right: 16),
        dense: true,
        title: Text(driver.fullName),
        subtitle: driver.nationality == null ? null : Text(driver.nationality!),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openProfile(context, driver: driver),
      ));
    }
    return widgets;
  }
}
