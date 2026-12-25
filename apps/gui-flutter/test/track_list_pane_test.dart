import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/focused_load.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/meta_pill.dart';
import 'package:gui_flutter/widgets/library/track_artwork_thumb.dart';
import 'package:gui_flutter/widgets/library/track_dock_details_line.dart';
import 'package:gui_flutter/widgets/library/track_list_pane.dart';
import 'package:gui_flutter/widgets/library/track_list_row.dart';
import 'package:gui_flutter/widgets/library/track_reorder_handle.dart';
import 'package:gui_flutter/widgets/library/trailing_meta.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silky_scroll/silky_scroll.dart';

import 'helpers/collection_tracks_override.dart';
import 'support/border_helpers.dart';
import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';
import 'support/row_drag.dart';

/// The row element whose text is [label], for the row-height assertions.
Finder rowByText(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(TrackListRow));

/// Longer than any comfortable row's pill area at the widths the row tests
/// pump, so the comment has to be cut to be shown at all.
const longComment =
    'Peak-time weapon: drops hard after the second break, keep the filter '
    'closed until the vocal comes back in. Classic house, 1998, white '
    'label — drop it on the A-side and let the loop ride.';

LibraryTrackSummary demoTrack({
  String? artist,
  double? bpm,
  String? key,
  int? rating,
  int? energy,
  LibraryColorLabel? colorLabel,
  int? durationMs,
}) {
  return LibraryTrackSummary(
    id: 't1',
    displayName: 'Demo Track',
    title: 'Demo Track',
    artist: artist,
    bpm: bpm,
    key: key,
    rating: rating,
    energy: energy,
    colorLabel: colorLabel,
    durationMs: durationMs,
    path: '/tmp/samples/demo.wav',
  );
}

/// Entry ids in row order, for matching what the list shows to a write.
List<String?> entryIdsOf(List<LibraryTrackSummary> tracks) => [
  for (final row in tracks) row.entryId,
];

/// One row of a sortable playlist: unique entry id, track id reused by none.
LibraryTrackSummary playlistEntry(String id, String title) {
  return LibraryTrackSummary(
    id: id,
    entryId: 'entry-$id',
    displayName: title,
    title: title,
    path: '/tmp/set/$id.flac',
  );
}

void expectStarGlyph(Finder rating, {String? reason}) {
  expect(
    find.descendant(of: rating, matching: find.byIcon(LucideIcons.star)),
    findsOneWidget,
    reason: reason,
  );
}

