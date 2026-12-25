import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/history_refresh.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/collections_pane.dart';
import 'package:gui_flutter/widgets/library/drive_pane.dart';
import 'package:gui_flutter/widgets/library/history_pane.dart';
import 'package:gui_flutter/widgets/library/history_session_row.dart';
import 'package:gui_flutter/widgets/library/library_filter_field.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:gui_flutter/widgets/library/library_pane_back_button.dart';
import 'package:gui_flutter/widgets/library/library_row_density_button.dart';
import 'package:gui_flutter/widgets/library/library_source_header.dart';
import 'package:gui_flutter/widgets/library/library_source_rail.dart';
import 'package:gui_flutter/widgets/library/track_list_row.dart';
import 'package:gui_flutter/widgets/mixer/library_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/collection_tracks_override.dart';
import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

LibraryTrackSummary _track(
  String id,
  String title, {
  String? artist,
  double? bpm,
  String? key,
  String? album,
  String? genre,
  int? durationMs,
  int? rating,
  LibraryColorLabel? colorLabel,
}) => LibraryTrackSummary(
  id: id,
  displayName: title,
  title: title,
  artist: artist,
  bpm: bpm,
  key: key,
  album: album,
  genre: genre,
  durationMs: durationMs,
  rating: rating,
  colorLabel: colorLabel,
  path: '/tmp/samples/$id.wav',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var pumpCount = 0;

  const folderCollection = LibraryCollectionSummary(
    id: 'c1',
    name: 'samples',
    kind: 'folder',
    path: '/tmp/samples',
    trackCount: 4,
  );
  const playlistCollection = LibraryCollectionSummary(
    id: 'p1',
    name: 'Warmup',
    kind: 'playlist',
    sortable: true,
    trackCount: 2,
  );

  final tracks = [
    _track(
      't1',
      'Alpha',
      artist: 'Artist A',
      bpm: 96,
      key: 'Am',
      album: 'Album A',
      genre: 'House',
      durationMs: 226000,
      rating: 4,
      colorLabel: LibraryColorLabel.orange,
    ),
    _track(
      't2',
      'Bravo',
      artist: 'Artist B',
      bpm: 128,
      key: '8A',
      album: 'Album B',
      genre: 'Techno',
      durationMs: 180000,
      rating: 3,
    ),
    _track(
      't3',
      'Charlie',
      artist: 'Artist C',
      bpm: 124,
      key: '8B',
      durationMs: 200000,
    ),
    _track(
      't4',
      'Delta',
      artist: 'Artist D',
      bpm: 110,
      key: 'Gm',
      durationMs: 140000,
    ),
  ];

  String localIso(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}T'
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}:00';

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 10, 12);
  final twoDaysAgo = DateTime(now.year, now.month, now.day - 2, 19, 40);
  final historyOpen = HistorySessionSummary(
    id: 's-open',
    title: 'Tuesday practice',
    startedAt: localIso(today),
    lastActivityAt: localIso(today.add(const Duration(minutes: 28))),
    closed: false,
    entryCount: 5,
  );
  final historyOld = HistorySessionSummary(
    id: 's-old',
    title: 'Studio warm-up',
    startedAt: localIso(twoDaysAgo),
    lastActivityAt: localIso(twoDaysAgo.add(const Duration(minutes: 50))),
    closed: true,
    entryCount: 18,
  );

  Future<(ProviderContainer, FakeLibraryTransport)> pumpLibrary(
    WidgetTester tester, {
    required double width,
    double height = 700,
    double textScale = 1.0,
    AppSettings? settings,
    List<LibraryCollectionSummary>? collections,
    List<LibraryTrackSummary>? collectionTracks,
    List<HistorySessionSummary>? sessions,
    bool canResume = false,
    FakeLibraryTransport? transport,
    List<Override> extraOverrides = const [],
  }) async {
    final theme = MixarThemeData.dark();
    final fake = transport ?? FakeLibraryTransport();
    addTearDown(fake.dispose);
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        key: ValueKey(pumpCount++),
        overrides: [
          collectionsProvider.overrideWith(
            (ref) async => collections ?? [folderCollection],
          ),
          overrideCollectionTracksValue(collectionTracks ?? tracks),
          historySessionsProvider.overrideWith(
            (ref) async => sessions ?? const [],
          ),
          historyCanResumeProvider.overrideWith((ref) async => canResume),
          driveVolumesProvider.overrideWith((ref) async => const []),
          historySettingsBootstrapProvider.overrideWith((ref) {}),
          librarySettingsBootstrapProvider.overrideWith((ref) {}),
          libraryTransportProvider.overrideWith((ref) async => fake),
          appSettingsProvider.overrideWith(
            (ref) async => settings ?? defaultAppSettings(),
          ),
          ...extraOverrides,
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final child = SizedBox(
                  width: width,
                  height: height,
                  child: const LibraryPanel(),
                );
                if (textScale == 1) {
                  return child;
                }
                return MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LibraryPanel)),
    );
    return (container, fake);
  }

  testWidgets('source rail fills the library panel height in both layouts', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    for (final width in [1280.0, 480.0]) {
      await pumpLibrary(tester, width: width, height: 700);
      final panel = tester.getRect(find.byType(LibraryPanel));
      final rail = tester.getRect(find.byType(LibrarySourceRail));
      expect(rail.top, panel.top, reason: '$width rail top');
      expect(rail.bottom, panel.bottom, reason: '$width rail bottom');
      expect(rail.height, panel.height, reason: '$width rail height');
      final railBackground = find.descendant(
        of: find.byType(LibrarySourceRail),
        matching: find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == theme.colors.background,
        ),
      );
      expect(railBackground, findsOneWidget, reason: '$width rail background');
      expect(
        tester.getSize(railBackground).height,
        panel.height,
        reason: '$width rail background must paint the full height',
      );
    }
  });

  testWidgets('rail switches sources in dock and narrow list widths', (
    tester,
  ) async {
    for (final width in [1280.0, 480.0]) {
      final (container, _) = await pumpLibrary(tester, width: width);
      expect(find.byType(LibrarySourceRail), findsOneWidget);
      expect(
        tester.getSize(find.byType(LibrarySourceRail)).width,
        width >= 1024 ? 56 : 64,
      );
      expect(find.byIcon(LucideIcons.libraryBig), findsOneWidget);
      expect(find.byIcon(LucideIcons.hardDrive), findsOneWidget);
      expect(find.byIcon(LucideIcons.history), findsOneWidget);

      expect(
        container.read(librarySourceTabProvider),
        LibrarySourceTab.collections,
      );
      expect(find.byType(CollectionsPane), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Drive'));
      await tester.pumpAndSettle();
      expect(container.read(librarySourceTabProvider), LibrarySourceTab.drive);
      expect(find.byType(DrivePane), findsOneWidget);
      expect(container.read(libraryNarrowPageProvider), LibraryNarrowPage.list);

      await tester.tap(find.bySemanticsLabel('History'));
      await tester.pumpAndSettle();
      expect(
        container.read(librarySourceTabProvider),
        LibrarySourceTab.history,
      );
      expect(find.byType(HistoryPane), findsOneWidget);
      expect(container.read(libraryNarrowPageProvider), LibraryNarrowPage.list);
    }
  });

  testWidgets(
    'narrow library pages between list and content and keeps selection',
    (tester) async {
      final (container, _) = await pumpLibrary(
        tester,
        width: 480,
        height: 800,
        collections: const [folderCollection, playlistCollection],
      );

      expect(find.byType(LibrarySourceRail), findsOneWidget);
      expect(find.byType(LibrarySourceHeader), findsOneWidget);
      expect(tester.getSize(find.byType(LibrarySourceHeader)).height, 64);
      expect(find.byKey(kLibraryToolbarKey), findsNothing);

      await tester.tap(find.text('samples'));
      await tester.pumpAndSettle();
      expect(find.byType(LibrarySourceRail), findsNothing);
      expect(find.byKey(kLibraryToolbarKey), findsOneWidget);
      expect(find.byType(TrackListRow), findsNWidgets(4));
      expect(tester.getSize(find.byType(LibraryPaneBackButton)).height, 48);
      expect(tester.getSize(find.byType(LibraryRowDensityButton)).height, 48);
      expect(tester.getSize(find.byType(LibraryFilterField)).height, 48);
      expect(tester.getSize(find.byKey(kLibraryToolbarKey)).height, 56);
      expect(
        tester.getSize(find.byType(TrackListRow).first).height,
        LibraryRowDensity.comfortable.heightFor(narrow: true),
      );

      await tester.tap(find.bySemanticsLabel('Back to library list'));
      await tester.pumpAndSettle();
      expect(find.byType(LibrarySourceRail), findsOneWidget);
      expect(container.read(selectedCollectionIdProvider), folderCollection.id);

      await tester.tap(find.text('Warmup'));
      await tester.pumpAndSettle();
      expect(find.byType(TrackListRow), findsNWidgets(4));
      expect(
        container.read(selectedCollectionIdProvider),
        playlistCollection.id,
      );

      await tester.tap(find.bySemanticsLabel('Back to library list'));
      await tester.pumpAndSettle();
      expect(
        container.read(selectedCollectionIdProvider),
        playlistCollection.id,
      );
      expect(find.byType(LibrarySourceRail), findsOneWidget);
    },
  );

  testWidgets(
    'Cards shows three columns at 1641, two at 1280, and falls back narrow',
    (tester) async {
      var (container, _) = await pumpLibrary(tester, width: 1641);
      container
          .read(libraryRowDensityOverrideProvider.notifier)
          .set(LibraryRowDensity.cards);
      await tester.pumpAndSettle();
      expect(find.byType(TrackListCard), findsNWidgets(4));
      final card1 = tester.getRect(find.byType(TrackListCard).at(0));
      final card2 = tester.getRect(find.byType(TrackListCard).at(1));
      final card3 = tester.getRect(find.byType(TrackListCard).at(2));
      final card4 = tester.getRect(find.byType(TrackListCard).at(3));
      expect(card1.top, closeTo(card2.top, 0.5));
      expect(card2.top, closeTo(card3.top, 0.5));
      expect(card4.top, greaterThan(card1.bottom));
      expect(card3.left, greaterThan(card2.left));

      (container, _) = await pumpLibrary(tester, width: 1280);
      container
          .read(libraryRowDensityOverrideProvider.notifier)
          .set(LibraryRowDensity.cards);
      await tester.pumpAndSettle();
      expect(find.byType(TrackListCard), findsNWidgets(4));
      final twoCol1 = tester.getRect(find.byType(TrackListCard).at(0));
      final twoCol2 = tester.getRect(find.byType(TrackListCard).at(1));
      final twoCol3 = tester.getRect(find.byType(TrackListCard).at(2));
      expect(twoCol1.top, closeTo(twoCol2.top, 0.5));
      expect(twoCol3.top, greaterThan(twoCol1.bottom));

      (container, _) = await pumpLibrary(tester, width: 480);
      container
          .read(libraryRowDensityOverrideProvider.notifier)
          .set(LibraryRowDensity.cards);
      await tester.pumpAndSettle();
      await tester.tap(find.text('samples'));
      await tester.pumpAndSettle();
      expect(find.byType(TrackListCard), findsNothing);
      expect(
        container.read(libraryRowDensityProvider),
        LibraryRowDensity.cards,
      );
      expect(
        tester.getSize(find.byType(TrackListRow).first).height,
        LibraryRowDensity.comfortable.heightFor(narrow: true),
      );
    },
  );

  testWidgets('dock and narrow header controls press at 48 px', (tester) async {
    await pumpLibrary(tester, width: 1280);
    expect(tester.getSize(find.byType(LibraryFilterField)).height, 48);
    expect(
      tester.getSize(find.bySemanticsLabel(RegExp('Sort tracks'))).height,
      48,
    );
    expect(
      tester.getSize(find.bySemanticsLabel(RegExp('Compact rows'))).height,
      48,
    );
    expect(
      tester.getSize(find.bySemanticsLabel(RegExp('Comfortable rows'))).height,
      48,
    );
    expect(tester.getSize(find.bySemanticsLabel(RegExp('Cards'))).height, 48);
    final menu = find.byWidgetPredicate(
      (w) => w is LibraryIconButton && w.semanticsLabel == 'Collection actions',
    );
    expect(tester.getSize(menu).height, 48);

    await pumpLibrary(tester, width: 480);
    await tester.tap(find.text('samples'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(LibraryPaneBackButton)).height, 48);
    expect(tester.getSize(find.byType(LibraryRowDensityButton)).height, 48);
    expect(tester.getSize(find.byType(LibraryFilterField)).height, 48);
    final narrowMenu = find.byWidgetPredicate(
      (w) => w is LibraryIconButton && w.semanticsLabel == 'Collection actions',
    );
    expect(tester.getSize(narrowMenu).height, 48);
  });

  testWidgets(
    'library does not overflow at reference widths and 1.3 text scale',
    (tester) async {
      final overflows = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.toString();
        if (text.contains('overflowed')) overflows.add(text);
        previous?.call(details);
      };
      try {
        for (final width in [326.0, 480.0, 1024.0, 1280.0, 1641.0]) {
          await pumpLibrary(tester, width: width, height: 650, textScale: 1.3);
          // Narrow list page.
          expect(find.byType(LibrarySourceRail), findsOneWidget);
          if (width < 1024) {
            await tester.tap(find.text('samples'));
            await tester.pumpAndSettle();
          }
          expect(find.byType(TrackListRow), findsNWidgets(4), reason: '$width');
        }
      } finally {
        FlutterError.onError = previous;
      }
      expect(overflows, isEmpty, reason: 'overflowed: $overflows');
    },
  );

  testWidgets(
    'history session rows show covers, BPM range, live/resume and headings',
    (tester) async {
      final transport = FakeLibraryTransport(
        historySessionPreviewHandler: (sessionId) async {
          if (sessionId == historyOpen.id) {
            return const HistorySessionPreview(
              tracks: [
                HistorySessionPreviewTrack(
                  trackId: 't1',
                  location: 'file:///t1.wav',
                ),
                HistorySessionPreviewTrack(
                  trackId: 't2',
                  location: 'file:///t2.wav',
                ),
                HistorySessionPreviewTrack(
                  trackId: 't3',
                  location: 'file:///t3.wav',
                ),
                HistorySessionPreviewTrack(
                  trackId: 't4',
                  location: 'file:///t4.wav',
                ),
                HistorySessionPreviewTrack(
                  trackId: 't5',
                  location: 'file:///t5.wav',
                ),
              ],
              minBpm: 78.2,
              maxBpm: 99.4,
            );
          }
          return const HistorySessionPreview(
            tracks: [
              HistorySessionPreviewTrack(
                trackId: 't1',
                location: 'file:///t1.wav',
              ),
            ],
            minBpm: 90,
            maxBpm: 90,
          );
        },
      );
      await pumpLibrary(
        tester,
        width: 480,
        sessions: [historyOpen, historyOld],
        canResume: true,
        transport: transport,
      );
      await tester.tap(find.bySemanticsLabel('History'));
      await tester.pumpAndSettle();
      expect(find.byType(HistorySessionRow), findsNWidgets(2));
      expect(find.text('Today'), findsOneWidget);
      expect(
        find.text(historyDayHeading(historyOld.startedAt)),
        findsOneWidget,
      );
      expect(find.textContaining('78–99 BPM'), findsOneWidget);
      expect(find.textContaining('90 BPM'), findsOneWidget);
      expect(find.text('live'), findsOneWidget);
      final mosaics = tester.widgetList<HistoryCoverMosaic>(
        find.byType(HistoryCoverMosaic),
      );
      expect(mosaics.first.size, 56);
      expect(mosaics.first.tracks, hasLength(4));

      // A 390 phone leaves only 326 px beside the rail: covers shrink and the
      // live pill turns into a dot.
      final (_, _) = await pumpLibrary(
        tester,
        width: 390,
        sessions: [historyOpen, historyOld],
        canResume: true,
        transport: transport,
      );
      await tester.tap(find.bySemanticsLabel('History'));
      await tester.pumpAndSettle();
      final phoneMosaic = tester.widget<HistoryCoverMosaic>(
        find.byType(HistoryCoverMosaic).first,
      );
      expect(phoneMosaic.size, 44);
      expect(find.text('live'), findsNothing);
      expect(find.byType(HistoryLiveMarker), findsWidgets);

      // Dock: no day headings, cover 40, live marker is a dot.
      final (_, _) = await pumpLibrary(
        tester,
        width: 1280,
        sessions: [historyOpen, historyOld],
        canResume: true,
        transport: transport,
      );
      await tester.tap(find.bySemanticsLabel('History'));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsNothing);
      expect(
        tester
            .widget<HistoryCoverMosaic>(find.byType(HistoryCoverMosaic).first)
            .size,
        40,
      );
      expect(find.text('live'), findsNothing);
      expect(find.textContaining('78–99 BPM'), findsWidgets);
    },
  );

  testWidgets(
    'history previews batch unresolved path resolution across sessions',
    (tester) async {
      final transport = FakeLibraryTransport(
        historySessionPreviewHandler: (sessionId) async {
          return HistorySessionPreview(
            tracks: [
              HistorySessionPreviewTrack(location: 'file:///$sessionId.wav'),
            ],
            minBpm: 80,
            maxBpm: 100,
          );
        },
        resolveTracksForPathsHandler: (paths) async => [
          for (final path in paths)
            ResolvedLibraryTrack(
              requestPath: path,
              track: _track('resolved-${path.split('/').last}', 'Resolved'),
            ),
        ],
      );
      final (container, _) = await pumpLibrary(
        tester,
        width: 480,
        sessions: [historyOpen, historyOld],
        transport: transport,
      );
      await tester.tap(find.bySemanticsLabel('History'));
      await tester.pumpAndSettle();
      expect(find.byType(HistorySessionRow), findsNWidgets(2));
      expect(transport.historySessionPreviewCalls, [
        historyOpen.id,
        historyOld.id,
      ]);
      expect(transport.resolveTracksForPathsCalls, hasLength(1));
      expect(
        transport.resolveTracksForPathsCalls.single,
        unorderedEquals(['/s-open.wav', '/s-old.wav']),
      );
      expect(find.textContaining('80–100 BPM'), findsNWidgets(2));
      final mosaics = tester.widgetList<HistoryCoverMosaic>(
        find.byType(HistoryCoverMosaic),
      );
      expect(
        mosaics.map((mosaic) => mosaic.tracks.single.trackId),
        containsAll(['resolved-s-open.wav', 'resolved-s-old.wav']),
      );

      // A refresh tick recomputes the batch once, not once per mounted row.
      container.read(historyRefreshTickProvider.notifier).bump();
      await tester.pumpAndSettle();
      expect(transport.historySessionPreviewCalls, hasLength(4));
      expect(transport.resolveTracksForPathsCalls, hasLength(2));

      // Opening the session detail reuses the same batched previews.
      await tester.tap(find.text('Tuesday practice'));
      await tester.pumpAndSettle();
      expect(transport.historySessionPreviewCalls, hasLength(4));
      expect(transport.resolveTracksForPathsCalls, hasLength(2));
    },
  );

  testWidgets('missing history preview leaves plain tiles and the row works', (
    tester,
  ) async {
    final transport = FakeLibraryTransport(
      historySessionPreviewHandler: (_) async => throw StateError('missing'),
    );
    final (_, _) = await pumpLibrary(
      tester,
      width: 480,
      sessions: [historyOpen],
      transport: transport,
    );
    await tester.tap(find.bySemanticsLabel('History'));
    await tester.pumpAndSettle();
    expect(find.byType(HistorySessionRow), findsOneWidget);
    expect(find.textContaining('BPM'), findsNothing);
    final mosaic = tester.widget<HistoryCoverMosaic>(
      find.byType(HistoryCoverMosaic),
    );
    expect(mosaic.tracks, isEmpty);
    expect(find.byIcon(LucideIcons.history), findsWidgets);

    await tester.tap(find.text('Tuesday practice'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryPane), findsNothing);
  });

  testWidgets(
    'cards step in reading order and End keeps the last card in view',
    (tester) async {
      final many = [
        for (var i = 0; i < 30; i++)
          _track('m$i', 'Track $i', artist: 'Artist $i', bpm: 120, key: '8A'),
      ];
      final (container, _) = await pumpLibrary(
        tester,
        width: 1280,
        height: 360,
        collectionTracks: many,
        collections: const [folderCollection],
      );
      container
          .read(libraryRowDensityOverrideProvider.notifier)
          .set(LibraryRowDensity.cards);
      await tester.pumpAndSettle();
      expect(find.byType(TrackListCard), findsWidgets);

      await tester.tap(find.text('Track 0'));
      await tester.pumpAndSettle();
      expect(container.read(focusedTrackRowIndexProvider), 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(container.read(focusedTrackRowIndexProvider), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(container.read(focusedTrackRowIndexProvider), 2);

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(container.read(focusedTrackRowIndexProvider), 29);
      final lastCard = find.byWidgetPredicate(
        (w) => w is TrackListCard && w.index == 29,
      );
      expect(lastCard, findsOneWidget);
      final cardRect = tester.getRect(lastCard);
      expect(cardRect.bottom, lessThanOrEqualTo(360.0));
    },
  );

  test(
    'BPM range formatting rounds, collapses equal values, and omits none',
    () {
      expect(formatHistoryBpmRange(78.2, 96.4), '78–96 BPM');
      expect(formatHistoryBpmRange(90.1, 90.2), '90 BPM');
      expect(formatHistoryBpmRange(null, null), '');
      expect(formatHistoryBpmRange(88, 88), '88 BPM');
    },
  );
}
