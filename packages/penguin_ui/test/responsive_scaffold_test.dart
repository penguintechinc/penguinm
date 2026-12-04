import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penguin_ui/penguin_ui.dart';

void main() {
  group('ResponsiveScaffold', () {
    final destinations = [
      const NavigationDestinationSpec(
        route: '/home',
        label: 'Home',
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
      ),
      const NavigationDestinationSpec(
        route: '/search',
        label: 'Search',
        icon: Icons.search_outlined,
        selectedIcon: Icons.search,
      ),
    ];

    testWidgets('phone form factor renders NavigationBar', (tester) async {
      tester.view.physicalSize = const Size(599, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selectedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return ResponsiveScaffold(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onSelect: (index) {
                  setState(() => selectedIndex = index);
                },
                body: const Text('Body'),
              );
            },
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(SidebarMenu), findsNothing);
    });

    testWidgets('phone form factor onSelect is called on navigation', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(599, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selectedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return ResponsiveScaffold(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onSelect: (index) {
                  setState(() => selectedIndex = index);
                },
                body: Text('Body $selectedIndex'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(find.text('Body 1'), findsOneWidget);
    });

    testWidgets('tablet form factor renders NavigationRail', (tester) async {
      tester.view.physicalSize = const Size(700, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selectedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return ResponsiveScaffold(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onSelect: (index) {
                  setState(() => selectedIndex = index);
                },
                body: const Text('Body'),
              );
            },
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(SidebarMenu), findsNothing);
    });

    testWidgets('tablet form factor onSelect is called on navigation', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(700, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selectedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return ResponsiveScaffold(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onSelect: (index) {
                  setState(() => selectedIndex = index);
                },
                body: Text('Body $selectedIndex'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(find.text('Body 1'), findsOneWidget);
    });

    testWidgets('expanded form factor renders SidebarMenu', (tester) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selectedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return ResponsiveScaffold(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onSelect: (index) {
                  setState(() => selectedIndex = index);
                },
                body: const Text('Body'),
              );
            },
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(SidebarMenu), findsOneWidget);
    });

    testWidgets('expanded form factor onSelect is called on navigation', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var selectedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return ResponsiveScaffold(
                destinations: destinations,
                selectedIndex: selectedIndex,
                onSelect: (index) {
                  setState(() => selectedIndex = index);
                },
                body: Text('Body $selectedIndex'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(find.text('Body 1'), findsOneWidget);
    });

    testWidgets('expanded form factor renders detail pane when provided', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: ResponsiveScaffold(
            destinations: destinations,
            selectedIndex: 0,
            onSelect: (_) {},
            body: const Text('Body'),
            detail: const Text('Detail'),
          ),
        ),
      );

      expect(find.text('Detail'), findsOneWidget);
    });
  });

  group('ResponsiveScaffold destination counts and single Scaffold', () {
    const phoneSize = Size(390, 844);
    const tabletSize = Size(768, 1024);
    const expandedSize = Size(1200, 800);

    const threeDestinations = [
      NavigationDestinationSpec(
        route: '/home',
        label: 'Home',
        icon: Icons.home_outlined,
        selectedIcon: Icons.home,
      ),
      NavigationDestinationSpec(
        route: '/search',
        label: 'Search',
        icon: Icons.search_outlined,
        selectedIcon: Icons.search,
      ),
      NavigationDestinationSpec(
        route: '/settings',
        label: 'Settings',
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
      ),
    ];

    final viewports = <({String name, Size size, bool showsDetail})>[
      (name: 'phone', size: phoneSize, showsDetail: false),
      (name: 'tablet', size: tabletSize, showsDetail: false),
      (name: 'expanded', size: expandedSize, showsDetail: true),
    ];

    Future<void> pumpScaffold(
      WidgetTester tester, {
      required Size size,
      required List<NavigationDestinationSpec> destinations,
      int selectedIndex = 0,
      ValueChanged<int>? onSelect,
      Widget? body,
      Widget? detail,
      PreferredSizeWidget? appBar,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: ResponsiveScaffold(
            destinations: destinations,
            selectedIndex: selectedIndex,
            onSelect: onSelect ?? (_) {},
            appBar: appBar,
            body: body ?? const Text('Body'),
            detail: detail,
          ),
        ),
      );
    }

    for (final viewport in viewports) {
      for (final count in [0, 1]) {
        testWidgets('${viewport.name} (${viewport.size.width.toInt()}x'
            '${viewport.size.height.toInt()}) with $count destination(s) '
            'omits nav chrome and renders single Scaffold', (tester) async {
          final subset = threeDestinations.take(count).toList();
          late bool bodyScaffoldHasAppBar;

          await pumpScaffold(
            tester,
            size: viewport.size,
            destinations: subset,
            appBar: AppBar(title: const Text('Top Bar')),
            body: Builder(
              builder: (context) {
                bodyScaffoldHasAppBar = Scaffold.of(context).hasAppBar;
                return const Text('Body Content');
              },
            ),
            detail: const Text('Detail Pane'),
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(Scaffold), findsOneWidget);
          expect(bodyScaffoldHasAppBar, isTrue);
          expect(find.byType(NavigationBar), findsNothing);
          expect(find.byType(NavigationRail), findsNothing);
          expect(find.byType(SidebarMenu), findsNothing);
          expect(find.text('Top Bar'), findsOneWidget);
          expect(find.text('Body Content'), findsOneWidget);
          expect(
            find.text('Detail Pane'),
            viewport.showsDetail ? findsOneWidget : findsNothing,
          );
        });
      }
    }

    testWidgets(
      'phone (390x844) with >= 2 destinations renders single Scaffold, '
      'NavigationBar, appBar, and fires onSelect',
      (tester) async {
        tester.view.physicalSize = phoneSize;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var selectedIndex = 0;
        final tappedIndices = <int>[];
        late bool bodyScaffoldHasAppBar;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                return ResponsiveScaffold(
                  destinations: threeDestinations,
                  selectedIndex: selectedIndex,
                  onSelect: (index) {
                    tappedIndices.add(index);
                    setState(() => selectedIndex = index);
                  },
                  appBar: AppBar(title: const Text('Phone AppBar')),
                  body: Builder(
                    builder: (context) {
                      bodyScaffoldHasAppBar = Scaffold.of(context).hasAppBar;
                      return Text('Body $selectedIndex');
                    },
                  ),
                  detail: const Text('Detail Pane'),
                );
              },
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsOneWidget);
        expect(bodyScaffoldHasAppBar, isTrue);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(SidebarMenu), findsNothing);
        expect(find.text('Phone AppBar'), findsOneWidget);
        expect(find.text('Body 0'), findsOneWidget);
        expect(find.text('Detail Pane'), findsNothing);

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        expect(tappedIndices, [2]);
        expect(find.text('Body 2'), findsOneWidget);
      },
    );

    testWidgets(
      'tablet (768x1024) with >= 2 destinations renders single Scaffold, '
      'NavigationRail, appBar, and fires onSelect',
      (tester) async {
        tester.view.physicalSize = tabletSize;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var selectedIndex = 0;
        final tappedIndices = <int>[];
        late bool bodyScaffoldHasAppBar;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                return ResponsiveScaffold(
                  destinations: threeDestinations,
                  selectedIndex: selectedIndex,
                  onSelect: (index) {
                    tappedIndices.add(index);
                    setState(() => selectedIndex = index);
                  },
                  appBar: AppBar(title: const Text('Tablet AppBar')),
                  body: Builder(
                    builder: (context) {
                      bodyScaffoldHasAppBar = Scaffold.of(context).hasAppBar;
                      return Text('Body $selectedIndex');
                    },
                  ),
                  detail: const Text('Detail Pane'),
                );
              },
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsOneWidget);
        expect(bodyScaffoldHasAppBar, isTrue);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(SidebarMenu), findsNothing);
        expect(find.text('Tablet AppBar'), findsOneWidget);
        expect(find.text('Body 0'), findsOneWidget);
        expect(find.text('Detail Pane'), findsNothing);

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        expect(tappedIndices, [2]);
        expect(find.text('Body 2'), findsOneWidget);
      },
    );

    testWidgets(
      'expanded (1200x800) with >= 2 destinations renders single Scaffold, '
      'SidebarMenu, appBar, detail, and fires onSelect',
      (tester) async {
        tester.view.physicalSize = expandedSize;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var selectedIndex = 0;
        final tappedIndices = <int>[];
        late bool bodyScaffoldHasAppBar;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                return ResponsiveScaffold(
                  destinations: threeDestinations,
                  selectedIndex: selectedIndex,
                  onSelect: (index) {
                    tappedIndices.add(index);
                    setState(() => selectedIndex = index);
                  },
                  appBar: AppBar(title: const Text('Expanded AppBar')),
                  body: Builder(
                    builder: (context) {
                      bodyScaffoldHasAppBar = Scaffold.of(context).hasAppBar;
                      return Text('Body $selectedIndex');
                    },
                  ),
                  detail: const SizedBox(
                    width: 300,
                    child: Text('Detail Pane'),
                  ),
                );
              },
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsOneWidget);
        expect(bodyScaffoldHasAppBar, isTrue);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(SidebarMenu), findsOneWidget);
        expect(find.text('Expanded AppBar'), findsOneWidget);
        expect(find.text('Body 0'), findsOneWidget);
        expect(find.text('Detail Pane'), findsOneWidget);
        expect(
          tester.widget<SidebarMenu>(find.byType(SidebarMenu)).activePath,
          '/home',
        );

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();

        expect(tappedIndices, [2]);
        expect(find.text('Body 2'), findsOneWidget);
        expect(
          tester.widget<SidebarMenu>(find.byType(SidebarMenu)).activePath,
          '/settings',
        );
      },
    );

    for (final invalidIndex in [-1, 5]) {
      testWidgets('phone (390x844) bounds-checks out-of-bounds selectedIndex '
          '($invalidIndex) with >= 2 destinations', (tester) async {
        await pumpScaffold(
          tester,
          size: phoneSize,
          destinations: threeDestinations,
          selectedIndex: invalidIndex,
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsOneWidget);
        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 0);
      });

      testWidgets(
        'tablet (768x1024) passes null for out-of-bounds selectedIndex '
        '($invalidIndex) with >= 2 destinations',
        (tester) async {
          await pumpScaffold(
            tester,
            size: tabletSize,
            destinations: threeDestinations,
            selectedIndex: invalidIndex,
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(Scaffold), findsOneWidget);
          final rail = tester.widget<NavigationRail>(
            find.byType(NavigationRail),
          );
          expect(rail.selectedIndex, isNull);
        },
      );

      testWidgets(
        'expanded (1200x800) passes null activePath for out-of-bounds '
        'selectedIndex ($invalidIndex) with >= 2 destinations',
        (tester) async {
          await pumpScaffold(
            tester,
            size: expandedSize,
            destinations: threeDestinations,
            selectedIndex: invalidIndex,
          );

          expect(tester.takeException(), isNull);
          expect(find.byType(Scaffold), findsOneWidget);
          final sidebar = tester.widget<SidebarMenu>(find.byType(SidebarMenu));
          expect(sidebar.activePath, isNull);
        },
      );

      for (final viewport in viewports) {
        for (final count in [0, 1]) {
          testWidgets(
            '${viewport.name} with $count destination(s) ignores out-of-bounds '
            'selectedIndex ($invalidIndex)',
            (tester) async {
              await pumpScaffold(
                tester,
                size: viewport.size,
                destinations: threeDestinations.take(count).toList(),
                selectedIndex: invalidIndex,
              );

              expect(tester.takeException(), isNull);
              expect(find.byType(Scaffold), findsOneWidget);
            },
          );
        }
      }
    }
  });
}
