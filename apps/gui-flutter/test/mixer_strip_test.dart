import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart'
    show CrossfaderBehaviorSetting, DeckEq;
import 'package:gui_flutter/src/rust/api/settings.dart' show MixerMetersSetting;
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/mixer/mixer_strip.dart';
import 'package:gui_flutter/widgets/mixer/rotary_knob.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/bus_events.dart';
import 'support/fake_engine_transport.dart';
import 'support/mixar_material_app.dart';

class _RoutingTransport extends FakeEngineTransport {
  final assignments = <(int, CrossfaderAssign)>[];
  Future<void>? assignmentResult;

  @override
  Future<void> setCrossfaderAssign({
    required int deckId,
    required CrossfaderAssign assignment,
  }) async {
    assignments.add((deckId, assignment));
    await assignmentResult;
  }
}

Future<({ProviderContainer container, _RoutingTransport engine})> _pumpStrip(
  WidgetTester tester, {
  int numDecks = 4,
  bool running = true,
  bool crossfaderDisabled = false,
  MixerMetersSetting? meters,
  bool narrow = false,
  MixarThemeData? theme,
  double stripHeight = 500,
}) async {
  final engine = _RoutingTransport();
  final container = ProviderContainer(
    overrides: [
      engineTransportProvider.overrideWith((ref) async => engine),
      appSettingsProvider.overrideWith(
        (ref) async => normalizeAppSettings(
          copyAppSettings(
            defaultAppSettings(),
            numDecks: numDecks,
            mixerMeters: meters,
            crossfaderBehavior: CrossfaderBehaviorSetting(
              disabled: crossfaderDisabled,
              hamster: false,
            ),
          ),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(engine.dispose);
  container
      .read(engineUiProvider.notifier)
      .apply(engineSnapshotEvent(running: running, crossfader: 0.35));
  for (var id = 0; id < numDecks; id++) {
    _route(container, id, id.isEven ? CrossfaderAssign.a : CrossfaderAssign.b);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: mixarTestMaterialApp(
        theme: theme ?? MixarThemeData.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              height: stripHeight,
              child: MixerStrip(narrowFourDecks: narrow),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, engine: engine);
}

void _route(ProviderContainer container, int deckId, CrossfaderAssign side) {
  container
      .read(engineUiProvider.notifier)
      .apply(
        deckUpdatedEvent(
          deck: deckId,
          update: deckUpdated(deck: deckId, crossfaderAssign: side),
        ),
      );
}

Finder _endpoint(String side) => find
    .descendant(of: find.byType(MixerStrip), matching: find.text(side))
    .last;

FaderSlider _crossfaderSlider(WidgetTester tester) =>
    tester.widget<FaderSlider>(
      find.byWidgetPredicate(
        (widget) =>
            widget is FaderSlider &&
            widget.orientation == FaderOrientation.horizontal,
      ),
    );

bool _checked(WidgetTester tester, String deck) {
  final check = find
      .ancestor(
        of: find.text('Deck $deck'),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.checked != null,
        ),
      )
      .first;
  return tester.widget<Semantics>(check).properties.checked!;
}

void main() {
  testWidgets('side menus move decks exclusively and deselect to Thru', (
    tester,
  ) async {
    final (:container, :engine) = await _pumpStrip(tester);
    await tester.tap(_endpoint('A'));
    await tester.pumpAndSettle();
    expect(_checked(tester, 'A'), isTrue);
    expect(_checked(tester, 'B'), isFalse);
    expect(_checked(tester, 'C'), isTrue);
    expect(_checked(tester, 'D'), isFalse);

    await tester.tap(find.text('Deck C'));
    await tester.pumpAndSettle();
    expect(engine.assignments, [(2, CrossfaderAssign.thru)]);
    _route(container, 2, CrossfaderAssign.thru);
    await tester.pumpAndSettle();
    expect(_checked(tester, 'C'), isFalse);

    await tester.tap(find.text('Deck D'));
    await tester.pumpAndSettle();
    expect(engine.assignments.last, (3, CrossfaderAssign.a));
    _route(container, 3, CrossfaderAssign.a);
    await tester.pumpAndSettle();
    expect(_checked(tester, 'D'), isTrue);
    expect(_checked(tester, 'A'), isTrue);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(_endpoint('B'));
    await tester.pumpAndSettle();
    expect(
      _checked(tester, 'D'),
      isFalse,
      reason: 'a deck cannot feed both sides',
    );
    expect(_checked(tester, 'B'), isTrue);
    expect(_checked(tester, 'C'), isFalse);
    await tester.tap(find.text('Deck C'));
    await tester.pumpAndSettle();
    expect(engine.assignments.last, (2, CrossfaderAssign.b));
    _route(container, 2, CrossfaderAssign.b);
    await tester.pumpAndSettle();
    expect(_checked(tester, 'C'), isTrue);
    final crossfader = _crossfaderSlider(tester);
    expect(
      crossfader.value,
      closeTo(35, 1e-6),
      reason: 'routing must not move the fader',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('assignment errors remain visible after the menu is dismissed', (
    tester,
  ) async {
    final (container: _, :engine) = await _pumpStrip(tester);
    final completion = Completer<void>();
    engine.assignmentResult = completion.future;

    await tester.tap(_endpoint('A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deck B'));
    await tester.pump();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Deck B'), findsNothing);

    completion.completeError(StateError('assignment rejected'));
    await tester.pumpAndSettle();
    expect(find.text('Bad state: assignment rejected'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an open checklist follows external crossfader assignments', (
    tester,
  ) async {
    final (:container, :engine) = await _pumpStrip(tester);
    await tester.tap(_endpoint('A'));
    await tester.pumpAndSettle();
    expect(_checked(tester, 'C'), isTrue);
    _route(container, 2, CrossfaderAssign.b);
    await tester.pumpAndSettle();
    expect(_checked(tester, 'C'), isFalse);
    _route(container, 3, CrossfaderAssign.a);
    await tester.pumpAndSettle();
    expect(_checked(tester, 'D'), isTrue);
    expect(
      engine.assignments,
      isEmpty,
      reason: 'engine updates must not send commands',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('crossfader side hover paints the shared hover wash', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await _pumpStrip(tester);

    final endpoint = _endpoint('A');
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await tester.pump();

    await gesture.moveTo(tester.getCenter(endpoint));
    await tester.pumpAndSettle();

    final box = tester.widget<DecoratedBox>(
      find.ancestor(of: endpoint, matching: find.byType(DecoratedBox)).first,
    );
    expect((box.decoration as BoxDecoration).color, theme.hoverWash);
  });

  testWidgets('two-deck routing hides inactive decks', (tester) async {
    await _pumpStrip(tester, numDecks: 2);
    await tester.tap(_endpoint('B'));
    await tester.pumpAndSettle();
    expect(find.text('Deck A'), findsOneWidget);
    expect(find.text('Deck B'), findsOneWidget);
    expect(find.text('Deck C'), findsNothing);
    expect(find.text('Deck D'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a stopped engine cannot open routing menus', (tester) async {
    final (:container, :engine) = await _pumpStrip(tester, running: false);
    await tester.tap(_endpoint('A'));
    await tester.pumpAndSettle();
    expect(find.text('Deck A'), findsNothing);
    await tester.tap(_endpoint('B'));
    await tester.pumpAndSettle();
    expect(find.text('Deck B'), findsNothing);
    expect(engine.assignments, isEmpty);
    expect(container.read(crossfaderProvider), 0.35);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a disabled crossfader locks the fader and routing', (
    tester,
  ) async {
    final (:container, :engine) = await _pumpStrip(
      tester,
      crossfaderDisabled: true,
    );
    final crossfader = _crossfaderSlider(tester);
    expect(crossfader.disabled, isTrue);

    await tester.tap(_endpoint('A'));
    await tester.pumpAndSettle();
    expect(find.text('Deck A'), findsNothing);
    expect(engine.assignments, isEmpty);
    expect(container.read(crossfaderProvider), 0.35);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Stem EQ on swaps the EQ knobs to the stem EQ', (tester) async {
    final (:container, engine: _) = await _pumpStrip(tester);
    container
        .read(engineUiProvider.notifier)
        .apply(
          deckUpdatedEvent(
            update: deckUpdated(
              trackPath: '/song.wav',
              durationMs: 180000,
              stemsAudible: true,
              stemEqEnabled: true,
              eq: const DeckEq(low: 0.1, mid: 0.2, high: 0.3),
              stemEq: const [0.2, 0.35, 0.8],
            ),
          ),
        );
    await tester.pumpAndSettle();

    double knobValue(String label) => tester
        .widget<RotaryKnob>(
          find
              .byWidgetPredicate(
                (widget) => widget is RotaryKnob && widget.label == label,
              )
              .first,
        )
        .value;

    expect(knobValue('VOC'), closeTo(0.8, 1e-6));
    expect(knobValue('B/O'), closeTo(0.35, 1e-6));
    expect(knobValue('DRM'), closeTo(0.2, 1e-6));
    // Deck 0 is the only stems deck; the other three keep the channel EQ.
    expect(find.text('HI'), findsNWidgets(3));
    expect(find.text('LOW'), findsNWidgets(3));

    container
        .read(engineUiProvider.notifier)
        .apply(
          deckUpdatedEvent(
            update: deckUpdated(
              trackPath: '/song.wav',
              durationMs: 180000,
              eq: const DeckEq(low: 0.1, mid: 0.2, high: 0.3),
            ),
          ),
        );
    await tester.pumpAndSettle();

    expect(knobValue('HI'), closeTo(0.3, 1e-6));
    expect(knobValue('MID'), closeTo(0.2, 1e-6));
    expect(knobValue('LOW'), closeTo(0.1, 1e-6));
    expect(find.text('VOC'), findsNothing);
    expect(find.text('B/O'), findsNothing);
    expect(find.text('DRM'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('volume updates rebuild only the fader subtree', (tester) async {
    final (:container, engine: _) = await _pumpStrip(tester);
    var faderRebuilds = 0;
    var knobRebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final type = element.widget.runtimeType.toString();
      if (type == '_VolumeFader') faderRebuilds++;
      if (type == '_GainKnob' || type == '_EqKnob') knobRebuilds++;
      previous?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    for (var i = 1; i <= 4; i++) {
      container
          .read(engineUiProvider.notifier)
          .apply(deckUpdatedEvent(update: deckUpdated(volume: 0.5 + i * 0.05)));
      await tester.pump();
    }

    expect(faderRebuilds, 4);
    expect(knobRebuilds, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('headphone cue buttons keep their box and paint a circle', (
    tester,
  ) async {
    await _pumpStrip(tester, numDecks: 2);

    final cues = find.byWidgetPredicate(
      (widget) =>
          widget is MixerButton && widget.semanticsLabel == 'Headphone cue',
    );
    expect(cues, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      final cue = cues.at(index);
      expect(tester.getSize(cue), const Size(36, 36));
      final decoration = tester
          .widgetList<DecoratedBox>(
            find.descendant(of: cue, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration as BoxDecoration)
          .last;
      expect(decoration.shape, BoxShape.circle);
      expect(decoration.borderRadius, isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('mixer widths and columns follow decks and meters', (
    tester,
  ) async {
    final cases = [
      (2, MixerMetersSetting.mono, 300.0, 60.0, 56.0, 8.0),
      (2, MixerMetersSetting.stereo, 310.0, 60.0, 56.0, 5.0),
      (2, MixerMetersSetting.none, 276.0, 60.0, 56.0, null),
      (4, MixerMetersSetting.mono, 500.0, 58.0, 48.0, 8.0),
      (4, MixerMetersSetting.stereo, 500.0, 58.0, 48.0, 4.0),
      (4, MixerMetersSetting.none, 500.0, 58.0, 48.0, null),
    ];
    for (final (decks, meters, width, eqWidth, volWidth, ladderWidth)
        in cases) {
      await _pumpStrip(tester, numDecks: decks, meters: meters);
      expect(
        tester.getSize(find.byType(MixerStrip)).width,
        width,
        reason: '$decks decks $meters',
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('mixer-eq-0'))).width,
        eqWidth,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('mixer-volume-0'))).width,
        volWidth,
      );
      if (ladderWidth == null) {
        expect(find.byKey(const ValueKey('mixer-meters')), findsNothing);
      } else {
        expect(find.byKey(const ValueKey('mixer-meters')), findsOneWidget);
        final meterBoxes = find.byType(LevelMeter);
        expect(meterBoxes, findsNWidgets(decks));
        final deckMeterWidth = ladderWidth == 8.0 ? 8.0 : ladderWidth * 2 + 1;
        for (var deck = 0; deck < decks; deck++) {
          expect(
            tester.getSize(meterBoxes.at(deck)),
            Size(deckMeterWidth, MixerPaneMetrics.meterHeight),
            reason: '$decks decks $meters meter $deck',
          );
          if (deck > 0) {
            expect(
              tester.getRect(meterBoxes.at(deck)).left -
                  tester.getRect(meterBoxes.at(deck - 1)).right,
              MixerPaneMetrics.meterDeckGap,
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('narrow four-deck mixer uses narrower columns and width', (
    tester,
  ) async {
    await _pumpStrip(tester, meters: MixerMetersSetting.none, narrow: true);
    expect(tester.getSize(find.byType(MixerStrip)).width, 424);
    expect(tester.getSize(find.byKey(const ValueKey('mixer-eq-0'))).width, 48);
    expect(
      tester.getSize(find.byKey(const ValueKey('mixer-volume-0'))).width,
      40,
    );
    expect(
      tester.getSize(find.byType(MixerStrip)).width,
      MixerPaneMetrics.mixerWidthFourNarrow,
    );
  });

  testWidgets('rotary knobs are 44px dials in 62px columns', (tester) async {
    await _pumpStrip(tester, numDecks: 2);
    final knob = tester.getSize(find.byType(RotaryKnob).first);
    expect(knob, const Size(44, 62));
    final dial = find.byKey(const ValueKey('rotary-knob-dial')).first;
    expect(tester.getSize(dial), const Size(44, 44));
    final label = tester.widget<Text>(
      find.byKey(const ValueKey('rotary-knob-label')).first,
    );
    expect(label.style?.fontSize, 12);
    expect(label.style?.color, MixarThemeData.dark().colors.mutedForeground);
  });

  testWidgets('two-deck crossfader matches transport height and has no rule', (
    tester,
  ) async {
    await _pumpStrip(tester, numDecks: 2);
    final strip = tester.getRect(find.byType(MixerStrip));
    final crossfader = tester.getRect(find.byType(CrossfaderPanel));
    expect(crossfader.height, MixerPaneMetrics.crossfaderHeightTwo);
    expect(crossfader.bottom, strip.bottom);
    expect(find.byKey(const ValueKey('crossfader-rule')), findsNothing);

    final assignA = find.byKey(const ValueKey('crossfader-assign-a'));
    final assignB = find.byKey(const ValueKey('crossfader-assign-b'));
    expect(tester.getSize(assignA), const Size(44, 44));
    expect(tester.getSize(assignB), const Size(44, 44));
    expect(tester.getRect(assignA).left - strip.left, 8);
    expect(strip.right - tester.getRect(assignB).right, 8);
    final sliderFinder = find.byWidgetPredicate(
      (w) => w is FaderSlider && w.orientation == FaderOrientation.horizontal,
    );
    expect(tester.getSize(sliderFinder).height, 34);

    final background = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(CrossfaderPanel),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(background.color, MixarThemeData.dark().colors.secondary);
  });

  testWidgets('four-deck crossfader is 56px high', (tester) async {
    await _pumpStrip(tester);
    expect(tester.getRect(find.byType(CrossfaderPanel)).height, 56);
  });
  testWidgets('headphone cue on paints cueTint fill and cueOn icon', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    final (:container, engine: _) = await _pumpStrip(tester, numDecks: 2);
    container
        .read(engineUiProvider.notifier)
        .apply(deckUpdatedEvent(update: deckUpdated(headphoneCue: true)));
    await tester.pumpAndSettle();
    final cues = find.byWidgetPredicate(
      (widget) =>
          widget is MixerButton && widget.semanticsLabel == 'Headphone cue',
    );
    expect(cues, findsNWidgets(2));
    final on = cues.first;
    final box = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: on, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration as BoxDecoration)
        .last;
    expect(box.color, theme.colors.cueTint);
    expect(box.shape, BoxShape.circle);
    final icon = tester.widget<Icon>(
      find.descendant(of: on, matching: find.byType(Icon)),
    );
    expect(icon.color, theme.colors.cueOn);
    expect(icon.size, 18);

    final offBox = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: cues.last, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration as BoxDecoration)
        .last;
    expect(offBox.color, const Color(0x00000000));
  });

  testWidgets('mixer chrome follows every accent palette in both themes', (
    tester,
  ) async {
    for (final palette in MixarAccentPalette.values) {
      for (final brightness in Brightness.values) {
        final theme = MixarThemeData.of(palette, brightness);
        await _pumpStrip(
          tester,
          numDecks: 2,
          meters: MixerMetersSetting.mono,
          theme: theme,
        );
        final mixerBackground = tester.widget<ColoredBox>(
          find
              .descendant(
                of: find.byType(MixerStrip),
                matching: find.byType(ColoredBox),
              )
              .first,
        );
        expect(mixerBackground.color, theme.colors.secondary);
        final label = tester.widget<Text>(
          find.byKey(const ValueKey('rotary-knob-label')).first,
        );
        expect(label.style?.color, theme.colors.mutedForeground);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });
  testWidgets('short mixer scales EQ knobs down together with no overflow', (
    tester,
  ) async {
    await _pumpStrip(tester, numDecks: 2, stripHeight: 220);
    expect(tester.takeException(), isNull);

    final eqKnobs = find.byWidgetPredicate(
      (widget) =>
          widget is RotaryKnob &&
          const {'HI', 'MID', 'LOW', 'FLT'}.contains(widget.label),
    );
    // Two decks, four EQ knobs each; the first four belong to deck A.
    expect(eqKnobs, findsNWidgets(8));
    final rects = [for (var i = 0; i < 4; i++) tester.getRect(eqKnobs.at(i))];
    for (final rect in rects) {
      expect(rect.height, lessThan(MixerPaneMetrics.knobHeight));
      expect(rect.height, closeTo(rects.first.height, 0.01));
      expect(rect.width, closeTo(rects.first.width, 0.01));
    }
    expect(rects.first.top, greaterThanOrEqualTo(0));
    final crossfader = tester.getRect(find.byType(CrossfaderPanel));
    expect(rects.last.bottom, lessThanOrEqualTo(crossfader.top + 0.5));
  });
}
