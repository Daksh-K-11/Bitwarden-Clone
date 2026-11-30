import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/backdrops.dart';
import 'ui/floating_nav_bar.dart';
import 'ui/tokens.dart';

/// Floating glass navigation (phones) / navigation rail (tablets).
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _destinations = [
    NavDestination(Icons.shield_outlined, Icons.shield_rounded, 'Vault'),
    NavDestination(Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, 'Generate'),
    NavDestination(Icons.monitor_heart_outlined, Icons.monitor_heart_rounded, 'Health'),
    NavDestination(Icons.tune_outlined, Icons.tune_rounded, 'Settings'),
  ];

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              labelType: NavigationRailLabelType.all,
              backgroundColor: context.c.surface1,
              leading: const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: VaultEmblem(size: 40)),
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: Text(d.label),
                  ),
              ],
            ),
            VerticalDivider(width: 1, color: context.c.hairline),
            Expanded(child: shell),
          ],
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: AuroraBackground(intensity: 0.45, child: shell),
      bottomNavigationBar: FloatingNavBar(items: _destinations, index: shell.currentIndex, onSelect: _go),
    );
  }
}