Finder widgetSemanticsLabel(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

Finder widgetSemanticsLabelMatching(RegExp pattern) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label != null &&
      pattern.hasMatch(w.properties.label!),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const collection = LibraryCollectionSummary(
    id: 'c1',
    name: 'samples',
    kind: 'folder',
    path: '/tmp/samples',
    trackCount: 1,
  );
  const sortablePlaylist = LibraryCollectionSummary(
    id: 'p1',
    name: 'Set',
    kind: 'playlist',
    sortable: true,
    trackCount: 2,
  );
  const track = LibraryTrackSummary(
    id: 't1',
    displayName: 'Demo Track',
    artist: 'Artist',
    title: 'Demo Track',
    bpm: 128,
    key: '8A',
    durationMs: 180000,
    path: '/tmp/samples/demo.wav',
  );
  const trackB = LibraryTrackSummary(
    id: 't2',
    displayName: 'Other Track',
    title: 'Other Track',
    bpm: 90,
    key: '3B',
    path: '/tmp/samples/other.wav',
  );
  const keyedTrack = LibraryTrackSummary(
    id: 't3',
    displayName: 'Keyed Track',
    title: 'Keyed Track',
    key: '8A',
    path: '/tmp/samples/keyed.wav',
  );

  var pumpCount = 0;

  Future<ProviderContainer> pumpList(
    WidgetTester tester, {
    List<LibraryTrackSummary> tracks = const [track],
    LibraryCollectionSummary activeCollection = collection,
    double width = 900,
    double height = 600,

    /// Stubs the engine transport to null so a load short-circuits instead of
    /// reaching the bridge. Lets a test observe which deck a load targeted.
    bool stubEngine = false,

    /// Saved visible-field selection; null keeps today's row.
    List<LibraryRowFieldSetting>? rowFields,

    /// Render inside the narrow content-page scope (48/72 rows + narrow chrome).
    bool narrow = false,
  }) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    final theme = MixarThemeData.light();
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        // A fresh key per pump: `pumpWidget` otherwise reuses the container,
        // so a second call in the same test would keep the first call's
        // overrides and the session-only density override.
        key: ValueKey(pumpCount++),
        overrides: [
          collectionsProvider.overrideWith((ref) async => [activeCollection]),
          overrideCollectionTracksValue(tracks),
          appSettingsProvider.overrideWith(
            (ref) async => rowFields == null
                ? defaultAppSettings()
                : copyAppSettings(
                    defaultAppSettings(),
                    libraryRowFields: rowFields,
                  ),
          ),
          if (stubEngine)
            engineTransportProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: Scaffold(
            body: SizedBox(
              width: width,
              height: height,
              child: LibraryLayoutScope(
                narrow: narrow,
                child: const TrackListPane(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(TrackListPane)),
    );
  }

  /// Pump the real [CollectionTracks] notifier over [transport], so a reorder
  /// exercises the optimistic update and the write.
  Future<ProviderContainer> pumpReorderablePlaylist(
    WidgetTester tester,
    FakeLibraryTransport transport,
  ) async {
    final theme = MixarThemeData.light();
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionsProvider.overrideWith(
            (ref) async => transport.collections,
          ),
          libraryTransportProvider.overrideWith((ref) async => transport),
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: const Scaffold(body: TrackListPane()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TrackListPane)),
    );
    await container.read(collectionTracksProvider.future);
    return container;
  }

  testWidgets('row drag attaches after engine starts without changing '
      'collection', (tester) async {
    final container = await pumpList(tester);
    expect(find.text('Demo Track'), findsOneWidget);
    expect(rowDragSources(), findsNothing);

    container.read(engineUiProvider.notifier).setRunning(true);
    await tester.pumpAndSettle();

    expect(rowDragSources(), findsWidgets);
  });

  testWidgets('MIDI focus survives analysis-state row rebuild', (tester) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);

    container.read(focusedTrackRowIndexProvider.notifier).navigate(1);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);

    container.read(analyzingTrackIdsProvider.notifier).add(track.id);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);
  });

  testWidgets('the cursor tint follows the pane that owns focus', (
    tester,
  ) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);
    final theme = MixarThemeData.light();
    Color rowColor(int index) => fillOf(
      tester,
      find
          .descendant(
            of: find.byType(TrackListRow).at(index),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );

    // The list owns focus on open, so its cursor wears the brand tint.
    expect(
      container.read(libraryFocusZoneProvider),
      LibraryFocusZone.trackList,
    );
    expect(rowColor(0), libraryListSelectedRowColor(theme));

    // A focus step to the sidebar dims the cursor here instead.
    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.sidebar);
    await tester.pump();
    expect(rowColor(0), libraryListCursorRowColor(theme));

    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.trackList);
    await tester.pump();
    expect(rowColor(0), libraryListSelectedRowColor(theme));
  });

  testWidgets('a focus step hands keyboard focus to the list', (tester) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);
    // Whether the node holding keyboard focus sits inside the list pane.
    bool listHasKeyboardFocus() {
      final context = tester.binding.focusManager.primaryFocus?.context;
      return context != null &&
          context.findAncestorWidgetOfExactType<TrackListPane>() != null;
    }

    tester.binding.focusManager.primaryFocus?.unfocus();
    await tester.pump();
    expect(listHasKeyboardFocus(), isFalse);

    // Step away and back: the list starts focused, so stepping back is the only
    // transition that can hand it the keys.
    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.sidebar);
    await tester.pump();
    expect(listHasKeyboardFocus(), isFalse);

    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.trackList);
    await tester.pump();
    expect(listHasKeyboardFocus(), isTrue);

    // Focus moving to the sidebar gives the keys away.
    container
        .read(libraryFocusZoneProvider.notifier)
        .set(LibraryFocusZone.sidebar);
    await tester.pump();
    expect(listHasKeyboardFocus(), isFalse);
  });

  testWidgets('publishes the focused row payload for controller load', (
    tester,
  ) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);

    // The row the list starts on, published for MIDI "load focused row".
    expect(
      container.read(focusedTrackPayloadProvider).payload,
      payloadFromListTrack(track, inLibrary: true),
    );

    container.read(focusedTrackRowIndexProvider.notifier).navigate(1);
    await tester.pump();
    expect(
      container.read(focusedTrackPayloadProvider).payload,
      payloadFromListTrack(trackB, inLibrary: true),
    );
  });

  testWidgets(
    'energy joins the details line and card second line with a flame icon',
    (tester) async {
      const trackBWithColumns = LibraryTrackSummary(
        id: 't2',
        displayName: 'Other Track',
        title: 'Other Track',
        bpm: 90,
        key: '3B',
        rating: 3,
        colorLabel: LibraryColorLabel.blue,
        durationMs: 120000,
        path: '/tmp/samples/other.wav',
      );
      final container = await pumpList(
        tester,
        tracks: [
          demoTrack(
            bpm: 128,
            key: '8A',
            rating: 4,
            colorLabel: LibraryColorLabel.orange,
            durationMs: 180000,
            energy: 7,
          ),
          trackBWithColumns,
        ],
      );
      for (final density in [
        LibraryRowDensity.comfortable,
        LibraryRowDensity.compact,
      ]) {
        container.read(libraryRowDensityOverrideProvider.notifier).set(density);
        await tester.pumpAndSettle();
        expect(find.text('Energy'), findsNothing);
        final demoRow = rowByText('Demo Track');
        final otherRow = rowByText('Other Track');
        final level = find.descendant(of: demoRow, matching: find.text('7'));
        expect(level, findsOneWidget);
        expect(
          find.descendant(
            of: demoRow,
            matching: find.byIcon(LucideIcons.flame),
          ),
          findsOneWidget,
        );
        if (density == LibraryRowDensity.comfortable) {
          expect(
            find.descendant(
              of: demoRow,
              matching: find.byType(TrackDockDetailsLine),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: otherRow,
              matching: find.byIcon(LucideIcons.flame),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: otherRow, matching: find.text('—')),
            findsNothing,
          );
        } else {
          expect(
            find.descendant(
              of: otherRow,
              matching: find.byIcon(LucideIcons.flame),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: otherRow, matching: find.text('—')),
            findsOneWidget,
          );
        }
      }

      container
          .read(libraryRowDensityOverrideProvider.notifier)
          .set(LibraryRowDensity.cards);
      await tester.pumpAndSettle();
      expect(find.text('Energy'), findsNothing);
      expect(find.text('Energy 7'), findsNothing);
      final card = find.byType(TrackListCard).first;
      expect(
        find.descendant(of: card, matching: find.text('7')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.byIcon(LucideIcons.flame)),
        findsOneWidget,
      );
    },
  );

  testWidgets('narrow comfortable rows show energy with a flame icon', (
    tester,
  ) async {
    await pumpList(
      tester,
      width: 480,
      narrow: true,
      tracks: [demoTrack(artist: 'Artist', durationMs: 180000, energy: 7)],
    );
    final row = rowByText('Demo Track');
    expect(
      find.descendant(of: row, matching: find.byIcon(LucideIcons.flame)),
      findsOneWidget,
    );
    expect(find.descendant(of: row, matching: find.text('7')), findsOneWidget);
    expect(find.text('Energy 7'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == 'Energy' &&
            w.properties.value == '7 out of 10',
      ),
      findsOneWidget,
    );
  });

  testWidgets('manual order hides an empty energy cell in compact rows', (
    tester,
  ) async {
    final container = await pumpList(
      tester,
      activeCollection: sortablePlaylist,
    );
    container
        .read(libraryRowDensityOverrideProvider.notifier)
        .set(LibraryRowDensity.compact);
    await tester.pumpAndSettle();
    final emptyCell = find.descendant(
      of: rowByText('Demo Track'),
      matching: find.text('—'),
    );
    container
        .read(librarySortProvider.notifier)
        .select(LibrarySortField.energy);
    await tester.pumpAndSettle();
    expect(emptyCell, findsOneWidget);

    container
        .read(playlistManualOrderProvider.notifier)
        .setManual(manual: true);
    await tester.pumpAndSettle();
    expect(emptyCell, findsNothing);
  });

  testWidgets('right-click on a track row opens the actions menu', (
    tester,
  ) async {
    await pumpList(tester);

    await tester.tap(find.text('Demo Track'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Load to deck'), findsOneWidget);
  });

  testWidgets('arrow keys move the focused row and clamp at both ends', (
    tester,
  ) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);
    // Clicking a row grants the list keyboard focus, which is what the arrow
    // keys then drive.
    await tester.tap(find.text('Demo Track'));
    await tester.pumpAndSettle();
    expect(container.read(focusedTrackRowIndexProvider), 0);

    // End jumps to the last row.
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);
    // End again is a no-op rather than a wrap.
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);
  });

  testWidgets('clicking a row focuses it', (tester) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);
    await tester.tap(find.text('Other Track'));
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);
  });

  testWidgets('Enter loads the focused row to deck A, Shift+Enter to deck B', (
    tester,
  ) async {
    // The only observable seam is the per-deck in-flight counter: the engine
    // transport is an opaque bridge object, so a null engine is stubbed in and
    // the load short-circuits after recording which deck it targeted. That
    // still proves the index was in range — an out-of-range row returns before
    // touching the counter at all.
    final container = await pumpList(
      tester,
      tracks: const [track, trackB],
      stubEngine: true,
    );

    final loadedDecks = <int>[];
    container.listen(deckLoadInFlightProvider, (_, next) {
      for (final deckId in next.keys) {
        if (!loadedDecks.contains(deckId)) {
          loadedDecks.add(deckId);
        }
      }
    });

    // Focus the second row, so a regression that loads index 0 is caught.
    await tester.tap(find.text('Other Track'));
    await tester.pumpAndSettle();
    expect(container.read(focusedTrackRowIndexProvider), 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(loadedDecks, [0], reason: 'Enter should load deck A');

    loadedDecks.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(loadedDecks, [1], reason: 'Shift+Enter should load deck B');
  });

  testWidgets('the sort menu reorders the list', (tester) async {
    final container = await pumpList(tester, tracks: const [track, trackB]);
    expect(
      container.read(libraryTableTracksProvider).asData!.value.first.id,
      't1',
    );

    Finder sortOption(String label) => find.descendant(
      of: find.byType(MixarMenuItem),
      matching: find.text(label),
    );

    await tester.tap(find.bySemanticsLabel(RegExp('Sort tracks')));
    await tester.pumpAndSettle();
    expect(find.text('Ascending'), findsNothing);
    expect(find.text('Descending'), findsNothing);
    await tester.tap(sortOption('BPM'));
    await tester.pumpAndSettle();

    // 90 < 128, so the ascending default puts track B first.
    var sorted = container.read(libraryTableTracksProvider).asData!.value;
    expect(sorted.map((t) => t.id), ['t2', 't1']);
    expect(find.text('Other Track'), findsOneWidget);
    // Arrow points the way the list reads: A→Z / low→high is ↓, Z→A is ↑.
    final sortButton = find.bySemanticsLabel(RegExp('Sort tracks'));
    expect(
      find.descendant(
        of: sortButton,
        matching: find.byIcon(LucideIcons.arrowDown),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sortButton,
        matching: find.byIcon(LucideIcons.arrowUp),
      ),
      findsNothing,
    );

    // Second click on the active field flips direction, like a column header.
    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    await tester.tap(sortOption('BPM'));
    await tester.pumpAndSettle();
    sorted = container.read(libraryTableTracksProvider).asData!.value;
    expect(sorted.map((t) => t.id), ['t1', 't2']);
    expect(
      find.descendant(
        of: sortButton,
        matching: find.byIcon(LucideIcons.arrowUp),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sortButton,
        matching: find.byIcon(LucideIcons.arrowDown),
      ),
      findsNothing,
    );
  });

  testWidgets('the dock layout switch changes layout for the session', (
    tester,
  ) async {
    final container = await pumpList(tester);
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );
    expect(
      tester.getSize(find.byType(TrackListRow)).height,
      LibraryRowDensity.comfortable.heightFor(narrow: false),
    );

    await tester.tap(find.bySemanticsLabel('Compact rows'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.compact,
    );
    expect(
      tester.getSize(find.byType(TrackListRow)).height,
      LibraryRowDensity.compact.heightFor(narrow: false),
    );

    await tester.tap(find.bySemanticsLabel('Cards'));
    await tester.pumpAndSettle();
    expect(container.read(libraryRowDensityProvider), LibraryRowDensity.cards);
    expect(find.byType(TrackListCard), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Comfortable rows'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );
  });

  testWidgets(
    'the layout switch is session-local and does not write settings',
    (tester) async {
      final container = await pumpList(tester);
      final saved = container.read(appSettingsProvider).asData!.value;

      await tester.tap(find.bySemanticsLabel('Compact rows'));
      await tester.pumpAndSettle();

      expect(
        container.read(libraryRowDensityOverrideProvider),
        LibraryRowDensity.compact,
      );
      expect(
        container.read(libraryRowDensitySettingProvider),
        LibraryRowDensity.comfortable,
      );
      expect(
        container.read(appSettingsProvider).asData!.value.libraryRowDensity,
        saved.libraryRowDensity,
      );
    },
  );

  testWidgets('narrow layout button toggles compact and comfortable only', (
    tester,
  ) async {
    final container = await pumpList(tester, width: 480, narrow: true);
    expect(find.bySemanticsLabel('Toggle row layout'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Toggle row layout'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.compact,
    );
    await tester.tap(find.bySemanticsLabel('Toggle row layout'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );
  });

  testWidgets('all layouts show the same track identity, tempo and key', (
    tester,
  ) async {
    for (final density in LibraryRowDensity.values) {
      final container = await pumpList(tester);
      container.read(libraryRowDensityOverrideProvider.notifier).set(density);
      await tester.pumpAndSettle();

      expect(find.text('Demo Track'), findsOneWidget, reason: density.name);
      expect(find.text('128.0'), findsOneWidget, reason: density.name);
      expect(
        find.text(formatDeckKey(track.key!, KeyDisplayMode.musical)),
        findsOneWidget,
        reason: density.name,
      );
      expect(find.text('Artist'), findsOneWidget, reason: density.name);
    }
  });

  testWidgets('comfortable dock rows show fields as an icon details line', (
    tester,
  ) async {
    await pumpList(
      tester,
      width: 1600,
      rowFields: const [
        LibraryRowFieldSetting.album,
        LibraryRowFieldSetting.genre,
        LibraryRowFieldSetting.year,
        LibraryRowFieldSetting.trackNumber,
        LibraryRowFieldSetting.discNumber,
        LibraryRowFieldSetting.comment,
        LibraryRowFieldSetting.isrc,
        LibraryRowFieldSetting.duration,
        LibraryRowFieldSetting.rating,
        LibraryRowFieldSetting.color,
        LibraryRowFieldSetting.bpm,
        LibraryRowFieldSetting.key,
      ],
      tracks: const [
        LibraryTrackSummary(
          id: 't1',
          displayName: 'Demo Track',
          title: 'Demo Track',
          artist: 'Artist',
          album: 'Album',
          genre: 'Genre',
          year: 1998,
          trackNumber: 7,
          discNumber: 2,
          comment: 'opener',
          isrc: 'QZABC9800012',
          durationMs: 180000,
          rating: 4,
          colorLabel: LibraryColorLabel.orange,
          bpm: 128,
          key: '8A',
          path: '/tmp/samples/demo.wav',
        ),
      ],
    );

    final theme = MixarThemeData.light();
    final row = find.byType(TrackListRow);
    final details = find.byType(TrackDockDetailsLine);
    expect(
      find.descendant(of: row, matching: find.byType(MetaPill)),
      findsNothing,
    );
    for (final label in [
      'Demo Track',
      'Artist',
      'Album',
      'Genre',
      '1998',
      '7',
      '2',
      'opener',
      'QZABC9800012',
      '3:00',
      '128.0',
    ]) {
      expect(
        find.descendant(of: row, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }

    void expectStyle(TextStyle? style, Color color) {
      expect(style?.fontSize, 14);
      expect(style?.color, color);
    }

    final artist = find.descendant(of: details, matching: find.text('Artist'));
    final album = find.descendant(of: details, matching: find.text('Album'));
    expectStyle(tester.widget<Text>(artist).style, theme.colors.foreground);
    expectStyle(tester.widget<Text>(album).style, theme.colors.mutedForeground);

    final detailsCenter = tester.getCenter(artist).dy;
    final orderedTexts = [
      'Artist',
      'Album',
      'Genre',
      '1998',
      '7',
      '2',
      'opener',
      'QZABC9800012',
    ];
    for (final text in orderedTexts) {
      final finder = find.descendant(of: details, matching: find.text(text));
      expect(
        tester.getCenter(finder).dy,
        closeTo(detailsCenter, 0.5),
        reason: '$text shares the details line',
      );
    }
    for (var i = 1; i < orderedTexts.length; i++) {
      final previous = tester.getCenter(
        find.descendant(of: details, matching: find.text(orderedTexts[i - 1])),
      );
      final current = tester.getCenter(
        find.descendant(of: details, matching: find.text(orderedTexts[i])),
      );
      expect(current.dx, greaterThan(previous.dx), reason: orderedTexts[i]);
    }

    final icons = <IconData, String>{
      LucideIcons.discAlbum: 'Album',
      LucideIcons.tag: 'Genre',
      LucideIcons.calendar: 'Year',
      LucideIcons.hash: 'Track #',
      LucideIcons.disc3: 'Disc #',
      LucideIcons.messageSquareText: 'Comment',
      LucideIcons.barcode: 'ISRC',
    };
    final tooltips = tester
        .widgetList<AppTooltip>(
          find.descendant(of: details, matching: find.byType(AppTooltip)),
        )
        .map((tooltip) => tooltip.tip)
        .toList();
    expect(tooltips, icons.values.toList());
    final semanticsValues = {
      'Album': 'Album',
      'Genre': 'Genre',
      'Year': '1998',
      'Track #': '7',
      'Disc #': '2',
      'Comment': 'opener',
      'ISRC': 'QZABC9800012',
    };
    for (final entry in icons.entries) {
      final icon = find.descendant(
        of: details,
        matching: find.byIcon(entry.key),
      );
      expect(icon, findsOneWidget, reason: entry.value);
      final widget = tester.widget<Icon>(icon);
      expect(widget.size, 14);
      expect(widget.color, theme.colors.mutedForeground);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == entry.value &&
              w.properties.value == semanticsValues[entry.value],
        ),
        findsOneWidget,
        reason: entry.value,
      );
    }

    final albumIcon = find.descendant(
      of: details,
      matching: find.byIcon(LucideIcons.discAlbum),
    );
    final genreIcon = find.descendant(
      of: details,
      matching: find.byIcon(LucideIcons.tag),
    );
    expect(
      tester.getRect(albumIcon).left - tester.getRect(artist).right,
      closeTo(16, 0.5),
    );
    expect(
      tester.getRect(album).left - tester.getRect(albumIcon).right,
      closeTo(6, 0.5),
    );
    expect(
      tester.getRect(genreIcon).left - tester.getRect(album).right,
      closeTo(16, 0.5),
    );

    // Colour label stays after the title; length joins rating/BPM/key on the
    // right in that order.
    final title = find.descendant(of: row, matching: find.text('Demo Track'));
    final colorDot = find.descendant(
      of: row,
      matching: widgetSemanticsLabelMatching(
        RegExp('Colour Orange', caseSensitive: false),
      ),
    );
    expect(
      tester.getCenter(colorDot).dy,
      closeTo(tester.getCenter(title).dy, 1),
    );
    expect(
      tester.getRect(colorDot).left,
      greaterThan(tester.getRect(title).right),
    );
    final rating = find.descendant(
      of: row,
      matching: find.byIcon(LucideIcons.star),
    );
    final duration = find.descendant(of: row, matching: find.text('3:00'));
    final bpm = find.descendant(of: row, matching: find.text('128.0'));
    final key = find.descendant(
      of: row,
      matching: find.text(formatDeckKey('8A', KeyDisplayMode.musical)),
    );
    final isrc = find.descendant(
      of: details,
      matching: find.text('QZABC9800012'),
    );
    expect(
      tester.getCenter(duration).dx,
      greaterThan(tester.getCenter(rating).dx),
    );
    expect(
      tester.getCenter(bpm).dx,
      greaterThan(tester.getCenter(duration).dx),
    );
    expect(tester.getCenter(key).dx, greaterThan(tester.getCenter(bpm).dx));
    expect(
      tester.getRect(duration).left,
      greaterThan(tester.getRect(isrc).right),
    );

    expect(kRatingColumnWidth, 40);
    expect(kDurationColumnWidth, 56);
    expect(kBpmColumnWidth, 72);
    expect(kKeyColumnWidth, 44);
  });

  testWidgets(
    'dock details follow the saved field order and skip empty fields',
    (tester) async {
      await pumpList(
        tester,
        width: 1200,
        rowFields: const [
          LibraryRowFieldSetting.genre,
          LibraryRowFieldSetting.album,
          LibraryRowFieldSetting.duration,
          LibraryRowFieldSetting.trackNumber,
          LibraryRowFieldSetting.comment,
          LibraryRowFieldSetting.isrc,
          LibraryRowFieldSetting.rating,
          LibraryRowFieldSetting.bpm,
        ],
        tracks: const [
          LibraryTrackSummary(
            id: 't1',
            displayName: 'Demo Track',
            title: 'Demo Track',
            artist: 'Artist',
            album: 'Album',
            genre: 'Genre',
            year: 1998,
            trackNumber: 7,
            comment: 'Peak-time weapon',
            isrc: 'QZABC9800012',
            rating: 4,
            bpm: 128,
            durationMs: 180000,
            path: '/tmp/samples/demo.wav',
          ),
        ],
      );

      final details = find.byType(TrackDockDetailsLine);
      final ordered = [
        'Artist',
        'Genre',
        'Album',
        '7',
        'Peak-time weapon',
        'QZABC9800012',
      ];
      final dx = <double>[];
      for (final label in ordered) {
        final finder = find.descendant(of: details, matching: find.text(label));
        expect(finder, findsOneWidget, reason: label);
        dx.add(tester.getCenter(finder).dx);
      }
      expect(dx, orderedEquals([...dx]..sort()));
      expect(find.text('1998'), findsNothing);
      final row = find.byType(TrackListRow);
      final duration = find.descendant(of: row, matching: find.text('3:00'));
      expect(tester.getCenter(duration).dx, greaterThan(dx.last));
    },
  );

  testWidgets('compact keeps title and artist on one line with fixed columns', (
    tester,
  ) async {
    final container = await pumpList(tester, width: 1000);
    container
        .read(libraryRowDensityOverrideProvider.notifier)
        .set(LibraryRowDensity.compact);
    await tester.pumpAndSettle();

    final title = tester.getCenter(find.text('Demo Track'));
    final artist = tester.getCenter(find.text('Artist'));
    expect(artist.dx, greaterThan(title.dx));
    expect(artist.dy, closeTo(title.dy, 1.0));
    expect(find.text('•'), findsNothing);
    expect(find.text('Album'), findsNothing);
    expect(find.text('128.0'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
  });

  testWidgets('compact hides the metadata columns and keeps its fields', (
    tester,
  ) async {
    final container = await pumpList(
      tester,
      rowFields: const [
        LibraryRowFieldSetting.duration,
        LibraryRowFieldSetting.rating,
        LibraryRowFieldSetting.bpm,
        LibraryRowFieldSetting.key,
      ],
      tracks: [
        demoTrack(
          artist: 'Artist',
          bpm: 128,
          key: '8A',
          rating: 4,
          durationMs: 180000,
        ),
      ],
    );
    container
        .read(libraryRowDensityOverrideProvider.notifier)
        .set(LibraryRowDensity.compact);
    await tester.pumpAndSettle();

    expect(find.text('Artist'), findsOneWidget);
    expect(widgetSemanticsLabel('Rating 4 out of 5'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('128.0'), findsOneWidget);
  });

  testWidgets('cards show identity, tempo, key and selected-state border', (
    tester,
  ) async {
    final container = await pumpList(
      tester,
      width: 1321,
      tracks: [
        demoTrack(
          artist: 'Artist',
          bpm: 128,
          key: '8A',
          rating: 4,
          durationMs: 180000,
        ),
      ],
    );
    container
        .read(libraryRowDensityOverrideProvider.notifier)
        .set(LibraryRowDensity.cards);
    await tester.pumpAndSettle();

    final card = find.byType(TrackListCard).first;
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Demo Track')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Artist')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('3:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text(' · ')),
      findsOneWidget,
      reason: 'Cards keep the packed second line',
    );
    expect(find.byType(TrackDockDetailsLine), findsNothing);
    expect(
      find.descendant(of: card, matching: find.text('128.0')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.text(formatDeckKey('8A', KeyDisplayMode.musical)),
      ),
      findsOneWidget,
    );
    expect(widgetSemanticsLabel('Rating 4 out of 5'), findsOneWidget);
    expect(tester.getSize(card).height, 64);
  });

  testWidgets(
    'narrow comfortable rows pack the second line and stack tempo/key',
    (tester) async {
      await pumpList(
        tester,
        width: 480,
        narrow: true,
        tracks: [
          demoTrack(
            artist: 'Artist',
            bpm: 128,
            key: '8A',
            rating: 5,
            colorLabel: LibraryColorLabel.purple,
            durationMs: 180000,
          ),
        ],
      );

      final title = tester.getTopLeft(find.text('Demo Track'));
      final artist = tester.getTopLeft(find.text('Artist'));
      expect(
        artist.dy,
        greaterThan(title.dy),
        reason: 'second line sits below the title',
      );
      final duration = find.text('3:00');
      expect(duration, findsOneWidget);
      expect(
        tester.getCenter(duration).dy,
        closeTo(tester.getCenter(find.text('Artist')).dy, 1),
        reason: 'length stays on the narrow second line',
      );
      expect(
        tester.getCenter(duration).dx,
        greaterThan(tester.getCenter(find.text('Artist')).dx),
      );
      expect(find.byType(TrackDockDetailsLine), findsNothing);
      expect(find.byIcon(LucideIcons.calendar), findsNothing);
      expect(find.text(' · '), findsOneWidget);
      expect(widgetSemanticsLabel('Rating 5 out of 5'), findsOneWidget);
      expect(
        widgetSemanticsLabelMatching(
          RegExp('Colour purple', caseSensitive: false),
        ),
        findsOneWidget,
      );
      final bpm = tester.getTopLeft(find.text('128.0'));
      final key = tester.getTopLeft(
        find.text(formatDeckKey('8A', KeyDisplayMode.musical)),
      );
      expect(
        bpm.dy,
        lessThan(key.dy),
        reason: 'narrow rows stack tempo over key',
      );
      expect(
        tester.getTopRight(find.text('128.0')).dx,
        closeTo(
          tester
              .getTopRight(
                find.text(formatDeckKey('8A', KeyDisplayMode.musical)),
              )
              .dx,
          0.5,
        ),
        reason: 'tempo and key share a right edge',
      );
      expect(tester.getSize(find.byType(TrackListRow)).height, 72);
    },
  );

  testWidgets(
    'narrow comfortable rows drop fields that do not fit but keep the title',
    (tester) async {
      final overflows = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        final text = d.toString();
        if (text.contains('overflowed')) overflows.add(text);
        previous?.call(d);
      };
      try {
        for (final width in [326.0, 390.0, 480.0]) {
          await pumpList(
            tester,
            width: width,
            narrow: true,
            tracks: const [
              LibraryTrackSummary(
                id: 't1',
                displayName: 'Anade Acuite',
                title: 'Anade Acuite',
                artist: 'Hercules',
                album: 'Reggaeton 2025',
                genre: 'Reggaeton',
                bpm: 96,
                key: 'Am',
                durationMs: 226000,
                path: '/tmp/samples/demo.wav',
              ),
            ],
          );
          expect(
            find.text('Anade Acuite'),
            findsOneWidget,
            reason: 'title lost at $width',
          );
          expect(
            find.text('Hercules'),
            findsOneWidget,
            reason: 'artist lost at $width',
          );
        }
      } finally {
        FlutterError.onError = previous;
      }
      expect(overflows, isEmpty, reason: 'overflowed: $overflows');
    },
  );

  testWidgets('a long comment is shortened in the dock details line', (
    tester,
  ) async {
    await pumpList(
      tester,
      width: 1000,
      rowFields: const [LibraryRowFieldSetting.comment],
      tracks: const [
        LibraryTrackSummary(
          id: 't1',
          displayName: 'Demo Track',
          title: 'Demo Track',
          artist: 'Artist',
          comment: longComment,
          path: '/tmp/samples/demo.wav',
        ),
      ],
    );
    final comment = find.text(longComment);
    expect(comment, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(comment);
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.byIcon(LucideIcons.messageSquareText), findsOneWidget);
  });

  testWidgets(
    'dock details drop whole fields from the end before cutting the artist',
    (tester) async {
      const artistName =
          'Artist With A Very Long Stage Name That Will Not Fit In A Narrow '
          'Details Line';
      const track = LibraryTrackSummary(
        id: 't1',
        displayName: 'Demo Track',
        title: 'Demo Track',
        artist: artistName,
        album: 'Long Album Name',
        genre: 'Genre With Words',
        year: 2012,
        comment: longComment,
        path: '/tmp/samples/demo.wav',
      );
      const fields = [
        LibraryRowFieldSetting.album,
        LibraryRowFieldSetting.genre,
        LibraryRowFieldSetting.year,
        LibraryRowFieldSetting.comment,
      ];
      const initialWidth = 1600.0;
      await pumpList(
        tester,
        width: initialWidth,
        rowFields: fields,
        tracks: const [track],
      );
      final details = find.byType(TrackDockDetailsLine);
      final theme = MixarThemeData.light();
      final textStyle = theme.typography.body.sm;

      const rowChrome =
          kTrackRowHorizontalPadding +
          40 +
          kArtworkGap +
          kRowGutter +
          kActionsColumnWidth;

      double textWidth(String value) =>
          measureTextWidth(tester.element(details), value, textStyle);
      final artistWidth = textWidth(artistName);
      final albumWidth = 20 + textWidth('Long Album Name');
      final genreWidth = 20 + textWidth('Genre With Words');

      Future<void> pumpDetailsWidth(double available) async {
        await pumpList(
          tester,
          width: available + rowChrome,
          rowFields: fields,
          tracks: const [track],
        );
      }

      // Fits artist + album + genre, so only the year from the end is dropped.
      final keepAlbumGenre =
          artistWidth + 16 + albumWidth + 16 + genreWidth + 8;
      await pumpDetailsWidth(keepAlbumGenre);
      final row = find.byType(TrackListRow);
      expect(
        find.descendant(of: row, matching: find.text('Long Album Name')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Genre With Words')),
        findsOneWidget,
      );
      expect(find.text('2012'), findsNothing);
      expect(find.text(longComment), findsNothing);

      // Only artist + album fit; genre and year go before the artist is cut.
      await pumpDetailsWidth(artistWidth + 16 + albumWidth + 4);
      expect(
        find.descendant(of: row, matching: find.text('Long Album Name')),
        findsOneWidget,
      );
      expect(find.text('Genre With Words'), findsNothing);
      final artist = find.descendant(of: row, matching: find.text(artistName));
      expect(
        tester.renderObject<RenderParagraph>(artist).didExceedMaxLines,
        isFalse,
      );

      // No room for any field; only then is the artist cut.
      await pumpDetailsWidth(artistWidth - 20);
      expect(find.text('Long Album Name'), findsNothing);
      expect(find.text('Genre With Words'), findsNothing);
      expect(find.text('2012'), findsNothing);
      expect(
        tester.renderObject<RenderParagraph>(artist).didExceedMaxLines,
        isTrue,
      );
    },
  );

  testWidgets('comment may be shortened while earlier fields stay whole', (
    tester,
  ) async {
    const track = LibraryTrackSummary(
      id: 't1',
      displayName: 'Demo Track',
      title: 'Demo Track',
      artist: 'Artist',
      album: 'Album',
      genre: 'Genre',
      comment: longComment,
      path: '/tmp/samples/demo.wav',
    );
    const initialWidth = 1600.0;
    await pumpList(
      tester,
      width: initialWidth,
      rowFields: const [
        LibraryRowFieldSetting.album,
        LibraryRowFieldSetting.genre,
        LibraryRowFieldSetting.comment,
      ],
      tracks: const [track],
    );
    final details = find.byType(TrackDockDetailsLine);
    final style = MixarThemeData.light().typography.body.sm;
    double textWidth(String value) =>
        measureTextWidth(tester.element(details), value, style);

    const rowChrome =
        kTrackRowHorizontalPadding +
        40 +
        kArtworkGap +
        kRowGutter +
        kActionsColumnWidth;
    final needed =
        textWidth('Artist') +
        16 +
        (20 + textWidth('Album')) +
        16 +
        (20 + textWidth('Genre')) +
        16 +
        20 +
        40;
    await pumpList(
      tester,
      width: needed + rowChrome,
      rowFields: const [
        LibraryRowFieldSetting.album,
        LibraryRowFieldSetting.genre,
        LibraryRowFieldSetting.comment,
      ],
      tracks: const [track],
    );
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('Album'))
          .didExceedMaxLines,
      isFalse,
    );
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('Genre'))
          .didExceedMaxLines,
      isFalse,
    );
    expect(
      tester
          .renderObject<RenderParagraph>(find.text(longComment))
          .didExceedMaxLines,
      isTrue,
    );
  });

  testWidgets('a field turned off is not painted', (tester) async {
    await pumpList(
      tester,
      rowFields: const [
        LibraryRowFieldSetting.duration,
        LibraryRowFieldSetting.rating,
        LibraryRowFieldSetting.bpm,
      ],
      tracks: const [
        LibraryTrackSummary(
          id: 't1',
          displayName: 'Demo Track',
          title: 'Demo Track',
          artist: 'Artist',
          album: 'Album',
          genre: 'Genre',
          bpm: 128,
          key: '8A',
          durationMs: 180000,
          rating: 4,
          path: '/tmp/samples/demo.wav',
        ),
      ],
    );

    expect(find.text('Album'), findsNothing);
    expect(find.text('Genre'), findsNothing);
    expect(
      find.text(formatDeckKey('8A', KeyDisplayMode.musical)),
      findsNothing,
    );
    expect(find.text('3:00'), findsOneWidget);
    expect(widgetSemanticsLabel('Rating 4 out of 5'), findsOneWidget);
  });

  testWidgets('rating and colour render as trailing cells when enabled', (
    tester,
  ) async {
    await pumpList(
      tester,
      width: 1000,
      tracks: [demoTrack(rating: 4, colorLabel: LibraryColorLabel.orange)],
    );
    expect(widgetSemanticsLabel('Rating 4 out of 5'), findsOneWidget);
    expect(
      widgetSemanticsLabelMatching(
        RegExp('Colour Orange', caseSensitive: false),
      ),
      findsOneWidget,
    );
    expect(find.byKey(kTrackRatingPillKey), findsNothing);
    expect(find.byKey(kTrackColorPillKey), findsNothing);
  });

  testWidgets('clearing the layout override falls back to the saved default', (
    tester,
  ) async {
    final container = await pumpList(tester);
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );

    container
        .read(libraryRowDensityOverrideProvider.notifier)
        .set(LibraryRowDensity.compact);
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.compact,
    );

    container.invalidate(libraryRowDensityOverrideProvider);
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );
  });

  test('the metadata run clip grows with the text scale', () {
    expect(metaPillRunHeight(1), kMetaPillRunHeight);
    const pillHeight = 16.0;
    for (final scale in [1.3, 1.5, 2.0]) {
      final clip = metaPillRunHeight(scale);
      expect(clip, greaterThanOrEqualTo(pillHeight * scale));
      expect(clip, lessThan(pillHeight * scale + kMetaPillGap));
    }
  });

  testWidgets('dock details collapse gaps and fixed slots stay aligned', (
    tester,
  ) async {
    await pumpList(
      tester,
      width: 1200,
      rowFields: const [
        LibraryRowFieldSetting.album,
        LibraryRowFieldSetting.genre,
        LibraryRowFieldSetting.duration,
        LibraryRowFieldSetting.year,
        LibraryRowFieldSetting.trackNumber,
        LibraryRowFieldSetting.comment,
        LibraryRowFieldSetting.rating,
        LibraryRowFieldSetting.color,
        LibraryRowFieldSetting.bpm,
        LibraryRowFieldSetting.key,
      ],
      tracks: const [
        LibraryTrackSummary(
          id: 'full',
          displayName: 'Full',
          title: 'Full',
          artist: 'Artist',
          album: 'Album A',
          genre: 'Genre A',
          durationMs: 226000,
          year: 2012,
          trackNumber: 12,
          comment: 'test comment',
          rating: 4,
          colorLabel: LibraryColorLabel.orange,
          bpm: 95.7,
          key: 'C',
          path: '/tmp/full.wav',
        ),
        LibraryTrackSummary(
          id: 'partial',
          displayName: 'Partial',
          title: 'Partial',
          artist: 'Artist',
          album: 'Album B',
          genre: 'Genre B',
          durationMs: 200000,
          bpm: 81,
          key: 'Gm',
          path: '/tmp/partial.wav',
        ),
        LibraryTrackSummary(
          id: 'comment',
          displayName: 'Comment Only',
          title: 'Comment Only',
          genre: 'Genre C',
          durationMs: 180000,
          comment: 'Only note',
          bpm: 90,
          key: 'Am',
          path: '/tmp/comment.wav',
        ),
        LibraryTrackSummary(
          id: 'color',
          displayName: 'Color Only',
          title: 'Color Only',
          album: 'Album D',
          genre: 'Genre D',
          durationMs: 180000,
          colorLabel: LibraryColorLabel.purple,
          bpm: 100,
          key: 'F',
          path: '/tmp/color.wav',
        ),
      ],
    );

    Rect rectIn(String rowTitle, Finder target) => tester.getRect(
      find.descendant(of: rowByText(rowTitle), matching: target),
    );

    // Missing values take no space in the details line: each present field
    // follows the previous one by 16 px even when earlier fields are absent.
    // Text-to-text distance includes the next field's 14 px icon and 6 px gap.
    const iconAndGap = 20.0;
    final fullArtist = rectIn('Full', find.text('Artist'));
    final fullAlbum = rectIn('Full', find.text('Album A'));
    final fullGenre = rectIn('Full', find.text('Genre A'));
    final fullYear = rectIn('Full', find.text('2012'));
    final fullAlbumIcon = rectIn('Full', find.byIcon(LucideIcons.discAlbum));
    final fullGenreIcon = rectIn('Full', find.byIcon(LucideIcons.tag));
    expect(fullAlbumIcon.left - fullArtist.right, closeTo(16, 0.5));
    expect(fullGenreIcon.left - fullAlbum.right, closeTo(16, 0.5));
    expect(fullYear.left - fullGenre.right, closeTo(16 + iconAndGap, 0.5));

    final partialArtist = rectIn('Partial', find.text('Artist'));
    final partialAlbum = rectIn('Partial', find.text('Album B'));
    final partialGenre = rectIn('Partial', find.text('Genre B'));
    expect(
      partialAlbum.left - partialArtist.right,
      closeTo(16 + iconAndGap, 0.5),
    );
    expect(
      partialGenre.left - partialAlbum.right,
      closeTo(16 + iconAndGap, 0.5),
    );

    // A row with no artist starts its first field's icon at the details line's
    // left edge.
    final commentGenre = rectIn('Comment Only', find.text('Genre C'));
    final commentGenreIcon = rectIn(
      'Comment Only',
      find.byIcon(LucideIcons.tag),
    );
    final onlyNote = rectIn('Comment Only', find.text('Only note'));
    expect(commentGenreIcon.left, closeTo(fullArtist.left, 0.5));
    expect(onlyNote.left - commentGenre.right, closeTo(16 + iconAndGap, 0.5));

    // Enabled fixed slots keep their places when a row has no value: the
    // length/BPM/key right edges stay aligned across rows without a rating.
    final fullDuration = rectIn('Full', find.text('3:46'));
    final partialDuration = rectIn('Partial', find.text('3:20'));
    final commentDuration = rectIn('Comment Only', find.text('3:00'));
    expect(partialDuration.right, closeTo(fullDuration.right, 0.5));
    expect(commentDuration.right, closeTo(fullDuration.right, 0.5));

    final fullBpm = rectIn('Full', find.text('95.7'));
    final partialBpm = rectIn('Partial', find.text('81.0'));
    final commentBpm = rectIn('Comment Only', find.text('90.0'));
    expect(partialBpm.right, closeTo(fullBpm.right, 0.5));
    expect(commentBpm.right, closeTo(fullBpm.right, 0.5));

    final fullKey = rectIn(
      'Full',
      find.text(formatDeckKey('C', KeyDisplayMode.musical)),
    );
    final partialKey = rectIn(
      'Partial',
      find.text(formatDeckKey('Gm', KeyDisplayMode.musical)),
    );
    final commentKey = rectIn(
      'Comment Only',
      find.text(formatDeckKey('Am', KeyDisplayMode.musical)),
    );
    expect(partialKey.right, closeTo(fullKey.right, 0.5));
    expect(commentKey.right, closeTo(fullKey.right, 0.5));

    // Colour labels stay after the title, not in a trailing fixed slot.
    final fullTitle = rectIn('Full', find.text('Full'));
    final fullColorDot = rectIn(
      'Full',
      widgetSemanticsLabelMatching(RegExp('Colour', caseSensitive: false)),
    );
    final colorOnlyTitle = rectIn('Color Only', find.text('Color Only'));
    final colorOnlyDot = rectIn(
      'Color Only',
      widgetSemanticsLabelMatching(RegExp('Colour', caseSensitive: false)),
    );
    expect(fullColorDot.left - fullTitle.right, closeTo(8, 0.5));
    expect(
      fullColorDot.center.dy,
      closeTo(fullTitle.center.dy, 0.5),
      reason: 'colour sits on the title line',
    );
    expect(colorOnlyDot.left - colorOnlyTitle.right, closeTo(8, 0.5));
    expect(fullColorDot.center.dx, lessThan(fullDuration.left));
    expect(
      colorOnlyDot.center.dx,
      lessThan(rectIn('Color Only', find.text('3:00')).left),
    );
  });

  testWidgets('energy joins the dock details line with a flame icon', (
    tester,
  ) async {
    const withEnergy = LibraryTrackSummary(
      id: 'full',
      displayName: 'Full',
      title: 'Full',
      artist: 'Artist A',
      album: 'Album A',
      genre: 'House',
      durationMs: 226000,
      rating: 4,
      colorLabel: LibraryColorLabel.orange,
      bpm: 95.7,
      key: 'C',
      energy: 7,
      path: '/tmp/full.wav',
    );
    const energyMissing = LibraryTrackSummary(
      id: 'partial',
      displayName: 'Partial',
      title: 'Partial',
      artist: 'Artist B',
      album: 'Album B',
      genre: 'House',
      durationMs: 200000,
      bpm: 81,
      key: 'Gm',
      path: '/tmp/partial.wav',
    );
    final container = await pumpList(
      tester,
      width: 1200,
      tracks: const [withEnergy, energyMissing],
    );

    container
        .read(librarySortProvider.notifier)
        .select(LibrarySortField.energy);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(TrackListRow),
        matching: find.text('Energy'),
      ),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.header == true,
      ),
      findsNothing,
    );
    final fullRow = rowByText('Full');
    final fullEnergy = find.descendant(of: fullRow, matching: find.text('7'));
    final fullFlame = find.descendant(
      of: fullRow,
      matching: find.byIcon(LucideIcons.flame),
    );
    final fullGenre = find.descendant(
      of: fullRow,
      matching: find.text('House'),
    );
    expect(fullEnergy, findsOneWidget);
    expect(fullFlame, findsOneWidget);
    expect(
      tester.getRect(fullFlame).left - tester.getRect(fullGenre).right,
      closeTo(16, 0.5),
      reason: 'energy follows the metadata fields on the details line',
    );
    expect(
      tester.getCenter(fullEnergy).dy,
      closeTo(
        tester
            .getCenter(
              find.descendant(of: fullRow, matching: find.text('Artist A')),
            )
            .dy,
        0.5,
      ),
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == 'Energy' &&
            w.properties.value == '7 out of 10',
      ),
      findsOneWidget,
    );

    final partialRow = rowByText('Partial');
    expect(
      find.descendant(of: partialRow, matching: find.byIcon(LucideIcons.flame)),
      findsNothing,
    );
    expect(
      find.descendant(of: partialRow, matching: find.text('—')),
      findsNothing,
    );
  });

  testWidgets('every sort menu row is the same single-line height', (
    tester,
  ) async {
    await pumpList(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('Sort tracks')));
    await tester.pumpAndSettle();

    final items = find.byType(MixarMenuItem);
    // One row per field — direction lives on the active row, not a second group.
    expect(items, findsNWidgets(LibrarySortField.values.length));
    final heights = <double>[];
    for (var i = 0; i < items.evaluate().length; i++) {
      heights.add(tester.getSize(items.at(i)).height);
    }
    // A label wide enough to wrap doubles its own row and leaves the menu with
    // mixed row heights, which is what this guards against.
    expect(heights.toSet(), hasLength(1), reason: 'heights: $heights');
    for (var i = 0; i < items.evaluate().length; i++) {
      final label = find
          .descendant(of: items.at(i), matching: find.byType(Text))
          .first;
      expect(
        tester.renderObject<RenderParagraph>(label).size.height,
        lessThan(30),
        reason: 'sort row $i wrapped to two lines',
      );
    }
  });

  testWidgets('the toolbar does not overflow a narrow library pane', (
    tester,
  ) async {
    final overflows = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      final text = d.toString();
      if (text.contains('overflowed')) overflows.add(text);
      previous?.call(d);
    };
    try {
      await pumpList(tester, width: 260, narrow: true);
    } finally {
      FlutterError.onError = previous;
    }
    expect(overflows, isEmpty, reason: 'toolbar overflowed: $overflows');
    // The narrow content header keeps its layout button while the filter band
    // lets the field take the remaining width.
    expect(find.bySemanticsLabel('Toggle row layout'), findsOneWidget);
  });

  testWidgets('the sort button hugs its label instead of filling the toolbar', (
    tester,
  ) async {
    await pumpList(tester, width: 1600);

    final sortButton = find.bySemanticsLabel(RegExp('Sort tracks'));
    final button = tester.getSize(sortButton);
    // Content-sized: "Title" (60) + gap + arrow (12) + button padding.
    // Stretching to the 120px cap — via a flex child, or via AppButton's
    // default MainAxisSize.max — is what this guards against.
    expect(button.width, lessThan(140), reason: 'width was ${button.width}');
    // It is still right-aligned in the layout switch row, not pushed around.
    expect(find.bySemanticsLabel('Comfortable rows'), findsOneWidget);
  });

  testWidgets('the artwork thumb is square in every layout', (tester) async {
    for (final density in LibraryRowDensity.values) {
      final container = await pumpList(tester);
      container.read(libraryRowDensityOverrideProvider.notifier).set(density);
      await tester.pumpAndSettle();

      final thumb = find.byType(TrackArtworkThumb);
      expect(thumb, findsWidgets, reason: density.name);
      final size = tester.getSize(thumb.first);
      expect(
        size,
        Size.square(density.artSizeFor(narrow: false)),
        reason: '${density.name} thumb is ${size.width}x${size.height}',
      );
      expect(size.width, size.height);
    }
  });

  /// Resolved style of the key label, in whichever density is showing.
  ///
  /// Both densities render the key through the same trailing pill — a plain
  /// `Text` inside `_MetaPill` — so there is a single shape to match and no
  /// rich-text variant to fall back to.
  TextStyle keyStyleInPane(WidgetTester tester) {
    final text = find.descendant(
      of: find.byType(TrackListRow),
      matching: find.text('8A'),
    );
    expect(text, findsOneWidget, reason: 'no key label in the row');
    final style = tester.widget<Text>(text).style;
    expect(style, isNotNull, reason: 'key label has no explicit style');
    return style!;
  }

  Future<void> pumpKeyedPane(
    WidgetTester tester,
    KeyColorModeSetting mode,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    final theme = MixarThemeData.light();
    tester.view.physicalSize = const Size(1200, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        // Keyed by mode: re-pumping a ProviderScope otherwise reuses its
        // container, so a second pump in the same test would keep the first
        // pump's settings override (and its session-only density override).
        key: ValueKey(mode),
        overrides: [
          collectionsProvider.overrideWith((ref) async => [collection]),
          overrideCollectionTracksValue([keyedTrack]),
          appSettingsProvider.overrideWith(
            (ref) async => copyAppSettings(
              defaultAppSettings(),
              keyColorMode: mode,
              keyDisplayMode: KeyDisplayModeSetting.camelot,
            ),
          ),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: const Scaffold(
            body: SizedBox(width: 1200, height: 600, child: TrackListPane()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // One test per mode: re-pumping a ProviderScope reuses its container, so a
  // loop would not pick up a new settings override.
  for (final mode in KeyColorModeSetting.values) {
    testWidgets(
      'both densities render the ${mode.name} key colour identically',
      (tester) async {
        await pumpKeyedPane(tester, mode);
        final comfortable = keyStyleInPane(tester);

        await tester.tap(find.bySemanticsLabel('Compact rows'));
        await tester.pumpAndSettle();
        final compact = keyStyleInPane(tester);

        expect(
          compact.color,
          comfortable.color,
          reason: 'compact and comfortable disagree on key colour',
        );
        expect(
          compact.fontWeight,
          comfortable.fontWeight,
          reason: 'compact and comfortable disagree on key weight',
        );
      },
    );
  }

  testWidgets('the key colour setting actually reaches the row', (
    tester,
  ) async {
    await pumpKeyedPane(tester, KeyColorModeSetting.off);
    final off = keyStyleInPane(tester).color;

    await pumpKeyedPane(tester, KeyColorModeSetting.absolute);
    final absolute = keyStyleInPane(tester).color;

    expect(absolute, isNot(off));
  });

  test('formatTrackDuration separates unknown from a real short length', () {
    // Unknown metadata renders nothing, so no chip appears. A *known* length
    // must not be mistaken for that, even below one second.
    for (final unknown in [null, 0, -1]) {
      expect(formatTrackDuration(unknown), '', reason: 'unknown: $unknown');
    }
    expect(formatTrackDuration(400), '0:00');
    expect(formatTrackDuration(1000), '0:01');
    // Floored, matching the pre-refactor table and how file managers show it.
    expect(formatTrackDuration(59_999), '0:59');
    expect(formatTrackDuration(60_000), '1:00');
    expect(formatTrackDuration(3_661_000), '61:01');
  });

  test('LibrarySort.select starts new fields ascending and toggles active', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Pin the default so a changed default cannot silently skip the
    // "new field starts ascending" path exercised below.
    expect(container.read(librarySortProvider), (LibrarySortField.title, true));

    // A new field always starts ascending even if the previous field was
    // flipped to descending.
    container.read(librarySortProvider.notifier).select(LibrarySortField.bpm);
    expect(container.read(librarySortProvider), (LibrarySortField.bpm, true));
    container.read(librarySortProvider.notifier).select(LibrarySortField.bpm);
    expect(container.read(librarySortProvider), (LibrarySortField.bpm, false));
    container
        .read(librarySortProvider.notifier)
        .select(LibrarySortField.artist);
    expect(container.read(librarySortProvider), (
      LibrarySortField.artist,
      true,
    ));
  });

  test('sorting is stable, case-insensitive, and puts nulls last', () {
    LibraryTrackSummary t(String id, {String? title, double? bpm}) =>
        LibraryTrackSummary(
          id: id,
          displayName: id,
          title: title,
          bpm: bpm,
          path: '/tmp/$id.wav',
        );
    final tracks = [
      t('a', title: 'banana'),
      t('b', title: 'Apple'),
      t('c', bpm: 128),
      t('d', bpm: 90),
    ];

    List<String> ids(LibrarySortField field, {bool ascending = true}) => [
      for (final track in sortLibraryTracks(
        tracks,
        field,
        ascending: ascending,
      ))
        track.id,
    ];

    // Case-insensitive: 'Apple' sorts before 'banana', then the untitled
    // tracks fall back to their display name.
    expect(ids(LibrarySortField.title), ['b', 'a', 'c', 'd']);
    // Descending reverses the known values; the two unknown-BPM tracks stay at
    // the bottom rather than floating to the top.
    expect(ids(LibrarySortField.title, ascending: false), ['d', 'c', 'a', 'b']);
    // Numeric, not lexical: 90 before 128 ascending, 128 first descending.
    expect(ids(LibrarySortField.bpm), ['d', 'c', 'a', 'b']);
    expect(ids(LibrarySortField.bpm, ascending: false), ['c', 'd', 'a', 'b']);
  });

  test('a non-finite or negative sort value is treated as missing', () {
    final tracks = [
      const LibraryTrackSummary(
        id: 'good',
        displayName: 'good',
        bpm: 128,
        path: '/tmp/good.wav',
      ),
      const LibraryTrackSummary(
        id: 'nan',
        displayName: 'nan',
        bpm: double.nan,
        path: '/tmp/nan.wav',
      ),
      const LibraryTrackSummary(
        id: 'inf',
        displayName: 'inf',
        bpm: double.infinity,
        path: '/tmp/inf.wav',
      ),
    ];
    List<String> ids({required bool ascending}) => [
      for (final track in sortLibraryTracks(
        tracks,
        LibrarySortField.bpm,
        ascending: ascending,
      ))
        track.id,
    ];
    expect(ids(ascending: true), ['good', 'nan', 'inf']);
    expect(ids(ascending: false), ['good', 'nan', 'inf']);
  });

  test(
    'sorting keeps provider order for ties past the stable-sort threshold',
    () {
      // Dart's List.sort is only stable below its insertion-sort threshold (~32
      // elements), so a comparator that returns 0 for equal keys lets a real
      // library shuffle tied rows. Every track here ties on BPM, so the output
      // must still be exactly provider order.
      final tracks = [
        for (var i = 0; i < 200; i++)
          LibraryTrackSummary(
            id: 't$i',
            displayName: 't$i',
            path: '/tmp/$i.wav',
          ),
      ];

      for (final ascending in [true, false]) {
        final sorted = sortLibraryTracks(
          tracks,
          LibrarySortField.bpm,
          ascending: ascending,
        );
        expect(
          sorted.map((t) => t.id),
          tracks.map((t) => t.id),
          reason: 'ties reordered (ascending: $ascending)',
        );
      }
    },
  );

  test('BPM sorting distinguishes values inside the same whole number', () {
    // 109.7 and 109.9 both round to 110, so a whole-unit sort key makes them a
    // tie and leaves them in provider order. Deliberately listed descending so
    // a lossy key cannot pass by accident.
    final tracks = [
      const LibraryTrackSummary(
        id: 'high',
        displayName: 'high',
        bpm: 109.9,
        path: '/tmp/high.wav',
      ),
      const LibraryTrackSummary(
        id: 'low',
        displayName: 'low',
        bpm: 109.7,
        path: '/tmp/low.wav',
      ),
    ];

    expect(
      sortLibraryTracks(
        tracks,
        LibrarySortField.bpm,
        ascending: true,
      ).map((t) => t.id),
      ['low', 'high'],
    );
    expect(
      sortLibraryTracks(
        tracks,
        LibrarySortField.bpm,
        ascending: false,
      ).map((t) => t.id),
      ['high', 'low'],
    );
  });

  test('every sort field orders known values and sinks missing ones', () {
    LibraryTrackSummary t(
      String id, {
      String? artist,
      String? key,
      int? durationMs,
    }) => LibraryTrackSummary(
      id: id,
      displayName: id,
      artist: artist,
      key: key,
      durationMs: durationMs,
      path: '/tmp/$id.wav',
    );

    final tracks = [
      t('alpha', artist: 'Alpha', key: '8A', durationMs: 60_000),
      t('beta', artist: 'beta', key: '3B', durationMs: 180_000),
      t('empty'),
    ];

    List<String> ids(LibrarySortField field, {bool ascending = true}) => [
      for (final track in sortLibraryTracks(
        tracks,
        field,
        ascending: ascending,
      ))
        track.id,
    ];

    // Case-insensitive text, then the track with no value last.
    expect(ids(LibrarySortField.artist), ['alpha', 'beta', 'empty']);
    expect(ids(LibrarySortField.artist, ascending: false), [
      'beta',
      'alpha',
      'empty',
    ]);
    // Keys sort by Camelot wheel position, not by label.
    expect(ids(LibrarySortField.key), ['beta', 'alpha', 'empty']);
    expect(ids(LibrarySortField.key, ascending: false), [
      'alpha',
      'beta',
      'empty',
    ]);
    // Durations order numerically, not lexically: 60s before 180s.
    expect(ids(LibrarySortField.length), ['alpha', 'beta', 'empty']);
    expect(ids(LibrarySortField.length, ascending: false), [
      'beta',
      'alpha',
      'empty',
    ]);
  });

  test('an out-of-range duration cannot invert the numeric key order', () {
    // Keys are scaled to milli-units and padded to a fixed width. A value past
    // the clamp scales to more than that width, `padLeft` stops aligning, and
    // '1000…' then compares below '999…' — silently sorting a shorter track
    // after a longer one. Listed ascending so the inversion is detectable.
    LibraryTrackSummary t(String id, {int? durationMs}) => LibraryTrackSummary(
      id: id,
      displayName: id,
      durationMs: durationMs,
      path: '/tmp/$id.wav',
    );

    final tracks = [
      // Just over the clamp: 31.7 years in milliseconds.
      t('beyond', durationMs: 1_000_000_000_000),
      // Just under it, which seeds the 15-digit key that used to win.
      t('below', durationMs: 999_999_999_999),
      t('int64max', durationMs: 9223372036854775807),
      t('typical', durationMs: 240_000),
      t('unknown'),
    ];

    expect(
      sortLibraryTracks(
        tracks,
        LibrarySortField.length,
        ascending: true,
      ).map((t) => t.id),
      ['typical', 'below', 'beyond', 'int64max', 'unknown'],
    );
    // Both out-of-range values clamp to the same key, so they tie and keep
    // provider order; only the values below the clamp are truly reversed.
    expect(
      sortLibraryTracks(
        tracks,
        LibrarySortField.length,
        ascending: false,
      ).map((t) => t.id),
      ['beyond', 'int64max', 'below', 'typical', 'unknown'],
    );
  });

  test('key sorting follows the Camelot wheel, not the label', () {
    LibraryTrackSummary t(String id, String? key) => LibraryTrackSummary(
      id: id,
      displayName: id,
      key: key,
      path: '/tmp/$id.wav',
    );

    // Labels sort as text as '10A', '12B', '1B', '2A' — four groups in an
    // order no DJ reads as meaningful.
    final tracks = [
      t('10a', '10A'),
      t('2a', '2A'),
      t('1b', '1B'),
      t('12b', '12B'),
      t('none', null),
    ];
    List<String> ids({required bool ascending}) => [
      for (final track in sortLibraryTracks(
        tracks,
        LibrarySortField.key,
        ascending: ascending,
      ))
        track.id,
    ];

    expect(ids(ascending: true), ['1b', '2a', '10a', '12b', 'none']);
    expect(ids(ascending: false), ['12b', '10a', '2a', '1b', 'none']);

    // Either key format maps to the same slot, so a musical "Am" ties with its
    // Camelot equivalent "8A" rather than sorting away from it.
    final mixed = [t('musical', 'Am'), t('camelot', '8A')];
    expect(
      sortLibraryTracks(
        mixed,
        LibrarySortField.key,
        ascending: true,
      ).map((t) => t.id),
      ['musical', 'camelot'],
      reason: 'Am and 8A are the same slot and should tie',
    );
  });

  test('sorting does not mutate the provider list', () {
    final tracks = [
      const LibraryTrackSummary(
        id: 'b',
        displayName: 'B',
        title: 'B',
        path: '/tmp/b.wav',
      ),
      const LibraryTrackSummary(
        id: 'a',
        displayName: 'A',
        title: 'A',
        path: '/tmp/a.wav',
      ),
    ];
    final sorted = sortLibraryTracks(
      tracks,
      LibrarySortField.title,
      ascending: true,
    );
    expect(sorted.map((t) => t.id), ['a', 'b']);
    expect(tracks.map((t) => t.id), ['b', 'a']);
  });

  testWidgets('the track list runs through the silky scroll layer', (
    tester,
  ) async {
    await pumpList(tester, tracks: const [track, trackB]);

    expect(find.byType(SilkyScroll), findsOneWidget);
  });

  testWidgets('a mouse wheel glides the track viewport', (tester) async {
    final tracks = [
      for (var i = 0; i < 40; i++)
        LibraryTrackSummary(
          id: 't$i',
          displayName: 'Track ${i.toString().padLeft(2, '0')}',
          title: 'Track ${i.toString().padLeft(2, '0')}',
          path: '/tmp/track-$i.wav',
        ),
    ];
    await pumpList(tester, tracks: tracks, height: 400);

    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(position.pixels, 0);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(ListView)),
        scrollDelta: const Offset(0, 240),
      ),
    );
    await tester.pump();
    final firstFrame = position.pixels;
    expect(
      firstFrame,
      greaterThan(0),
      reason: 'the wheel did not reach the list',
    );
    expect(
      firstFrame,
      lessThan(240),
      reason: 'the list jumped instead of gliding',
    );

    await tester.pumpAndSettle();
    expect(
      position.pixels,
      greaterThan(firstFrame),
      reason: 'the glide stopped after one frame',
    );
  });

  testWidgets('End after a wheel glide keeps the last row in view', (
    tester,
  ) async {
    final tracks = [
      for (var i = 0; i < 40; i++)
        LibraryTrackSummary(
          id: 't$i',
          displayName: 'Track ${i.toString().padLeft(2, '0')}',
          title: 'Track ${i.toString().padLeft(2, '0')}',
          path: '/tmp/track-$i.wav',
        ),
    ];
    await pumpList(tester, tracks: tracks, height: 400);
    // Clicking a row grants the list keyboard focus.
    await tester.tap(find.text('Track 00'));
    await tester.pumpAndSettle();

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(ListView)),
        scrollDelta: const Offset(0, 120),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();

    final list = tester.getRect(find.byType(ListView));
    final lastRow = tester.getRect(find.text('Track 39'));
    expect(lastRow.top, greaterThanOrEqualTo(list.top - 0.5));
    expect(lastRow.bottom, lessThanOrEqualTo(list.bottom + 0.5));
  });

  testWidgets('the list surface is flush and borderless', (tester) async {
    // The list fills its pane edge to edge: removing the card chrome means no
    // border or radius insets it from the panel edges, so the row fill runs
    // right to the sides.
    await pumpList(tester, tracks: const [track, trackB]);

    final listView = find.byType(ListView);
    final pane = tester.getRect(find.byType(TrackListPane));
    final list = tester.getRect(listView);
    expect(list.left, pane.left, reason: 'list is not flush to the left edge');
    expect(
      list.right,
      pane.right,
      reason: 'list is not flush to the right edge',
    );

    // No bordered or rounded surface wraps the rows. Toolbar controls carry
    // borders too, so match on wrapping the list rather than on the pane.
    final surfaces = find
        .descendant(
          of: find.byType(TrackListPane),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                ((w.decoration as BoxDecoration).border != null ||
                    (w.decoration as BoxDecoration).borderRadius != null),
          ),
        )
        .evaluate();
    final wrapping = [
      for (final element in surfaces)
        if (find
            .descendant(of: find.byWidget(element.widget), matching: listView)
            .evaluate()
            .isNotEmpty)
          element.widget,
    ];

    expect(
      wrapping,
      isEmpty,
      reason:
          'expected the list to have no bordered/rounded surface, found '
          '${wrapping.length}',
    );
  });

  testWidgets('a taller window prefetches artwork for newly visible rows', (
    tester,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    final theme = MixarThemeData.light();
    tester.view.physicalSize = const Size(900, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = [
      for (var i = 0; i < 40; i++)
        LibraryTrackSummary(
          id: 't$i',
          displayName: 'Track $i',
          title: 'Track $i',
          path: '/tmp/samples/t$i.flac',
        ),
    ];
    final transport = FakeLibraryTransport();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionsProvider.overrideWith((ref) async => [collection]),
          overrideCollectionTracksValue(tracks),
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
          libraryTransportProvider.overrideWith((ref) async => transport),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: const Scaffold(body: TrackListPane()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final shortWindow = {...transport.getTrackCalls};
    expect(shortWindow, isNotEmpty, reason: 'no artwork prefetched at all');

    // No scroll: only the window (and so the viewport) grows, so the scroll
    // listener never fires.
    tester.view.physicalSize = const Size(900, 1200);
    await tester.pumpAndSettle();

    final revealed = transport.getTrackCalls.toSet().difference(shortWindow);
    expect(
      revealed,
      isNotEmpty,
      reason: 'growing the viewport did not prefetch the rows it revealed',
    );
  });

  testWidgets('a sortable playlist opens in manual order with drag grips', (
    tester,
  ) async {
    final container = await pumpList(
      tester,
      activeCollection: sortablePlaylist,
      // Playlist order is B then A; a title sort would put Demo Track first.
      tracks: const [trackB, track],
    );

    expect(find.byType(ReorderableList), findsOneWidget);
    expect(find.byType(TrackReorderHandle), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Other Track')).dy,
      lessThan(tester.getTopLeft(find.text('Demo Track')).dy),
      reason: 'manual order should win over the title sort',
    );

    // Picking a column leaves manual order, so the grips go away.
    container.read(librarySortProvider.notifier).select(LibrarySortField.title);
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableList), findsNothing);
    expect(find.byType(TrackReorderHandle), findsNothing);
  });

  FakeLibraryTransport playlistTransport() => FakeLibraryTransport(
    collections: const [
      LibraryCollectionSummary(
        id: 'p1',
        name: 'Set',
        kind: 'playlist',
        sortable: true,
        trackCount: 3,
      ),
    ],
    entries: [
      playlistEntry('a', 'Alpha'),
      playlistEntry('b', 'Bravo'),
      playlistEntry('c', 'Charlie'),
    ],
  );

  testWidgets('a reorder grip fits a narrow library pane', (tester) async {
    await pumpList(
      tester,
      activeCollection: sortablePlaylist,
      tracks: const [trackB, track],
      width: 320,
      narrow: true,
    );

    expect(find.byType(TrackReorderHandle), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('dropping a grip persists the whole playlist order', (
    tester,
  ) async {
    final transport = playlistTransport();
    final container = await pumpReorderablePlaylist(tester, transport);

    final list = tester.widget<ReorderableList>(find.byType(ReorderableList));
    list.onReorderItem!(0, 2);
    await tester.pumpAndSettle();

    final state = container.read(collectionTracksProvider).value!;
    final persisted = transport.updateCollectionEntriesCalls.single;
    expect(persisted.collectionId, 'p1');
    expect(persisted.entryIds, ['entry-b', 'entry-c', 'entry-a']);
    expect(
      entryIdsOf(state),
      persisted.entryIds,
      reason: 'the visible order must match what was persisted',
    );
  });

  test(
    'reorder is ignored while the rows still belong to another collection',
    () async {
      const first = LibraryCollectionSummary(
        id: 'p1',
        name: 'First',
        kind: 'playlist',
        sortable: true,
        trackCount: 2,
      );
      const second = LibraryCollectionSummary(
        id: 'p2',
        name: 'Second',
        kind: 'playlist',
        sortable: true,
        trackCount: 1,
      );
      final firstEntries = [
        playlistEntry('a', 'Alpha'),
        playlistEntry('b', 'Bravo'),
      ];
      final secondLoad = Completer<List<LibraryTrackSummary>>();
      final transport =
          FakeLibraryTransport(
              collections: const [first, second],
              entries: firstEntries,
            )
            ..listCollectionEntriesHandler = (collectionId) =>
                collectionId == 'p2'
                ? secondLoad.future
                : Future.value(firstEntries);
      final container = ProviderContainer(
        overrides: [
          collectionsProvider.overrideWith((ref) async => [first, second]),
          libraryTransportProvider.overrideWith((ref) async => transport),
        ],
      );
      addTearDown(container.dispose);
      await container.read(collectionsProvider.future);
      await container.read(collectionTracksProvider.future);

      container.read(selectedCollectionIdProvider.notifier).set('p2');
      await pumpEventQueue();
      // The previous collection's rows are still painted while p2 loads.
      expect(
        container.read(collectionTracksProvider).value?.first.entryId,
        'entry-a',
      );

      await container
          .read(collectionTracksProvider.notifier)
          .moveVisible(visible: firstEntries, oldIndex: 0, newIndex: 1);

      expect(
        transport.updateCollectionEntriesCalls,
        isEmpty,
        reason: 'a stale list must not write the collection now selected',
      );

      secondLoad.complete([playlistEntry('c', 'Charlie')]);
      await container.read(collectionTracksProvider.future);
      expect(
        container.read(collectionTracksProvider).value?.single.entryId,
        'entry-c',
      );
    },
  );

  testWidgets('dragging the grip moves the row and writes the new order', (
    tester,
  ) async {
    final transport = playlistTransport();
    final container = await pumpReorderablePlaylist(tester, transport);

    final rowHeight = tester.getSize(find.byType(TrackListRow).first).height;
    await tester.timedDrag(
      find.byType(TrackReorderHandle).first,
      Offset(0, rowHeight * 1.2),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();

    final state = container.read(collectionTracksProvider).value!;
    final persisted = transport.updateCollectionEntriesCalls.single;
    expect(
      entryIdsOf(state),
      persisted.entryIds,
      reason: 'the grip drag must persist what the list shows',
    );
    expect(
      persisted.entryIds,
      isNot(['entry-a', 'entry-b', 'entry-c']),
      reason: 'the dragged row should have moved',
    );
  });
}
