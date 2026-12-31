import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/history_detail_pane.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/track_list_row.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_choice_list.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';
import 'support/row_drag.dart';

class _RecordingHistoryTransport extends FakeLibraryTransport {
  final renameCalls = <({String sessionId, String title})>[];
  final renderCalls =
      <({String sessionId, HistoryExportFormatSetting format})>[];
  final exportCalls =
      <
        ({String sessionId, HistoryExportFormatSetting format, String destPath})
      >[];

  @override
  Future<void> renameHistorySession({
    required String sessionId,
    required String title,
  }) async {
    renameCalls.add((sessionId: sessionId, title: title));
  }

  @override
  Future<String> renderHistorySession({
    required String sessionId,
    required HistoryExportFormatSetting format,
  }) async {
    renderCalls.add((sessionId: sessionId, format: format));
    return '';
  }

  @override
  Future<void> exportHistorySession({
    required String sessionId,
    required HistoryExportFormatSetting format,
    required String destPath,
  }) async {
    exportCalls.add((sessionId: sessionId, format: format, destPath: destPath));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const session = HistorySessionSummary(
    id: 's1',
    title: 'Friday set',
    startedAt: '2026-10-01T20:00:00',
    lastActivityAt: '2026-10-01T21:00:00',
    closed: false,
    entryCount: 2,
  );
  const entry = HistoryEntryInfo(
    id: 'e1',
    deck: 0,
    trackId: 't1',
    location: 'file:///tmp/samples/demo.wav',
    title: 'Demo Track',
    artist: 'Artist',
    album: 'Album',
    bpm: 128,
    key: '8A',
    isrc: 'USABC1234567',
    startedAt: '2026-10-01T20:14:00',
    endedAt: '2026-10-01T20:18:00',
    playedDurationMs: 222000,
  );
  const entryB = HistoryEntryInfo(
    id: 'e2',
    deck: 1,
    location: '/tmp/samples/other.wav',
    title: 'Other Track',
    artist: 'Someone Else',
    startedAt: '2026-10-01T20:20:00',
    playedDurationMs: 60000,
  );

  var pumpCount = 0;

  Future<ProviderContainer> pumpPane(
    WidgetTester tester, {
    List<HistorySessionSummary> sessions = const [session],
    List<HistoryEntryInfo> entries = const [entry, entryB],
    double width = 1000,
    double height = 600,
    bool narrow = false,
  }) async {
    final theme = MixarThemeData.light();
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        // A fresh key per pump: `pumpWidget` otherwise reuses the container, so
        // a second call in the same test would keep the first call's overrides.
        key: ValueKey(pumpCount++),
        overrides: [
          historySessionsProvider.overrideWith((ref) async => sessions),
          historyEntriesProvider.overrideWith((ref) async => entries),
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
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
                child: const HistoryDetailPane(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(HistoryDetailPane)),
    );
  }

  testWidgets('renders one list row per entry', (tester) async {
    await pumpPane(tester);

    expect(find.byType(TrackListRow), findsNWidgets(2));
    expect(find.byType(ListView), findsOneWidget);
    expect(find.text('Demo Track'), findsOneWidget);
    expect(find.text('Other Track'), findsOneWidget);
  });

  testWidgets(
    'comfortable rows show title, artist, play span, duration, tempo and key',
    (tester) async {
      await pumpPane(tester, width: 1100, entries: const [entry]);

      final row = find.byType(TrackListRow);
      for (final label in [
        'Demo Track',
        'Artist',
        '20:14 → 20:18',
        '3:42',
        '128.0',
        formatDeckKey(entry.key, KeyDisplayMode.musical),
      ]) {
        expect(
          find.descendant(of: row, matching: find.text(label)),
          findsOneWidget,
          reason: 'missing "$label"',
        );
      }
      expect(find.text('Album'), findsNothing);
      expect(find.text('USABC1234567'), findsNothing);
      expect(find.byKey(kTrailingMetaKey), findsNothing);
    },
  );

  testWidgets('rows show the deck letter and position', (tester) async {
    await pumpPane(tester, width: 1100);

    // B (deck 1) is 'Other Track' at position #2.
    expect(find.text('B'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.bySemanticsLabel('Deck B'), findsOneWidget);
  });

  testWidgets('artist and play metadata align under the title', (tester) async {
    await pumpPane(tester, width: 1100, entries: const [entry]);
    final titleLeft = tester.getTopLeft(find.text('Demo Track')).dx;
    final artistLeft = tester.getTopLeft(find.text('Artist')).dx;
    expect(artistLeft, closeTo(titleLeft, 0.5));

    await pumpPane(
      tester,
      width: 1100,
      entries: const [
        HistoryEntryInfo(
          id: 'e1',
          deck: 0,
          location: 'file:///tmp/samples/palawan.opus',
          title: 'Palawan',
          startedAt: '2026-10-01T10:26:00',
          endedAt: '2026-10-01T10:27:00',
          playedDurationMs: 39000,
        ),
      ],
    );
    final bareTitleLeft = tester.getTopLeft(find.text('Palawan')).dx;
    final spanLeft = tester.getTopLeft(find.text('10:26 → 10:27')).dx;
    expect(spanLeft, closeTo(bareTitleLeft, 0.5));
  });

  testWidgets('clicking a row focuses it and highlights only that row', (
    tester,
  ) async {
    final container = await pumpPane(tester);
    final theme = MixarThemeData.light();
    Color rowColor(int index) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(TrackListRow).at(index),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).color!;
    }

    // The first row is focused by default, exactly as the track list behaves.
    expect(container.read(focusedTrackRowIndexProvider), 0);
    expect(rowColor(0), libraryListSelectedRowColor(theme));
    expect(rowColor(1), theme.colors.card);

    await tester.tap(find.text('Other Track'));
    await tester.pumpAndSettle();

    expect(container.read(focusedTrackRowIndexProvider), 1);
    expect(rowColor(1), libraryListSelectedRowColor(theme));
    expect(rowColor(0), theme.colors.card);
  });

