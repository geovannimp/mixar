import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/mixer_page.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/library_filter_field.dart';
import 'package:gui_flutter/widgets/library/library_nav_row.dart';
import 'package:gui_flutter/widgets/library/library_source_header.dart';
import 'package:gui_flutter/widgets/mixer/deck_panel.dart';
import 'package:gui_flutter/widgets/mixer/library_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:panes/panes.dart';

import 'helpers/collection_tracks_override.dart';
import 'support/border_helpers.dart';
import 'support/mixar_material_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const collection = LibraryCollectionSummary(
    id: 'c1',
    name: 'samples',
    kind: 'folder',
    path: '/tmp/samples',
    trackCount: 0,
  );

  List<Override> overrides({List<LibraryCollectionSummary>? collections}) => [
    collectionsProvider.overrideWith(
      (ref) async => collections ?? [collection],
    ),
    overrideCollectionTracksValue(const []),
    historySessionsProvider.overrideWith((ref) async => const []),
    historyCanResumeProvider.overrideWith((ref) async => false),
    historySettingsBootstrapProvider.overrideWith((ref) {}),
    librarySettingsBootstrapProvider.overrideWith((ref) {}),
    appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
  ];

  Future<void> pumpSized(
    WidgetTester tester, {
    required Widget child,
    List<LibraryCollectionSummary>? collections,
    bool settle = true,
  }) async {
    final theme = MixarThemeData.dark();
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(collections: collections),
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: Scaffold(body: child),
        ),
      ),
    );
    if (settle) {
      await tester.pump();
    }
  }

  testWidgets('LibraryPanel builds MultiPane split', (tester) async {
    await pumpSized(tester, child: const LibraryPanel());
    await tester.pumpAndSettle();
    expect(find.byType(MultiPane), findsOneWidget);
    expect(find.byIcon(LucideIcons.libraryBig), findsOneWidget);
  });

  testWidgets('MixerPage builds MultiPane split', (tester) async {
    await pumpSized(tester, child: const MixerPage());
    await tester.pumpAndSettle();
    expect(find.byType(MultiPane), findsWidgets);
    expect(find.text('Load tracks to see waveforms.'), findsOneWidget);
  });

  testWidgets('a rebuilt MixerPage paints the split it last solved', (
    tester,
  ) async {
    final contentRow = find.byKey(const ValueKey('mixer-content-row'));
    final deck = find.byType(DeckPanel).first;

    await pumpSized(tester, child: const MixerPage());
    await tester.pumpAndSettle();
    final settledTop = tester.getRect(contentRow).top;
    final settledDeck = tester.getRect(deck);

    // Settings replaces the page in the shell, disposing it; Booth mounts a
    // fresh one in the same container. Its first painted frame must already
    // hold the split, not the pane defaults (`apply` lands after the frame), so
    // the pump is held to that frame on purpose; a settle follows each check.
    await pumpSized(tester, child: const SizedBox.shrink(), settle: false);
    await tester.pump();
    await pumpSized(tester, child: const MixerPage(), settle: false);
    expect(tester.getRect(contentRow).top, closeTo(settledTop, 0.5));
    // The inner row has its own solved widths (the centre column is pinned to
    // the mixer width, not its lane entry).
    expect(tester.getRect(deck).left, closeTo(settledDeck.left, 0.5));
    expect(tester.getRect(deck).width, closeTo(settledDeck.width, 0.5));

    await tester.pumpAndSettle();
    expect(tester.getRect(contentRow).top, closeTo(settledTop, 0.5));
    expect(tester.getRect(deck).width, closeTo(settledDeck.width, 0.5));
  });

  testWidgets('a MixerPage that gains height paints the solved split', (
    tester,
  ) async {
    final contentRow = find.byKey(const ValueKey('mixer-content-row'));

    // Reference: a page mounted straight at the final height.
    await pumpSized(
      tester,
      child: const SizedBox(
        height: 800,
        child: MixerPage(key: ValueKey('reference')),
      ),
      settle: false,
    );
    await tester.pumpAndSettle();
    final solvedTop = tester.getRect(contentRow).top;

    // The window can report zero height on the first layout (hidden, or still
    // being sized). Mounting the panes into that would paint the entry split
    // on the first real frame and snap afterwards.
    await pumpSized(
      tester,
      child: const SizedBox(
        height: 0,
        child: MixerPage(key: ValueKey('growing')),
      ),
      settle: false,
    );
    expect(contentRow, findsNothing);

    await pumpSized(
      tester,
      child: const SizedBox(
        height: 800,
        child: MixerPage(key: ValueKey('growing')),
      ),
      settle: false,
    );
    final firstFrameTop = tester.getRect(contentRow).top;
    expect(firstFrameTop, closeTo(solvedTop, 0.5));

    await tester.pumpAndSettle();
    expect(tester.getRect(contentRow).top, closeTo(firstFrameTop, 0.5));
  });

  testWidgets('source header and track toolbar share the 48 px header height', (
    tester,
  ) async {
    await pumpSized(tester, child: const LibraryPanel());
    await tester.pumpAndSettle();

    final sourceHeader = find.byType(LibrarySourceHeader);
    final toolbar = find.byKey(kLibraryToolbarKey);
    expect(sourceHeader, findsOneWidget);
    expect(toolbar, findsOneWidget);
    expect(tester.getSize(sourceHeader).height, kLibraryHeaderHeight);
    expect(tester.getSize(toolbar).height, kLibraryHeaderHeight);

    final sourceHeaderBox = find
        .descendant(of: sourceHeader, matching: find.byType(DecoratedBox))
        .first;
    expect(
      borderOf(tester, sourceHeaderBox).bottom.color,
      borderOf(tester, toolbar).bottom.color,
      reason: 'source header and toolbar bottom borders must match',
    );
    expect(
      borderOf(tester, toolbar).bottom.width,
      MixarThemeData.dark().style.borderWidth,
      reason: 'the toolbar border uses the theme hairline width',
    );
  });

  testWidgets('a focus step moves the outline onto the sidebar cursor', (
    tester,
  ) async {
    await pumpSized(tester, child: const LibraryPanel());
    await tester.pumpAndSettle();
    final theme = MixarThemeData.dark();
    final row = find.ancestor(
      of: find.text('samples'),
      matching: find.byType(LibraryNavRow),
    );
    expect(row, findsOneWidget);
    final rowBox = find
        .descendant(of: row, matching: find.byType(DecoratedBox))
        .first;

    expect(fillOf(tester, rowBox), theme.colors.selection);
    expect(
      (tester.widget<DecoratedBox>(rowBox).decoration as BoxDecoration).border,
      isNull,
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LibraryPanel)),
    );
    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.sidebar);
    await tester.pumpAndSettle();

    expect(borderOf(tester, rowBox).top.color, theme.colors.primary);
    expect(borderOf(tester, rowBox).top.width, 2);
    expect(fillOf(tester, rowBox), theme.colors.selection);

    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.trackList);
    await tester.pumpAndSettle();
    expect(
      (tester.widget<DecoratedBox>(rowBox).decoration as BoxDecoration).border,
      isNull,
    );
    expect(fillOf(tester, rowBox), theme.colors.selection);
  });

  testWidgets('the sidebar cursor scrolls its row into view', (tester) async {
    // Far more collections than the sidebar can show, so the cursor can leave
    // the fold.
    final many = [
      for (var i = 0; i < 40; i++)
        LibraryCollectionSummary(
          id: 'c$i',
          name: 'col $i',
          kind: 'folder',
          trackCount: 0,
        ),
    ];
    await pumpSized(tester, child: const LibraryPanel(), collections: many);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LibraryPanel)),
    );
    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.sidebar);

    // Walk the cursor one row at a time, the way the rotary does, until the row
    // it lands on is past the fold.
    for (var i = 1; i <= 20; i++) {
      container.read(selectedCollectionIdProvider.notifier).set('c$i');
      await tester.pumpAndSettle();
    }

    // The cursor's row is inside the viewport, and the list scrolled to get it
    // there rather than leaving it below the fold.
    final col20Row = find.descendant(
      of: find.byType(LibraryNavRow),
      matching: find.text('col 20'),
    );
    final rowTop = tester.getTopLeft(col20Row).dy;
    expect(rowTop, greaterThanOrEqualTo(0));
    expect(rowTop, lessThan(tester.view.physicalSize.height));
    final scroller = tester
        .state<ScrollableState>(
          find.ancestor(of: col20Row, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(scroller.pixels, greaterThan(0));
  });

  testWidgets('the filter field border turns primary while focused', (
    tester,
  ) async {
    await pumpSized(tester, child: const LibraryPanel());
    await tester.pumpAndSettle();

    final theme = MixarThemeData.dark();
    Finder fieldBox(Color borderColor) => find.descendant(
      of: find.byType(LibraryFilterField),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color == theme.colors.background &&
            ((w.decoration as BoxDecoration).border?.top.color == borderColor),
      ),
    );

    expect(fieldBox(theme.colors.border), findsOneWidget);
    expect(fieldBox(theme.colors.primary), findsNothing);

    await tester.tap(find.byType(MixarInput));
    await tester.pumpAndSettle();

    expect(fieldBox(theme.colors.primary), findsOneWidget);
    expect(fieldBox(theme.colors.border), findsNothing);
  });
}
