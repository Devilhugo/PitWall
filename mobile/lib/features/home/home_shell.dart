import 'package:flutter/material.dart';

import '../../core/widgets/common_widgets.dart';
import '../leagues/leagues_page.dart';
import '../paddock/paddock_page.dart';
import '../races/races_page.dart';
import '../standings/standings_page.dart';

/// Structure principale, adaptée à la taille de l'écran :
///  - téléphone : barre de navigation en bas ;
///  - tablette / paysage large (≥ 840 dp) : rail de navigation latéral.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _wideBreakpoint = 840.0;
  static const _destinations = [
    (icon: Icons.calendar_month, label: 'Calendrier'),
    (icon: Icons.leaderboard, label: 'Classements'),
    (icon: Icons.badge, label: 'Paddock'),
    (icon: Icons.emoji_events, label: 'Pronostics'),
  ];
  static const _pages = [RacesPage(), StandingsPage(), PaddockPage(), LeaguesPage()];

  int _index = 0;

  void _select(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    // IndexedStack conserve l'état (scroll, filtres) de chaque onglet.
    final body = Column(children: [
      const OfflineBanner(),
      Expanded(child: IndexedStack(index: _index, children: _pages)),
    ]);

    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= _wideBreakpoint) {
        return Scaffold(
          body: SafeArea(
            child: Row(children: [
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _select,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final d in _destinations) NavigationRailDestination(icon: Icon(d.icon), label: Text(d.label)),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ]),
          ),
        );
      }
      return Scaffold(
        body: SafeArea(child: body),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: [for (final d in _destinations) NavigationDestination(icon: Icon(d.icon), label: d.label)],
        ),
      );
    });
  }
}
