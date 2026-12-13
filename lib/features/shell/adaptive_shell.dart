import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/theme.dart';
import '../../core/design/tokens.dart';
import '../../core/design/widgets.dart';
import '../../core/router/app_gate.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon, this.branch);

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Index of the StatefulShellBranch this destination opens.
  final int branch;
}

const _home = _Destination('Home', Icons.home_outlined, Icons.home, 0);
const _explore = _Destination('Explore', Icons.map_outlined, Icons.map, 1);
const _record = _Destination(
  'Record',
  Icons.radio_button_checked_outlined,
  Icons.radio_button_checked,
  2,
);
const _community = _Destination(
  'Community',
  Icons.groups_outlined,
  Icons.groups,
  3,
);
const _profile = _Destination('Profile', Icons.person_outline, Icons.person, 4);

/// Phones and tablets record rides. Desktop recording is only offered once a
/// precise location source is detected (Phase 2, see docs/PLATFORMS.md).
bool get platformRecordsRides =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Bottom navigation below [GotiBreakpoints.sidebar], sidebar above it. Both
/// drive the same [StatefulNavigationShell], so each tab keeps its stack when
/// the window is resized.
class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({
    required this.navigationShell,
    this.recordingSupported,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  /// Overrides platform detection (tests).
  final bool? recordingSupported;

  List<_Destination> get _destinations => [
    _home,
    _explore,
    if (recordingSupported ?? platformRecordsRides) _record,
    _community,
    _profile,
  ];

  void _open(int branch) => navigationShell.goBranch(
    branch,
    initialLocation: branch == navigationShell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    final destinations = _destinations;
    final selected = destinations.indexWhere(
      (d) => d.branch == navigationShell.currentIndex,
    );
    final wide =
        MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;

    if (!wide) {
      return Scaffold(
        body: navigationShell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: selected < 0 ? 0 : selected,
          onDestinationSelected: (i) => _open(destinations[i].branch),
          destinations: [
            for (final d in destinations)
              NavigationDestination(
                icon: Icon(d.icon),
                selectedIcon: Icon(d.selectedIcon),
                label: d.label,
              ),
          ],
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        for (final (i, d) in destinations.indexed) ...{
          SingleActivator(_digitKeys[i], control: true): () => _open(d.branch),
          SingleActivator(_digitKeys[i], meta: true): () => _open(d.branch),
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Row(
            children: [
              _Sidebar(
                destinations: destinations,
                selectedBranch: navigationShell.currentIndex,
                onSelect: _open,
              ),
              const VerticalDivider(width: 1),
              Expanded(child: navigationShell),
            ],
          ),
        ),
      ),
    );
  }
}

const _digitKeys = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
];

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.destinations,
    required this.selectedBranch,
    required this.onSelect,
  });

  final List<_Destination> destinations;
  final int selectedBranch;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      color: GotiColors.bgRaised,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(
                GotiSpace.xl,
                GotiSpace.xl,
                GotiSpace.xl,
                GotiSpace.xxl,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: GotiLogo(size: 28, showBengali: false),
              ),
            ),
            for (final d in destinations)
              _SidebarItem(
                label: d.label,
                icon: d.branch == selectedBranch ? d.selectedIcon : d.icon,
                selected: d.branch == selectedBranch,
                onTap: () => onSelect(d.branch),
              ),
            const Spacer(),
            _SidebarItem(
              label: 'Settings',
              icon: Icons.settings_outlined,
              selected: false,
              onTap: () => context.go(Routes.settings),
            ),
            const SizedBox(height: GotiSpace.lg),
          ],
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? GotiColors.accent : GotiColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GotiSpace.md,
        vertical: 2,
      ),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? GotiColors.accentMuted : Colors.transparent,
          borderRadius: BorderRadius.circular(GotiRadius.sm),
          child: InkWell(
            borderRadius: BorderRadius.circular(GotiRadius.sm),
            onTap: onTap,
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: GotiSpace.md),
                  Icon(icon, size: 22, color: color),
                  const SizedBox(width: GotiSpace.md),
                  Text(
                    label,
                    style: GotiText.body.copyWith(
                      color: selected
                          ? GotiColors.textPrimary
                          : GotiColors.textSecondary,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
