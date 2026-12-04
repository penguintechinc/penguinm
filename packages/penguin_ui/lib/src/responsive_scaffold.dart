import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart';
import 'form_factor.dart';
import 'navigation_destination_spec.dart';

/// A responsive scaffold that adapts navigation based on screen size.
///
/// Phone (< 600): NavigationBar at the bottom
/// Tablet (600-899): NavigationRail on the left
/// Expanded (≥ 900): SidebarMenu on the left + master/detail layout
class ResponsiveScaffold extends StatelessWidget {
  /// Creates a responsive scaffold with the given navigation and body.
  const ResponsiveScaffold({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.body,
    this.detail,
    this.appBar,
  });

  /// Navigation destinations; navigation chrome is shown when two or more
  /// destinations are provided.
  final List<NavigationDestinationSpec> destinations;

  /// The index of the currently selected destination.
  final int selectedIndex;

  /// Callback invoked when a destination is selected.
  final ValueChanged<int> onSelect;

  /// The main body content.
  final Widget body;

  /// Optional detail pane for expanded form factor.
  final Widget? detail;

  /// Optional app bar to display above the scaffold.
  final PreferredSizeWidget? appBar;

  bool get _hasNavigation => destinations.length >= 2;

  bool get _isValidSelection =>
      selectedIndex >= 0 && selectedIndex < destinations.length;

  @override
  Widget build(BuildContext context) {
    final formFactor = FormFactor.of(context);
    return switch (formFactor) {
      FormFactor.phone => _buildPhoneLayout(context),
      FormFactor.tablet => _buildTabletLayout(context),
      FormFactor.expanded => _buildExpandedLayout(context),
    };
  }

  Widget _buildPhoneLayout(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: _hasNavigation
          ? NavigationBar(
              selectedIndex: _isValidSelection ? selectedIndex : 0,
              onDestinationSelected: onSelect,
              destinations: destinations
                  .map(
                    (d) => NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: d.label,
                    ),
                  )
                  .toList(),
            )
          : null,
    );
  }

  Widget _buildTabletLayout(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: Row(
        children: [
          if (_hasNavigation)
            NavigationRail(
              selectedIndex: _isValidSelection ? selectedIndex : null,
              onDestinationSelected: onSelect,
              labelType: NavigationRailLabelType.all,
              destinations: destinations
                  .map(
                    (d) => NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                    ),
                  )
                  .toList(),
            ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildExpandedLayout(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: Row(
        children: [
          if (_hasNavigation) _buildSidebar(context),
          Expanded(child: body),
          ?detail,
        ],
      ),
    );
  }

  Widget _buildSidebar(BuildContext context) {
    // The tablet NavigationRail and phone NavigationBar both derive their
    // chrome color from the theme's ColorScheme (M3 defaults them to
    // `surfaceContainer`). SidebarMenu's own default colorConfig is a fixed
    // slate-blue palette unrelated to the app theme, which reads as a
    // second, mismatched surface for the same navigation chrome. Building
    // the sidebar's colors from this scaffold's ColorScheme — using the
    // same `surfaceContainer` token the rail/navbar already resolve to —
    // keeps all three form factors on one palette (spec: one UX design for
    // all apps).
    final colorScheme = Theme.of(context).colorScheme;
    final sidebarColors = SidebarColorConfig(
      sidebarBackground: colorScheme.surfaceContainer,
      sidebarBorder: colorScheme.outlineVariant,
      categoryHeaderText: colorScheme.onSurfaceVariant,
      menuItemText: colorScheme.onSurfaceVariant,
      menuItemHover: colorScheme.surfaceContainerHighest,
      menuItemActive: colorScheme.primary,
      // Not `onPrimary`: the active row's background is only a low-alpha
      // tint of `primary` over the dark surface (see SidebarMenu's
      // `_buildMenuItem`), not a solid `primary` fill — `onPrimary` is
      // tuned for contrast against a solid fill and reads as dim/illegible
      // here. `onSurface` stays legible against the actual (mostly-surface)
      // background, matching the original design's white active label.
      menuItemActiveText: colorScheme.onSurface,
      scrollbarTrack: colorScheme.surfaceContainer,
      scrollbarThumb: colorScheme.outline,
      scrollbarThumbHover: colorScheme.onSurfaceVariant,
      logoBackground: colorScheme.surfaceContainerHigh,
      footerBackground: colorScheme.surfaceContainerHigh,
      footerText: colorScheme.onSurfaceVariant,
    );

    final categories = [
      MenuCategory(
        collapsible: false,
        items: destinations
            .map((d) => MenuItem(name: d.label, href: d.route, icon: d.icon))
            .toList(),
      ),
    ];

    return SidebarMenu(
      categories: categories,
      activePath: _isValidSelection ? destinations[selectedIndex].route : null,
      onItemTap: (item) {
        final index = destinations.indexWhere((d) => d.route == item.href);
        if (index >= 0) onSelect(index);
      },
      colorConfig: sidebarColors,
    );
  }
}
