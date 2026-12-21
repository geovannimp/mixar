import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/mixer/waveform/waveform_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/mixer/deck_grid_host.dart';
import 'package:gui_flutter/widgets/mixer/deck_grid_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'support/fake_library_transport.dart';
import 'support/load_font.dart';
import 'support/mixar_material_app.dart';

typedef _GridSave = ({
  String trackId,
  double bpm,
  double firstBeatSecs,
  bool replace,
});

class _GridLibrary extends FakeLibraryTransport {
  final saves = <_GridSave>[];
  bool rejectSaves = false;

  @override
  Future<void> saveBeatGrid({
    required String trackId,
    required double bpm,
    required double firstBeatSecs,
    required bool replace,
  }) async {
    saves.add((
      trackId: trackId,
      bpm: bpm,
      firstBeatSecs: firstBeatSecs,
      replace: replace,
    ));
    if (rejectSaves) {
      throw StateError('save rejected');
    }
  }
}

BeatGridData _gridData(
  int firstBeatMs, {
  double bpm = 120,
  int downbeatOffset = 0,
  bool singleSegment = false,
  int? firstSegmentBeats = 16,
  int? firstSegmentSpanMs,
  int secondDownbeatOffset = 0,
}) => BeatGridData(
  bpm: bpm,
  firstBeatMs: firstBeatMs,
  firstDownbeatMs: firstBeatMs + (downbeatOffset * 60000 / bpm).round(),
  beatsPerBar: 4,
  beatUnit: 4,
  segmentCount: singleSegment ? 1 : 2,
  segments: [
    BeatGridSegmentData(
      startTimeMs: firstBeatMs,
      bpm: bpm,
      beatsPerBar: 4,
      beatUnit: 4,
      startBeatIndex: 0,
      beatsToNext: firstSegmentBeats,
      downbeatOffsetBeats: downbeatOffset,
    ),
    if (!singleSegment)
      BeatGridSegmentData(
        startTimeMs:
            firstBeatMs +
            (firstSegmentSpanMs ?? (firstSegmentBeats! * 60000 / bpm).round()),
        bpm: 100,
        beatsPerBar: 4,
        beatUnit: 4,
        startBeatIndex: firstSegmentBeats!,
        downbeatOffsetBeats: secondDownbeatOffset,
      ),
  ],
);

Future<_GridLibrary> _pumpGrid(
  WidgetTester tester,
  int firstBeatMs, {
  double bpm = 120,
  int downbeatOffset = 0,
  bool singleSegment = false,
  int? firstSegmentBeats = 16,
  int? firstSegmentSpanMs,
  int secondDownbeatOffset = 0,
  int playheadMs = 250,
  Future<BeatGridData?> Function(BeatGridData)? read,
  String Function()? trackId,
  ValueNotifier<bool>? active,
}) async {
  final library = _GridLibrary();
  final theme = MixarThemeData.dark();
  final grid = _gridData(
    firstBeatMs,
    bpm: bpm,
    downbeatOffset: downbeatOffset,
    singleSegment: singleSegment,
    firstSegmentBeats: firstSegmentBeats,
    firstSegmentSpanMs: firstSegmentSpanMs,
    secondDownbeatOffset: secondDownbeatOffset,
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        appSettingsProvider.overrideWith((_) async => defaultAppSettings()),
        libraryTransportProvider.overrideWith((_) async => library),
        deckTrackIdProvider(0)
            .overrideWith((_) => trackId?.call() ?? 'tempo-map'),
        deckPositionMsProvider(0).overrideWith((_) => playheadMs),
        beatGridFetchProvider('tempo-map')
            .overrideWith((_) async => read == null ? grid : await read(grid)),
        if (trackId != null)
          beatGridFetchProvider('next-track')
              .overrideWith((_) async => _gridData(500, bpm: 140)),
      ],
      child: mixarTestMaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: active == null
                  ? const DeckGridHost(deckId: 0, hasTrack: true)
                  : ValueListenableBuilder<bool>(
                      valueListenable: active,
                      builder: (context, isActive, _) => DeckGridHost(
                        deckId: 0,
                        hasTrack: true,
                        active: isActive,
                      ),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return library;
}

ProviderContainer _providerContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(DeckGridHost)));

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is MixerButton && widget.semanticsLabel == label,
);

