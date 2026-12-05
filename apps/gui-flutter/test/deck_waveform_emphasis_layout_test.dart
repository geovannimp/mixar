import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/models/waveform_peaks.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/waveform_shader.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/mixer/waveform/waveform_providers.dart';
import 'package:gui_flutter/providers/mixer/waveform/waveform_strip.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart'
    show BeatGridData, BeatGridSegmentData;
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/waveform/scrolling_lane.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/bus_events.dart';
import 'support/fake_engine_transport.dart';
import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';
import 'support/waveform_grid_pixels.dart';

const _durationMs = 100000;
const _laneHeight = 80.0;

Future<WaveformStrip> _strip() async => WaveformStrip(
  originMs: 0,
  spanMs: _durationMs,
  widthPx: 1000,
  heightPx: 64,
  texture: await encodeWaveformTexture(const [
    SpectralPeak(low: 0.4, mid: 0.2, high: 0.1),
  ]),
);

class _FixedStrip extends WaveformStripNotifier {
  new(super.arg);
  static WaveformStrip? strip;
  @override
  WaveformStrip? build() => strip;
}

/// Two decks playing the same track, so emphasis can be checked for leaks.
class _SameTrackEngineUi extends EngineUi {
  @override
  EngineUiSnapshot build() {
    var snap = EngineUiSnapshot.empty;
    for (final deck in [0, 1]) {
      snap = applyEngineEvent(
        snap,
        deckUpdatedEvent(
          deck: deck,
          update: deckUpdated(
            deck: deck,
            trackPath: '/same-track.flac',
            trackId: 't1',
            durationMs: _durationMs,
            tempoRange: 0.08,
            playbackRatio: 1,
          ),
        ),
      );
    }
    return snap;
  }
}

BeatGridData _grid() => const BeatGridData(
  bpm: 120,
  firstBeatMs: 0,
  beatsPerBar: 4,
  beatUnit: 4,
  firstDownbeatMs: 0,
  segmentCount: 2,
  segments: [
    BeatGridSegmentData(
      startTimeMs: 0,
      bpm: 120,
      beatsPerBar: 4,
      beatUnit: 4,
      startBeatIndex: 0,
      beatsToNext: 16,
      downbeatOffsetBeats: 0,
    ),
    BeatGridSegmentData(
      startTimeMs: 8000,
      bpm: 100,
      beatsPerBar: 4,
      beatUnit: 4,
      startBeatIndex: 16,
      downbeatOffsetBeats: 1,
    ),
  ],
);

/// Mounts both lanes and both performance panels over one provider container.
///
/// Returns a callback that removes the editors (panels) while keeping the
/// lanes mounted.
Future<void Function()> _pumpLanes(WidgetTester tester) async {
  debugOverrideDesktopWindow = false;
  addTearDown(() => debugOverrideDesktopWindow = null);
  final built = await tester.runAsync(_strip);
  _FixedStrip.strip = built;
  addTearDown(() {
    built?.dispose();
    _FixedStrip.strip = null;
  });

  var showEditors = true;
  late StateSetter setHarness;
  final theme = MixarThemeData.dark();
  final overrides = [
    engineUiProvider.overrideWith(_SameTrackEngineUi.new),
    engineTransportProvider.overrideWith((ref) async => FakeEngineTransport()),
    libraryTransportProvider.overrideWith(
      (ref) async => FakeLibraryTransport(),
    ),
    appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
    audioDevicesProvider.overrideWith((ref) async => const []),
    samplerBanksProvider.overrideWith((ref) async => const []),
    controllerTransportProvider.overrideWith((ref) async => null),
    waveformStripProvider.overrideWith2(_FixedStrip.new),
    beatGridFetchProvider.overrideWith(
      (ref, id) async => id == 't1' ? _grid() : null,
    ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: mixarTestMaterialApp(
        theme: theme,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setHarness = setState;
              return Row(
                children: [
                  for (final deck in [0, 1])
                    Expanded(
                      child: Column(
                        children: [
                          SizedBox(
                            height: _laneHeight,
                            child: KeyedSubtree(
                              key: ValueKey('lane-$deck'),
                              child: ScrollingLane(deckId: deck),
                            ),
                          ),
                          if (showEditors)
                            Expanded(
                              child: KeyedSubtree(
                                key: ValueKey('panel-$deck'),
                                child: DeckPerformancePanel(
                                  deckId: deck,
                                  hasTrack: true,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
  return () => setHarness(() => showEditors = false);
}

void main() {
  testWidgets('Grid on one deck accents only its lane; leaving Grid and '
      'removing the editor restore it', (tester) async {
    final removeEditors = await _pumpLanes(tester);
    final lane0 = find.byKey(const ValueKey('lane-0'));
    final lane1 = find.byKey(const ValueKey('lane-1'));

    final neutral0 = await sampleGrid(tester, within: lane0);
    final neutral1 = await sampleGrid(tester, within: lane1);
    expect(neutral0, isNotNull);
    expect(neutral1, isNotNull);
    expect(neutral0!.barAlpha, neutral1!.barAlpha);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('panel-0')),
        matching: find.byIcon(LucideIcons.audioLines),
      ),
    );
    await tester.pump();
    await tester.pump();

    final accented0 = await sampleGrid(tester, within: lane0);
    final stillNeutral1 = await sampleGrid(tester, within: lane1);
    expect(accented0, isNotNull);
    expect(stillNeutral1, isNotNull);
    expect(accented0!.barAlpha, greaterThan(neutral0.barAlpha + 40));
    expect(stillNeutral1!.barAlpha, closeTo(neutral1.barAlpha, 2));
    expect(
      accented0.paintedColumns,
      neutral0.paintedColumns,
      reason: 'the same track keeps the same marks; only the style changed',
    );

    // Leaving Grid through the tab bar also returns the lane to neutral.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('panel-0')),
        matching: find.byIcon(LucideIcons.layoutGrid),
      ),
    );
    await tester.pump();
    await tester.pump();

    final exited0 = await sampleGrid(tester, within: lane0);
    expect(exited0, isNotNull);
    expect(exited0!.barAlpha, closeTo(neutral0.barAlpha, 2));

    // Return to Grid so removing the editor exercises the active-mode
    // disposal path rather than the already-cleared Pads state.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('panel-0')),
        matching: find.byIcon(LucideIcons.audioLines),
      ),
    );
    await tester.pump();
    await tester.pump();

    final reaccented0 = await sampleGrid(tester, within: lane0);
    expect(reaccented0, isNotNull);
    expect(reaccented0!.barAlpha, greaterThan(neutral0.barAlpha + 40));

    removeEditors();
    await tester.pump();
    await tester.pump();

    final restored0 = await sampleGrid(tester, within: lane0);
    expect(restored0, isNotNull);
    expect(restored0!.barAlpha, closeTo(neutral0.barAlpha, 2));
  });
}
