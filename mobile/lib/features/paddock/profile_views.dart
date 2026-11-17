import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/media/car_image.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import 'paddock_models.dart';

/// Pilotes et équipes d'un championnat, recalculés après chaque synchro.
final paddockProvider = Provider.family<({List<DriverProfile> drivers, List<TeamProfile> teams}), String>((ref, series) {
  ref.watch(lastSyncProvider);
  return ref.watch(paddockRepositoryProvider).load(series);
});

/// Ouvre une fiche dans une nouvelle page (téléphone, ou lien depuis une autre fiche).
void openProfile(BuildContext context, {DriverProfile? driver, TeamProfile? team}) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: Text(driver?.fullName ?? team!.name)),
      body: ResponsiveBody(child: driver != null ? DriverDetailView(driver: driver) : TeamDetailView(team: team!)),
    ),
  ));
}

/// En-tête commun : liseré de couleur d'équipe, titre, sous-titre et étoile des favoris.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.color, required this.title, required this.subtitle, required this.favoriteKey, this.badge});

  final String color;
  final String title;
  final String subtitle;
  final String favoriteKey;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(border: Border(left: BorderSide(color: hexColor(color), width: 8))),
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Row(children: [
        if (badge != null) ...[
          Text(badge!, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, color: hexColor(color))),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(subtitle, style: theme.textTheme.bodyMedium),
          ]),
        ),
        FavoriteButton(favoriteKey),
      ]),
    );
  }
}

/// Points, victoires, podiums, départs.
class _StatsRow extends StatelessWidget {
  const _StatsRow(this.stats);

  final SeasonStats stats;

  @override
  Widget build(BuildContext context) {
    final items = [
      ('Points', formatPoints(stats.points)),
      ('Victoires', '${stats.wins}'),
      ('Podiums', '${stats.podiums}'),
      ('Départs', '${stats.starts}'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(children: [
        for (final (label, value) in items)
          Expanded(
            child: Card(
              margin: const EdgeInsets.all(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(children: [
                  Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  Text(label, style: Theme.of(context).textTheme.labelSmall),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

class DriverDetailView extends StatelessWidget {
  const DriverDetailView({super.key, required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final entry = driver.entry;
    final age = driver.ageAt(DateTime.now());
    final category = entry?.category == null ? '' : ' · ${categoryLabel(entry!.category!)}';
    return ListView(children: [
      _ProfileHeader(
        color: entry?.teamColor ?? '#888888',
        badge: entry == null ? null : '#${entry.carNumber}',
        title: driver.fullName,
        subtitle: '${entry?.team ?? 'Sans volant'}$category',
        favoriteKey: driver.favoriteKey,
      ),
      if (entry != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: CarPhoto(imagePath: entry.imagePath, teamColor: entry.teamColor, credit: entry.imageCredit),
        ),
      _StatsRow(driver.stats),
      if (driver.nationality != null) ListTile(leading: const Icon(Icons.flag_outlined), title: Text(driver.nationality!), subtitle: const Text('Nationalité')),
      if (driver.birthDate != null)
        ListTile(
          leading: const Icon(Icons.cake_outlined),
          title: Text('${formatDate(driver.birthDate!)}${age == null ? '' : ' ($age ans)'}'),
          subtitle: const Text('Date de naissance'),
        ),
      if (entry?.carModel != null) ListTile(leading: const Icon(Icons.directions_car_outlined), title: Text(entry!.carModel!), subtitle: const Text('Voiture')),
      if (driver.crewMates.isNotEmpty)
        ListTile(leading: const Icon(Icons.groups_outlined), title: Text(driver.crewMates.join(' / ')), subtitle: const Text('Équipiers')),
      const _SectionTitle('Résultats de la saison'),
      if (driver.results.isEmpty)
        const Padding(padding: EdgeInsets.all(16), child: Text('Aucune course disputée pour l\'instant.'))
      else
        for (final r in driver.results) _SeasonResultTile(r),
      const SizedBox(height: 24),
    ]);
  }
}

class _SeasonResultTile extends StatelessWidget {
  const _SeasonResultTile(this.result);

  final SeasonResult result;

  @override
  Widget build(BuildContext context) {
    final r = result.result;
    return ListTile(
      dense: true,
      leading: CircleAvatar(radius: 16, child: Text('${result.round}', style: const TextStyle(fontSize: 12))),
      title: Text(result.raceName),
      trailing: Text(
        '${r.isClassified ? 'P${r.rank}' : r.rankLabel}  ·  ${formatPoints(r.points)} pts',
        style: TextStyle(fontWeight: r.rank == 1 && r.isClassified ? FontWeight.bold : null),
      ),
    );
  }
}

class TeamDetailView extends ConsumerWidget {
  const TeamDetailView({super.key, required this.team});

  final TeamProfile team;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drivers = {for (final d in ref.watch(paddockProvider(team.series)).drivers) d.id: d};
    final categories = team.categories.map(categoryLabel).join(', ');
    return ListView(children: [
      _ProfileHeader(
        color: team.color,
        title: team.name,
        subtitle: [team.nationality, if (categories.isNotEmpty) categories].whereType<String>().join(' · '),
        favoriteKey: team.favoriteKey,
      ),
      _StatsRow(team.stats),
      _SectionTitle(team.cars.length > 1 ? 'Voitures engagées' : 'Voiture engagée'),
      if (team.cars.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Aucune voiture engagée actuellement.')),
      for (final car in team.cars) ...[
        ListTile(
          leading: TeamColorBar(car.teamColor),
          title: Text('#${car.carNumber}${car.carModel == null ? '' : ' · ${car.carModel}'}', style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: car.category == null ? null : Text(categoryLabel(car.category!)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: CarPhoto(imagePath: car.imagePath, teamColor: car.teamColor, credit: car.imageCredit),
        ),
        for (final id in car.driverIds)
          if (drivers[id] case final driver?)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 48, right: 16),
              dense: true,
              title: Text(driver.fullName),
              subtitle: driver.nationality == null ? null : Text(driver.nationality!),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openProfile(context, driver: driver),
            ),
      ],
      const SizedBox(height: 24),
    ]);
  }
}