/// Pumps a Grid panel at its 81 px width, the narrowest the deck gets in the
/// 4-deck 1024x768 minimum layout.
Future<void> pumpNarrowGrid(
  WidgetTester tester, {
  required ValueChanged<double> onBpmSubmit,
  double height = 168,
  double bpm = 120,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appSettingsProvider.overrideWith((_) async => defaultAppSettings()),
      ],
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 81,
              height: height,
              child: DeckGridPanel(
                bpm: bpm,
                onSetDownbeat: () {},
                onNudgeBack: () {},
                onNudgeForward: () {},
                onBpmDown: () {},
                onBpmUp: () {},
                onBpmSubmit: onBpmSubmit,
                hasTrack: true,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('nudge and BPM edit preserve the tempo map without a dialog', (
    tester,
  ) async {
    final library = await _pumpGrid(tester, 500);
    await tester.tap(_button('Nudge grid forward'));
    await tester.pumpAndSettle();
    expect(find.text('Replace variable-tempo grid?'), findsNothing);
    await tester.tap(_button('Increase BPM'));
    await tester.pumpAndSettle();
    expect(find.text('Replace variable-tempo grid?'), findsNothing);
    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 120.0, firstBeatSecs: 0.51, replace: false),
      (trackId: 'tempo-map', bpm: 120.01, firstBeatSecs: 0.51, replace: false),
    ]);
  });

  testWidgets('nudging a segmented grid back stops at zero', (tester) async {
    final library = await _pumpGrid(tester, 0);
    await tester.tap(_button('Nudge grid back'));
    await tester.pumpAndSettle();
    expect(find.text('Replace variable-tempo grid?'), findsNothing);
    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 120.0, firstBeatSecs: 0.0, replace: false),
    ]);
  });

  for (final hasGrid in [true, false]) {
    testWidgets(
      'nudging a ${hasGrid ? 'constant' : 'missing'} grid back stops at zero',
      (tester) async {
        final library = await _pumpGrid(
          tester,
          0,
          singleSegment: true,
          firstSegmentBeats: null,
          read: hasGrid ? null : (_) async => null,
        );
        await tester.tap(_button('Nudge grid back'));
        await tester.pumpAndSettle();
        expect(library.saves.single.firstBeatSecs, 0.0);
        expect(library.saves.single.bpm, hasGrid ? 120.0 : 128.0);
      },
    );
  }

  testWidgets('grid edits wait for the initial grid read', (tester) async {
    final library = await _pumpGrid(
      tester,
      500,
      read: (_) => Completer<BeatGridData?>().future,
    );
    final nudge = _button('Nudge grid forward');
    expect(tester.widget<MixerButton>(nudge).onPress, isNull);
    await tester.tap(nudge);
    await tester.pumpAndSettle();
    expect(library.saves, isEmpty);
  });

  testWidgets('focus and blur do not round an untouched imported BPM', (
    tester,
  ) async {
    final library = await _pumpGrid(tester, 500, bpm: 120.004);
    final editable = find.byType(EditableText);
    await tester.tap(editable);
    await tester.pump();
    final field = tester.widget<EditableText>(editable);
    expect(field.controller.text, '120.00');
    expect(field.focusNode.hasFocus, isTrue);
    field.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(library.saves, isEmpty);

    await tester.enterText(editable, '121');
    field.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 121.0, firstBeatSecs: 0.5, replace: false),
    ]);
  });

  testWidgets('undoing typed changes does not round an imported BPM', (
    tester,
  ) async {
    final library = await _pumpGrid(tester, 500, bpm: 120.004);
    final editable = find.byType(EditableText);
    await tester.enterText(editable, '121');
    await tester.enterText(editable, '120.00');
    tester.widget<EditableText>(editable).focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(library.saves, isEmpty);
  });

  for (final reenter in [false, true]) {
    testWidgets(
      reenter
          ? 're-entering a previous BPM wins over a focused update'
          : 'an untouched field follows a focused BPM update on blur',
      (tester) async {
        final library = await _pumpGrid(tester, 500);
        final editable = find.byType(EditableText);
        await tester.tap(editable);
        await tester.pump();
        final container = _providerContainer(tester);
        container
            .read(trackBeatGridsProvider.notifier)
            .set('tempo-map', _gridData(500, bpm: 130));
        await tester.pump();
        final field = tester.widget<EditableText>(editable);
        expect(field.controller.text, '120.00');

        if (reenter) {
          await tester.enterText(editable, '120.0');
          await tester.enterText(editable, '120.00');
        }
        field.focusNode.unfocus();
        await tester.pumpAndSettle();
        expect(
          library.saves.map((save) => save.bpm),
          reenter ? [120.0] : <double>[],
        );
        expect(field.controller.text, reenter ? '120.00' : '130.00');
      },
    );
  }

  testWidgets('blurring again does not retry a rejected BPM save', (
    tester,
  ) async {
    final library = await _pumpGrid(tester, 500);
    library.rejectSaves = true;
    final editable = find.byType(EditableText);
    await tester.enterText(editable, '121');
    final field = tester.widget<EditableText>(editable);
    field.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(find.text('Bad state: save rejected'), findsOneWidget);

    await tester.tap(editable);
    await tester.pump();
    expect(field.focusNode.hasFocus, isTrue);
    field.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(library.saves.map((save) => save.bpm), [121.0]);
  });

  testWidgets('switching tracks discards the focused BPM edit', (tester) async {
    var trackId = 'tempo-map';
    final library = await _pumpGrid(
      tester,
      500,
      bpm: 120.004,
      trackId: () => trackId,
    );
    final editable = find.byType(EditableText);
    await tester.enterText(editable, '121');
    await tester.enterText(editable, '120.00');
    final container = _providerContainer(tester);
    trackId = 'next-track';
    container.invalidate(deckTrackIdProvider(0));
    await tester.pumpAndSettle();

    final field = tester.widget<EditableText>(editable);
    field.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(library.saves, isEmpty);
    expect(field.controller.text, '140.00');
  });

  testWidgets('pending grid edits clear when the track changes while hidden', (
    tester,
  ) async {
    var trackId = 'tempo-map';
    final active = ValueNotifier<bool>(true);
    final library = await _pumpGrid(
      tester,
      500,
      trackId: () => trackId,
      active: active,
    );
    await tester.tap(_button('Increase BPM'));
    await tester.pump();
    expect(library.saves.single.bpm, 120.01);

    active.value = false;
    await tester.pumpAndSettle();
    trackId = 'next-track';
    _providerContainer(tester).invalidate(deckTrackIdProvider(0));
    await tester.pumpAndSettle();
    active.value = true;
    await tester.pumpAndSettle();

    await tester.tap(_button('Nudge grid forward'));
    await tester.pumpAndSettle();
    final saved = library.saves.last;
    expect(saved.trackId, 'next-track');
    expect(saved.bpm, 140.0);
  });

  testWidgets(
    'a hidden grid acknowledgement clears before a later edit to the track',
    (tester) async {
      final active = ValueNotifier<bool>(true);
      final library = await _pumpGrid(tester, 500, active: active);
      await tester.tap(_button('Increase BPM'));
      await tester.pump();
      expect(library.saves.single.bpm, 120.01);

      active.value = false;
      await tester.pumpAndSettle();
      final container = _providerContainer(tester);
      container
          .read(trackBeatGridsProvider.notifier)
          .set('tempo-map', _gridData(500, bpm: 120.01));
      await tester.pump();
      container
          .read(trackBeatGridsProvider.notifier)
          .set('tempo-map', _gridData(500, bpm: 130));
      await tester.pump();

      active.value = true;
      await tester.pumpAndSettle();
      await tester.tap(_button('Nudge grid forward'));
      await tester.pumpAndSettle();
      final saved = library.saves.last;
      expect(saved.trackId, 'tempo-map');
      expect(saved.bpm, 130.0);
    },
  );

  testWidgets(
    'a grid acknowledgement before the first post-edit pump clears pending',
    (tester) async {
      final library = await _pumpGrid(tester, 500);
      await tester.tap(_button('Increase BPM'));
      final container = _providerContainer(tester);
      container
          .read(trackBeatGridsProvider.notifier)
          .set('tempo-map', _gridData(500, bpm: 120.01));
      await tester.pump();
      container
          .read(trackBeatGridsProvider.notifier)
          .set('tempo-map', _gridData(500, bpm: 130));
      await tester.pump();

      await tester.tap(_button('Nudge grid forward'));
      await tester.pumpAndSettle();
      expect(library.saves.last.bpm, 130.0);
    },
  );

  testWidgets('a failed grid read keeps edits disabled', (tester) async {
    final library = await _pumpGrid(
      tester,
      500,
      read: (_) async => throw StateError('read failed'),
    );
    final nudge = _button('Nudge grid forward');
    expect(tester.widget<MixerButton>(nudge).onPress, isNull);
    await tester.tap(nudge);
    await tester.pumpAndSettle();
    expect(library.saves, isEmpty);
  });

  testWidgets('a successful empty grid read allows a new grid', (tester) async {
    final library = await _pumpGrid(tester, 0, read: (_) async => null);
    await tester.tap(_button('Nudge grid forward'));
    await tester.pumpAndSettle();
    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 128.0, firstBeatSecs: 0.01, replace: false),
    ]);
  });

  testWidgets(
    'only the downbeat action is disabled when a bounded grid has no downbeat',
    (tester) async {
      final library = await _pumpGrid(
        tester,
        1000,
        singleSegment: true,
        firstSegmentBeats: 1,
        downbeatOffset: 3,
      );
      final now = find.ancestor(
        of: find.text('Set downbeat'),
        matching: find.byType(MixerButton),
      );
      expect(tester.widget<MixerButton>(now).onPress, isNull);
      await tester.tap(_button('Nudge grid forward'));
      await tester.pumpAndSettle();
      expect(library.saves.single.firstBeatSecs, 1.01);
    },
  );

  testWidgets('Set downbeat aligns the downbeat rather than the first marker', (
    tester,
  ) async {
    final library = await _pumpGrid(
      tester,
      1000,
      downbeatOffset: 1,
      playheadMs: 5000,
    );
    await tester.tap(find.text('Set downbeat'));
    await tester.pumpAndSettle();
    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 120.0, firstBeatSecs: 4.5, replace: false),
    ]);
  });

  testWidgets('Set downbeat uses a BPM submitted since the last build', (
    tester,
  ) async {
    final library = await _pumpGrid(
      tester,
      1000,
      downbeatOffset: 1,
      playheadMs: 5000,
    );
    final panel = tester.widget<DeckGridPanel>(find.byType(DeckGridPanel));
    panel.onBpmSubmit(150);
    panel.onSetDownbeat!();
    await tester.pumpAndSettle();
    expect(library.saves.last, (
      trackId: 'tempo-map',
      bpm: 150.0,
      firstBeatSecs: 4.6,
      replace: false,
    ));
  });

  testWidgets('Set downbeat finds a downbeat after a short first segment', (
    tester,
  ) async {
    final library = await _pumpGrid(
      tester,
      1000,
      downbeatOffset: 3,
      firstSegmentBeats: 1,
      secondDownbeatOffset: 2,
      playheadMs: 5000,
    );
    await tester.tap(find.text('Set downbeat'));
    await tester.pumpAndSettle();
    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 120.0, firstBeatSecs: 3.3, replace: false),
    ]);

    final editable = find.byType(EditableText);
    await tester.enterText(editable, '150');
    tester.widget<EditableText>(editable).focusNode.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set downbeat'));
    await tester.pumpAndSettle();
    expect(library.saves.last, (
      trackId: 'tempo-map',
      bpm: 150.0,
      firstBeatSecs: 3.4,
      replace: false,
    ));
  });

  testWidgets('Set downbeat uses the queued span after changing BPM back', (
    tester,
  ) async {
    final library = await _pumpGrid(
      tester,
      1000,
      downbeatOffset: 3,
      firstSegmentBeats: 1,
      firstSegmentSpanMs: 501,
      secondDownbeatOffset: 2,
      playheadMs: 1700,
    );
    final editable = find.byType(EditableText);
    for (final bpm in ['150', '120']) {
      await tester.enterText(editable, bpm);
      tester.widget<EditableText>(editable).focusNode.unfocus();
      await tester.pumpAndSettle();
    }
    final container = _providerContainer(tester);
    final stale = container.read(beatGridProvider('tempo-map'))!;
    container
        .read(trackBeatGridsProvider.notifier)
        .set(
          'tempo-map',
          BeatGridData(
            bpm: stale.bpm,
            firstBeatMs: stale.firstBeatMs,
            firstDownbeatMs: stale.firstDownbeatMs,
            beatsPerBar: stale.beatsPerBar,
            beatUnit: stale.beatUnit,
            segmentCount: stale.segmentCount,
            segments: [...stale.segments],
          ),
        );
    await tester.pump();
    await tester.tap(find.text('Set downbeat'));
    await tester.pumpAndSettle();
    expect(library.saves.map((save) => save.bpm), [150.0, 120.0, 120.0]);
    expect(library.saves.last.firstBeatSecs, 0.0);
  });

  testWidgets('the downbeat action refuses an alignment before zero', (
    tester,
  ) async {
    final library = await _pumpGrid(
      tester,
      1000,
      downbeatOffset: 1,
      playheadMs: 200,
    );
    await tester.tap(find.text('Set downbeat'));
    await tester.pump();
    expect(library.saves, isEmpty);
    expect(
      find.text('Move the playhead forward to set the downbeat.'),
      findsOneWidget,
    );
  });

  testWidgets('the grid panel groups Tempo and Alignment', (tester) async {
    await _pumpGrid(tester, 500, bpm: 128);

    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('Alignment'), findsOneWidget);
    expect(find.text('Set downbeat'), findsOneWidget);
    expect(find.text('Downbeat'), findsNothing);
    expect(find.text('Now'), findsNothing);

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.controller.text, '128.00');
    expect(tester.takeException(), isNull);
  });

  for (final railOnRight in [false, true]) {
    testWidgets('Grid pane padding shifts toward the '
        '${railOnRight ? 'right' : 'left'} rail', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith((_) async => defaultAppSettings()),
          ],
          child: mixarTestMaterialApp(
            theme: MixarThemeData.dark(),
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 360,
                child: DeckGridPanel(
                  bpm: 120,
                  onSetDownbeat: () {},
                  onNudgeBack: () {},
                  onNudgeForward: () {},
                  onBpmDown: () {},
                  onBpmUp: () {},
                  onBpmSubmit: (_) {},
                  hasTrack: true,
                  railOnRight: railOnRight,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final panel = tester.getRect(find.byType(DeckGridPanel));
      final scroll = tester.getRect(
        find.byKey(const ValueKey('deck-grid-scroll')),
      );
      final leading = railOnRight ? 24 : 8;
      final trailing = railOnRight ? 8 : 24;
      expect(scroll.left - panel.left, closeTo(leading, 0.5));
      expect(panel.right - scroll.right, closeTo(trailing, 0.5));
      expect(scroll.top - panel.top, closeTo(16, 0.5));
      expect(panel.bottom - scroll.bottom, closeTo(16, 0.5));
    });
  }

  testWidgets('grid icon buttons meet the 48 dp target and carry names', (
    tester,
  ) async {
    await _pumpGrid(tester, 500);

    for (final label in [
      'Decrease BPM',
      'Increase BPM',
      'Nudge grid back',
      'Nudge grid forward',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      final size = tester.getSize(_button(label));
      expect(size.width, greaterThanOrEqualTo(48), reason: label);
      expect(size.height, greaterThanOrEqualTo(48), reason: label);
    }
  });

  testWidgets('a typed BPM commits from the keyboard', (tester) async {
    final library = await _pumpGrid(tester, 500);
    final editable = find.byType(EditableText);
    await tester.tap(editable);
    await tester.pump();
    await tester.enterText(editable, '124.75');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(library.saves, [
      (trackId: 'tempo-map', bpm: 124.75, firstBeatSecs: 0.5, replace: false),
    ]);
    expect(tester.widget<EditableText>(editable).controller.text, '124.75');
  });

  testWidgets('every grid control disables without a track', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((_) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: DeckGridPanel(
                  bpm: 128,
                  onSetDownbeat: () {},
                  onNudgeBack: () {},
                  onNudgeForward: () {},
                  onBpmDown: () {},
                  onBpmUp: () {},
                  onBpmSubmit: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in [
      'Decrease BPM',
      'Increase BPM',
      'Nudge grid back',
      'Nudge grid forward',
    ]) {
      expect(
        tester.widget<MixerButton>(_button(label)).onPress,
        isNull,
        reason: label,
      );
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    final action = find.ancestor(
      of: find.text('Set downbeat'),
      matching: find.byType(MixerButton),
    );
    expect(tester.widget<MixerButton>(action).onPress, isNull);

    final bpmField = find.byType(EditableText);
    expect(bpmField, findsOneWidget);
    expect(
      tester.widget<MixarInput>(find.byType(MixarInput)).enabled,
      isFalse,
      reason: 'the BPM field must be built disabled without a track',
    );
    await tester.tap(bpmField, warnIfMissed: false);
    await tester.pump();
    expect(
      tester.widget<EditableText>(bpmField).focusNode.hasFocus,
      isFalse,
      reason: 'the BPM field must not take focus without a track',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('ultra-narrow panel keeps decimals and whole action words', (
    tester,
  ) async {
    // The test font has one-em advances; load the real faces so the width
    // assertions match the rendered app.
    await loadFont('Noto Sans Mono', 'fonts/NotoSansMono-Variable.ttf');
    await loadFont('Outfit', 'fonts/Outfit-Variable.ttf');

    // 81 px is the Grid panel's width at the 4-deck 1024x768 minimum: 129 px
    // performance panel minus the 48 px tab rail.
    await pumpNarrowGrid(tester, bpm: 128, height: 250, onBpmSubmit: (_) {});

    final editableFinder = find.byType(EditableText);
    final editable = tester.widget<EditableText>(editableFinder);
    expect(editable.controller.text, '128.00');

    final painter = TextPainter(
      text: TextSpan(text: editable.controller.text, style: editable.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    expect(
      painter.width,
      lessThanOrEqualTo(tester.getSize(editableFinder).width),
      reason: 'the full two-decimal value must fit without clipping',
    );

    final actionFinder = find.text('Set downbeat');
    final actionText = tester.widget<Text>(actionFinder);
    final word = TextPainter(
      text: TextSpan(text: 'downbeat', style: actionText.style),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(
      word.width,
      lessThanOrEqualTo(tester.getSize(actionFinder).width),
      reason: 'the word downbeat must not be split across lines',
    );
    expect(tester.takeException(), isNull);

    // FontLoader schedules a system-font relayout after the face registers;
    // drain it so the harness does not report a pending frame at teardown.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump();
  });

  testWidgets('the focused BPM field nudges tempo with the wheel', (
    tester,
  ) async {
    final library = await _pumpGrid(tester, 500);
    final editable = find.byType(EditableText);
    await tester.tap(editable);
    await tester.pump();
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(editable),
        scrollDelta: const Offset(0, -100),
      ),
    );
    await tester.pumpAndSettle();

    expect(library.saves.map((save) => save.bpm), [120.01]);
  });

  testWidgets('an unfocused wheel over the BPM field scrolls, not tempo', (
    tester,
  ) async {
    final submitted = <double>[];
    await pumpNarrowGrid(tester, onBpmSubmit: submitted.add);

    final editable = find.byType(EditableText);
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isFalse);
    final scroll = find
        .descendant(
          of: find.byKey(const ValueKey('deck-grid-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(tester.state<ScrollableState>(scroll).position.pixels, 0);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(editable),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();

    expect(submitted, isEmpty, reason: 'the wheel belongs to the panel');
    expect(
      tester.state<ScrollableState>(scroll).position.pixels,
      greaterThan(0),
    );
  });

  testWidgets('a focused BPM wheel claims the signal from the panel', (
    tester,
  ) async {
    final submitted = <double>[];
    await pumpNarrowGrid(tester, onBpmSubmit: submitted.add);

    final editable = find.byType(EditableText);
    await tester.tap(editable);
    await tester.pump();
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);

    final scroll = find
        .descendant(
          of: find.byKey(const ValueKey('deck-grid-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.pixels, 0);
    expect(
      position.maxScrollExtent,
      greaterThan(0),
      reason: 'the short panel must have somewhere to scroll',
    );

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(editable),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();

    expect(submitted, [119.99]);
    expect(
      position.pixels,
      0,
      reason: 'the focused field claims the wheel instead of the panel',
    );
  });
}