  testWidgets('row drag attaches after the engine starts', (tester) async {
    final container = await pumpPane(tester);
    expect(rowDragSources(), findsNothing);

    container.read(engineUiProvider.notifier).setRunning(true);
    await tester.pumpAndSettle();

    expect(rowDragSources(), findsWidgets);
  });

  testWidgets('arrow keys move the focused row, like the track list', (
    tester,
  ) async {
    final container = await pumpPane(tester);
    await tester.tap(find.text('Demo Track'));
    await tester.pumpAndSettle();
    expect(container.read(focusedTrackRowIndexProvider), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(container.read(focusedTrackRowIndexProvider), 1);
  });

  testWidgets('a row opens the shared actions menu', (tester) async {
    await pumpPane(tester);
    // Scope to the row: the toolbar's session menu uses the same ⋯ icon.
    await tester.tap(
      find.descendant(
        of: find.byType(TrackListRow).first,
        matching: find.byIcon(LucideIcons.ellipsisVertical),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Load to deck'), findsOneWidget);
  });

  testWidgets('publishes the focused row payload for controller load', (
    tester,
  ) async {
    final container = await pumpPane(tester);
    expect(
      container.read(focusedTrackPayloadProvider).payload,
      payloadFromHistoryEntry(entry),
    );

    // The same global payload the library list publishes, so MIDI "load focused
    // row" acts on the history row that is highlighted.
    container.read(focusedTrackRowIndexProvider.notifier).navigate(1);
    await tester.pump();
    expect(
      container.read(focusedTrackPayloadProvider).payload,
      payloadFromHistoryEntry(entryB),
    );
  });

  testWidgets('clears the focused payload when the list unmounts', (
    tester,
  ) async {
    final theme = MixarThemeData.light();
    final scopeKey = GlobalKey();
    Widget app({required bool showList}) => ProviderScope(
      key: scopeKey,
      overrides: [
        historySessionsProvider.overrideWith((ref) async => const [session]),
        historyEntriesProvider.overrideWith(
          (ref) async => const [entry, entryB],
        ),
        appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
      ],
      child: MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: Scaffold(
          body: showList
              ? const SizedBox(
                  width: 800,
                  height: 400,
                  child: HistoryDetailPane(),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );

    await tester.pumpWidget(app(showList: true));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HistoryDetailPane)),
    );
    expect(container.read(focusedTrackPayloadProvider).payload, isNotNull);

    await tester.pumpWidget(app(showList: false));
    await tester.pumpAndSettle();
    // A controller "load" after teardown must no-op, not load a stale row.
    expect(container.read(focusedTrackPayloadProvider).payload, isNull);
    expect(container.read(focusedTrackPayloadProvider).owner, isNull);
  });

  testWidgets('the history layout switch changes Compact and Comfortable', (
    tester,
  ) async {
    final container = await pumpPane(tester);
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );
    expect(
      tester.getSize(find.byType(TrackListRow).first).height,
      LibraryRowDensity.comfortable.heightFor(narrow: false),
    );

    await tester.tap(find.bySemanticsLabel('Compact rows'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.compact,
    );
    expect(
      tester.getSize(find.byType(TrackListRow).first).height,
      LibraryRowDensity.compact.heightFor(narrow: false),
    );
    expect(find.bySemanticsLabel('Cards'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Comfortable rows'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryRowDensityProvider),
      LibraryRowDensity.comfortable,
    );
  });

  testWidgets(
    'Cards falls back to Comfortable in History and keeps the choice',
    (tester) async {
      final container = await pumpPane(tester, width: 1200);
      container
          .read(libraryRowDensityOverrideProvider.notifier)
          .set(LibraryRowDensity.cards);
      await tester.pumpAndSettle();
      expect(
        container.read(libraryRowDensityProvider),
        LibraryRowDensity.cards,
      );
      expect(find.byType(TrackListCard), findsNothing);
      expect(find.byType(TrackListRow), findsNWidgets(2));
      expect(
        tester.getSize(find.byType(TrackListRow).first).height,
        LibraryRowDensity.comfortable.heightFor(narrow: false),
      );
      expect(find.bySemanticsLabel('Cards'), findsNothing);
    },
  );

  testWidgets('compact history rows keep title, duration, tempo and key', (
    tester,
  ) async {
    final container = await pumpPane(tester);
    expect(find.text('Artist'), findsOneWidget);

    container
        .read(libraryRowDensityOverrideProvider.notifier)
        .set(LibraryRowDensity.compact);
    await tester.pumpAndSettle();

    expect(find.text('Artist'), findsNothing);
    expect(find.text('Demo Track'), findsOneWidget);
    expect(find.text('3:42'), findsOneWidget);
    expect(find.text('128.0'), findsOneWidget);
    expect(find.byKey(kTrailingMetaKey), findsNothing);
  });

  testWidgets('the filter narrows the list', (tester) async {
    final container = await pumpPane(tester);
    expect(find.byType(TrackListRow), findsNWidgets(2));

    container.read(historyEntryFilterProvider.notifier).set('Other');
    await tester.pumpAndSettle();

    expect(find.byType(TrackListRow), findsOneWidget);
    expect(find.text('Other Track'), findsOneWidget);
    expect(find.text('Demo Track'), findsNothing);
  });

  testWidgets('an unmatched filter shows the empty-filter message', (
    tester,
  ) async {
    final container = await pumpPane(tester);
    container.read(historyEntryFilterProvider.notifier).set('zzz');
    await tester.pumpAndSettle();

    expect(find.text('No matching entries'), findsOneWidget);
    expect(find.byType(TrackListRow), findsNothing);
  });

  testWidgets('an empty session shows the no-plays message', (tester) async {
    await pumpPane(tester, entries: const []);
    expect(find.text('No plays logged in this session'), findsOneWidget);
  });

  testWidgets('no session shows the select-session message', (tester) async {
    await pumpPane(tester, sessions: const []);
    expect(find.text('Select a history session'), findsOneWidget);
  });

  testWidgets('long play metadata stays inside narrow and dock rows', (
    tester,
  ) async {
    final overflows = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.toString();
      if (text.contains('overflowed')) overflows.add(text);
      previous?.call(details);
    };
    try {
      for (final (width, narrow) in [
        (390.0, true),
        (480.0, true),
        (1000.0, false),
        (1400.0, false),
      ]) {
        await pumpPane(
          tester,
          width: width,
          narrow: narrow,
          entries: const [
            HistoryEntryInfo(
              id: 'e1',
              deck: 0,
              location: '/tmp/samples/a-really-long-file-name-goes-here.wav',
              title: 'A Long Title For Wrapping',
              artist: 'A Really Very Extremely Long Artist Name Indeed',
              album: 'A Long Album Title',
              isrc: 'USABC1234567',
              bpm: 128,
              key: '8A',
              startedAt: '2026-10-01T20:14:00',
              endedAt: '2026-10-01T20:18:00',
              playedDurationMs: 222000,
            ),
          ],
        );

        final row = tester.getRect(find.byType(TrackListRow));
        expect(find.text('A Long Title For Wrapping'), findsOneWidget);
        final titleRect = tester.getRect(
          find.text('A Long Title For Wrapping'),
        );
        expect(titleRect.bottom, lessThanOrEqualTo(row.bottom + 0.5));
      }
    } finally {
      FlutterError.onError = previous;
    }
    expect(overflows, isEmpty, reason: 'overflowed: $overflows');
  });

  Future<({Future<void> pending})> openSessionAction(
    WidgetTester tester,
    FakeLibraryTransport transport,
    Future<void> Function(BuildContext context, WidgetRef ref) action,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late Future<void> pending;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryTransportProvider.overrideWith((ref) async => transport),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Builder(
                builder: (context) => GestureDetector(
                  onTap: () {
                    pending = action(context, ref);
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return (pending: pending);
  }

  testWidgets(
    'choosing a format does not export until Export session is pressed',
    (tester) async {
      final transport = _RecordingHistoryTransport();
      addTearDown(transport.dispose);
      final previous = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final pending = (await openSessionAction(
          tester,
          transport,
          (context, ref) => HistoryDetailPane.exportSession(
            context,
            ref,
            session.id,
            sessionTitle: session.title,
          ),
        )).pending;
        expect(find.text('Export history session'), findsOneWidget);
        expect(find.text('Friday set'), findsOneWidget);
        final listFinder = find.byType(
          MixarChoiceList<HistoryExportFormatSetting>,
        );
        expect(
          tester
              .widget<MixarChoiceList<HistoryExportFormatSetting>>(listFinder)
              .value,
          HistoryExportFormatSetting.csv,
        );
        expect(
          find.text('Track, artist, time and deck in a spreadsheet.'),
          findsOneWidget,
        );
        expect(
          find.text('A playlist file for players and DJ apps.'),
          findsOneWidget,
        );
        expect(
          find.text('A readable list for sharing or printing.'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(AppButton, 'Export session'),
          findsOneWidget,
        );

        await tester.tap(find.text('M3U8'));
        await tester.pumpAndSettle();
        expect(find.text('Export history session'), findsOneWidget);
        expect(transport.renderCalls, isEmpty);
        expect(transport.exportCalls, isEmpty);
        expect(
          tester
              .widget<MixarChoiceList<HistoryExportFormatSetting>>(listFinder)
              .value,
          HistoryExportFormatSetting.m3U8,
        );

        await tester.tap(find.widgetWithText(AppButton, 'Export session'));
        await tester.pumpAndSettle();
        await pending;
        expect(transport.renderCalls, hasLength(1));
        expect(
          transport.renderCalls.single.format,
          HistoryExportFormatSetting.m3U8,
        );
        expect(transport.exportCalls, isEmpty);
        expect(find.text('Export history session'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = previous;
      }
    },
  );

  testWidgets('rename: the name is selected and Enter renames; empty is off', (
    tester,
  ) async {
    final transport = _RecordingHistoryTransport();
    addTearDown(transport.dispose);
    final pending = (await openSessionAction(
      tester,
      transport,
      (context, ref) => HistoryDetailPane.renameSession(context, ref, session),
    )).pending;
    expect(find.text('Rename session'), findsOneWidget);

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.controller.text, 'Friday set');
    expect(editable.controller.selection.baseOffset, 0);
    expect(editable.controller.selection.extentOffset, 'Friday set'.length);
    expect(editable.focusNode.hasFocus, isTrue);

    await tester.enterText(find.byType(EditableText), '   ');
    await tester.pump();
    final findRename = find.widgetWithText(AppButton, 'Rename');
    expect(tester.widget<AppButton>(findRename).onPress, isNull);

    await tester.enterText(find.byType(EditableText), 'New name');
    await tester.pump();
    expect(tester.widget<AppButton>(findRename).onPress, isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await pending;
    expect(transport.renameCalls, [(sessionId: session.id, title: 'New name')]);
    expect(find.text('Rename session'), findsNothing);
  });

  group('payloadFromHistoryEntry', () {
    test('uses the library id and normalizes the file URI', () {
      final payload = payloadFromHistoryEntry(entry);

      expect(payload.source, TrackDragSource.library);
      expect(payload.trackId, 't1');
      expect(payload.path, '/tmp/samples/demo.wav');
      expect(payload.title, 'Demo Track');
    });

    test('falls back to the path when the entry has no track id', () {
      final payload = payloadFromHistoryEntry(entryB);

      expect(payload.source, TrackDragSource.filesystem);
      expect(payload.trackId, isNull);
      expect(payload.path, '/tmp/samples/other.wav');
      expect(payload.title, 'Other Track');
    });
  });

  group('formatHistoryPlaySpan', () {
    test('drops the duplicated date for a single-day play', () {
      expect(
        formatHistoryPlaySpan('2026-10-01T20:14:00', '2026-10-01T20:18:00'),
        '20:14 → 20:18',
      );
    });

    test('keeps both full timestamps when the play crosses midnight', () {
      expect(
        formatHistoryPlaySpan('2026-10-01T23:55:00', '2026-10-02T00:05:00'),
        '2026-10-01 23:55 → 2026-10-02 00:05',
      );
    });

    test('marks an open entry as live', () {
      expect(
        formatHistoryPlaySpan('2026-10-01T20:14:00', null),
        '2026-10-01 20:14 → live',
      );
    });

    test('falls back gracefully on unparseable timestamps', () {
      expect(
        formatHistoryPlaySpan('not-a-date', 'also-not-a-date'),
        'not-a-date → also-not-a-date',
      );
    });
  });
}
