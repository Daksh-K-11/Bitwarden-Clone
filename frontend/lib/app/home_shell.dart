import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/vault/presentation/vault_screen.dart' show vaultBackHandler;
import 'common_widgets.dart';
import 'ui/backdrops.dart';

class _Dest {
  const _Dest(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Bottom navigation (phones) / navigation rail (tablets). Flat and
/// conventional on purpose: navigation should be invisible, not a feature.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _destinations = [
    _Dest(Icons.shield_outlined, Icons.shield, 'Vault'),
    _Dest(Icons.password_rounded, Icons.password_rounded, 'Generator'),
    _Dest(Icons.health_and_safety_outlined, Icons.health_and_safety, 'Health'),
    _Dest(Icons.settings_outlined, Icons.settings, 'Settings'),
  ];

  /// Back: other tab -> Vault; vault with selection/filter -> clear it;
  /// otherwise double-press to exit.
  bool _onBack() {
    if (shell.currentIndex != 0) {
      _go(0);
      return true;
    }
    final handler = vaultBackHandler.value;
    if (handler != null) {
      handler();
      return true;
    }
    return false;
  }

  void _go(int i) {
    if (i != shell.currentIndex) HapticFeedback.selectionClick();
    shell.goBranch(i, initialLocation: i == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    if (wide) {
      return DoubleBackToExit(
        onBack: _onBack,
        child: Scaffold(
          body: Row(
            children: [
              NavigationRail(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: _go,
                labelType: NavigationRailLabelType.all,
                leading: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: VaultEmblem(size: 36)),
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                    ),
                ],
              ),
              VerticalDivider(width: 1, color: c.hairline),
              Expanded(child: shell),
            ],
          ),
        ),
      );
    }
    return DoubleBackToExit(
      onBack: _onBack,
      child: Scaffold(
        // Tabs scroll; keep their content out from under the status bar.
        body: SafeArea(bottom: false, child: shell),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.hairline)),
          ),
          child: NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: _go,
            destinations: [
              for (final d in _destinations)
                NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
            ],
          ),
        ),
      ),
    );
  }
}
