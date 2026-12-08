// home_shell.dart — la structure principale de l'app : les 4 onglets.
//
// La navigation s'adapte à la taille de l'écran :
//  - téléphone : barre d'onglets en bas ;
//  - tablette / écran large (840 pixels ou plus) : barre verticale à gauche.

import 'package:flutter/material.dart';

import '../../core/widgets/common_widgets.dart';
import '../leagues/leagues_page.dart';
import '../paddock/paddock_page.dart';
import '../races/races_page.dart';
import '../standings/standings_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _wideBreakpoint = 840.0;

  // Les onglets : icône + titre, et la page correspondante (dans le même ordre).
  static const _destinations = [
    (icon: Icons.calendar_month, label: 'Calendrier'),
    (icon: Icons.leaderboard, label: 'Classements'),
    (icon: Icons.badge, label: 'Paddock'),
    (icon: Icons.emoji_events, label: 'Pronostics'),
  ];
  static const _pages = [RacesPage(), StandingsPage(), PaddockPage(), LeaguesPage()];

  int _index = 0; // onglet sélectionné

  void _select(int index) {
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    // IndexedStack garde TOUTES les pages en mémoire et n'en montre qu'une :
    // en changeant d'onglet, on retrouve la page comme on l'avait laissée (défilement, filtres).
    final body = Column(
      children: [
        const OfflineBanner(),
        Expanded(child: IndexedStack(index: _index, children: _pages)),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= _wideBreakpoint;

        if (isWide) {
          // Grand écran : barre verticale à gauche
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _index,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final d in _destinations)
                        NavigationRailDestination(icon: Icon(d.icon), label: Text(d.label)),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: body),
                ],
              ),
            ),
          );
        }

        // Téléphone : barre d'onglets en bas
        return Scaffold(
          body: SafeArea(child: body),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: [
              for (final d in _destinations) NavigationDestination(icon: Icon(d.icon), label: d.label),
            ],
          ),
        );
      },
    );
  }
}
