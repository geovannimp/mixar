import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/utils/fx_params.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' show FxSlotState;
import 'package:gui_flutter/widgets/mixer/beat_fx_panel.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/header_beat_fx_group.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';
import 'package:gui_flutter/widgets/shell/panel_choice_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'support/bus_events.dart';
import 'support/fx_events.dart';
import 'support/header_harness.dart';

FxSlotState reverbSlot() => FxSlotState(
  kind: FxKind.reverb,
  enabled: false,
  wet: 0.5,
  params: Float32List.fromList([0.5, 0.5, 0.0]),
);

Finder inPanel(Finder matching) =>
    find.descendant(of: find.byType(BeatFxPanel), matching: matching);

Finder inGroup(Finder matching) =>
    find.descendant(of: find.byType(HeaderBeatFxGroup), matching: matching);

Future<void> openPanel(WidgetTester tester) async {
  await tester.tap(headerTappable('Beat FX settings'));
  await tester.pumpAndSettle();
  expect(find.byType(BeatFxPanel), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the group shows FX, effect, beat length and level ring', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 1400, fxSlots: [echoSlot()]);

    expect(find.byType(HeaderBeatFxGroup), findsOneWidget);
    expect(inGroup(find.text('FX')), findsOneWidget);
    expect(inGroup(find.text('Echo')), findsOneWidget);
    expect(inGroup(find.text('1/2')), findsOneWidget);
    expect(inGroup(find.text('50%')), findsOneWidget);
    expect(inGroup(find.byIcon(LucideIcons.chevronDown)), findsOneWidget);
    expect(find.byType(BeatFxPanel), findsNothing);
    expect(headerTappable('FX off'), findsOneWidget);
    // One status-strip pill, not the old bottom bar.
    expect(
      tester.getSize(find.byType(HeaderBeatFxGroup)).height,
      kAppHeaderHeight,
    );
  });

  testWidgets('the FX button arms and flips its semantics', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      final harness = await pumpAppHeader(
        tester,
        width: 1400,
        fxSlots: [echoSlot()],
      );
      expect(find.bySemanticsLabel(RegExp('FX off')), findsOneWidget);

      await tester.tap(headerTappable('FX off'));
      await tester.pumpAndSettle();
      expect(harness.engine.fxUnitSlotEnabled, [(0, true)]);
      expect(harness.container.read(fxSlotsProvider).single.enabled, isTrue);

      applyDeckFx(harness.container, [echoSlot(enabled: true)]);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('FX on')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('FX off')), findsNothing);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('the settings button opens the panel and points its chevron up', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 1400, fxSlots: [echoSlot()]);

    await openPanel(tester);
    expect(inGroup(find.byIcon(LucideIcons.chevronUp)), findsOneWidget);
    expect(inGroup(find.byIcon(LucideIcons.chevronDown)), findsNothing);
    expect(inPanel(find.text('Beat FX')), findsOneWidget);
    expect(inPanel(find.text('Echo')), findsWidgets);
    expect(inPanel(find.text('Reverb')), findsOneWidget);
    expect(inPanel(find.text('Off')), findsOneWidget);
    expect(inPanel(find.text('Level')), findsOneWidget);

    // Clicking the trigger again closes the panel in one press.
    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsNothing);
  });

  testWidgets('the panel On/Off toggles the unit while staying open', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot()],
    );
    await openPanel(tester);

    await tester.tap(inPanel(find.text('Off')));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitSlotEnabled, [(0, true)]);
    expect(harness.container.read(fxSlotsProvider).single.enabled, isTrue);
    await tester.pumpAndSettle();
    expect(inPanel(find.text('On')), findsOneWidget);

    await tester.tap(inPanel(find.text('On')));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitSlotEnabled, [(0, true), (0, false)]);
    expect(find.byType(BeatFxPanel), findsOneWidget);
  });

  testWidgets('choosing an effect does not arm the unit', (tester) async {
    final harness = await pumpAppHeader(tester, width: 1400);
    await openPanel(tester);

    await tester.tap(inPanel(find.text('Reverb')));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitSlots, [(0, FxKind.reverb)]);
    expect(
      harness.engine.fxUnitSlotEnabled,
      isEmpty,
      reason: 'selection must not arm',
    );
    expect(harness.container.read(fxSlotsProvider), isEmpty);

    applyDeckFx(harness.container, [reverbSlot()]);
    await tester.pumpAndSettle();
    expect(inGroup(find.text('Reverb')), findsOneWidget);
    expect(inGroup(find.text('1/2')), findsNothing);
    expect(find.byIcon(LucideIcons.chevronLeft), findsNothing);
    expect(find.byIcon(LucideIcons.chevronRight), findsNothing);
  });

  testWidgets('Reverb has no beat length buttons in the panel', (tester) async {
    await pumpAppHeader(tester, width: 1400, fxSlots: [reverbSlot()]);
    await openPanel(tester);

    final beatButtons = find.descendant(
      of: find.byType(BeatFxPanel),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is PanelChoiceButton &&
            (widget.semanticsLabel?.startsWith('Beat ') ?? false) &&
            !(widget.semanticsLabel?.startsWith('Beat FX') ?? false),
      ),
    );
    expect(beatButtons, findsNothing);
    expect(inPanel(find.text('1/2')), findsNothing);
    expect(inGroup(find.text('1/2')), findsNothing);
  });

  testWidgets('Echo beat buttons publish the division and show 1/2 labels', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot(enabled: true)],
    );
    await openPanel(tester);

    for (final label in ['1/16', '1/8', '1/4', '1/2', '3/4', '1', '2']) {
      expect(inPanel(find.text(label)), findsOneWidget, reason: label);
    }
    expect(inPanel(find.text('1/1')), findsNothing);
    expect(inPanel(find.text('2/1')), findsNothing);

    await tester.tap(inPanel(find.text('3/4')));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitParams, [(0, 0, fxDivisionNorm(4))]);
    expect(inGroup(find.text('3/4')), findsOneWidget);

    applyDeckFx(harness.container, [echoSlot(enabled: true, divisionNorm: 1)]);
    await tester.pumpAndSettle();
    expect(inGroup(find.text('2')), findsOneWidget);
  });

  testWidgets('two quick division taps publish both before the engine echoes', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot(enabled: true)],
    );
    await openPanel(tester);

    await tester.tap(inPanel(find.text('3/4')));
    await tester.pumpAndSettle();
    expect(inGroup(find.text('3/4')), findsOneWidget);
    await tester.tap(inPanel(find.text('1')));
    await tester.pumpAndSettle();
    expect(inGroup(find.text('1')), findsOneWidget);
    expect(harness.engine.fxUnitParams, [
      (0, 0, fxDivisionNorm(4)),
      (0, 0, fxDivisionNorm(5)),
    ]);
  });

  testWidgets('Level drives wet/dry even while unarmed', (tester) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot()],
    );
    await openPanel(tester);

    final sliderFinder = inPanel(find.byType(FaderSlider));
    expect(sliderFinder, findsOneWidget);
    expect(inPanel(find.byType(MixarSlider)), findsNothing);
    final fader = tester.widget<FaderSlider>(sliderFinder);
    expect(fader.orientation, FaderOrientation.horizontal);
    expect(fader.step, 0.05);
    expect(fader.min, 0);
    expect(fader.max, 100);
    expect(fader.value, 50);
    expect(fader.defaultValue, 50);
    expect(fader.disabled, isFalse);
    expect(fader.semanticLabel, 'FX level');
    expect(fader.semanticFormatterCallback!(50), '50%');

    await tester.drag(sliderFinder, const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitWets, isNotEmpty);
    expect(harness.engine.fxUnitWets.last.$1, 0, reason: 'slot');
    expect(harness.engine.fxUnitWets.last.$2, greaterThan(0.5));
  });

  testWidgets('an engine echo moves the Level thumb and group readout', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot(wet: 0.2)],
    );
    await openPanel(tester);
    FaderSlider levelSlider() =>
        tester.widget<FaderSlider>(inPanel(find.byType(FaderSlider)));

    expect(levelSlider().value, closeTo(20, 1e-6));

    applyDeckFx(harness.container, [echoSlot(wet: 0.9)]);
    await tester.pumpAndSettle();

    expect(
      levelSlider().value,
      closeTo(90, 1e-6),
      reason: 'the Level thumb must mirror the engine value',
    );
    expect(inGroup(find.text('90%')), findsOneWidget);
    expect(inPanel(find.text('90%')), findsOneWidget);
  });

  testWidgets('double-tap on the Level thumb resets to 0.5', (tester) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot(wet: 0.2)],
    );
    await openPanel(tester);

    final slider = inPanel(find.byType(FaderSlider));
    final rect = tester.getRect(slider);
    // Horizontal fader thumb centre travels between 6px end caps.
    final thumbX = rect.left + 6 + 0.2 * (rect.width - 12);
    final point = Offset(thumbX, rect.center.dy);
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(point);
    await tester.pumpAndSettle();

    expect(harness.engine.fxUnitWets, isNotEmpty);
    expect(harness.engine.fxUnitWets.last.$2, closeTo(0.5, 1e-6));
  });

  testWidgets('two quick arm presses flip before the engine echoes', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot()],
    );

    await tester.tap(headerTappable('FX off'));
    await tester.pumpAndSettle();
    expect(harness.container.read(fxSlotsProvider).single.enabled, isTrue);
    await tester.tap(headerTappable('FX on'));
    await tester.pumpAndSettle();
    expect(harness.container.read(fxSlotsProvider).single.enabled, isFalse);
    expect(harness.engine.fxUnitSlotEnabled, [(0, true), (0, false)]);
  });

  testWidgets('a stopped engine leaves the group and panel inert', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      running: false,
      fxSlots: [echoSlot()],
    );

    expect(harness.container.read(engineRunningProvider), isFalse);
    final fx = tester.widget<MTappable>(headerTappable('FX off'));
    expect(fx.onPress, isNull);
    final settings = tester.widget<MTappable>(
      headerTappable('Beat FX settings'),
    );
    expect(settings.onPress, isNull);
    await tester.tap(headerTappable('FX off'));
    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsNothing);
    expect(harness.engine.fxUnitSlotEnabled, isEmpty);
    expect(harness.engine.fxUnitSlots, isEmpty);
  });

  testWidgets('stopping the engine while the panel is open disables it', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot(enabled: true)],
    );
    await openPanel(tester);

    harness.container
        .read(engineUiProvider.notifier)
        .apply(engineSnapshotEvent(running: false));
    await tester.pumpAndSettle();

    await tester.tap(inPanel(find.text('Reverb')));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitSlots, isEmpty);
    await tester.tap(inPanel(find.text('3/4')));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitParams, isEmpty);
    final disabledSlider = tester.widget<FaderSlider>(
      inPanel(find.byType(FaderSlider)),
    );
    expect(disabledSlider.disabled, isTrue);
    await tester.drag(inPanel(find.byType(FaderSlider)), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(harness.engine.fxUnitWets, isEmpty);
    final onOff = tester.widget<PanelChoiceButton>(
      find.ancestor(
        of: inPanel(find.text('On')),
        matching: find.byType(PanelChoiceButton),
      ),
    );
    expect(onOff.onPress, isNull);
    final effect = tester.widget<PanelChoiceButton>(
      find.byWidgetPredicate(
        (w) => w is PanelChoiceButton && w.semanticsLabel == 'Effect Reverb',
      ),
    );
    expect(effect.onPress, isNull);
  });

  testWidgets('deck route buttons follow and drive setDeckFxRouted', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot()],
    );
    await openPanel(tester);

    expect(headerTappable('FX route Deck A'), findsOneWidget);
    expect(headerTappable('FX route Deck B'), findsOneWidget);
    await tester.tap(headerTappable('FX route Deck A'));
    await tester.pumpAndSettle();
    expect(harness.engine.deckFxRouted, [(0, true)]);
    expect(harness.container.read(deckFxRoutedProvider(0)), isTrue);
    final routedA = tester.widget<MTappable>(headerTappable('FX route Deck A'));
    expect(routedA.selected, isTrue);

    await tester.tap(headerTappable('FX route Deck A'));
    await tester.pumpAndSettle();
    expect(harness.engine.deckFxRouted, [(0, true), (0, false)]);
    expect(harness.container.read(deckFxRoutedProvider(0)), isFalse);
  });

  testWidgets('FX and settings keep the divider slot stable armed or not', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot()],
    );
    await openPanel(tester);
    final groupOff = tester.getRect(find.byType(HeaderBeatFxGroup));
    final fxOff = tester.getRect(headerTappable('FX off'));
    final settingsOff = tester.getRect(headerTappable('Beat FX settings'));
    final separator = find.descendant(
      of: find.byType(HeaderBeatFxGroup),
      matching: find.byWidgetPredicate(
        (widget) => widget is SizedBox && widget.width == 1,
      ),
    );
    expect(separator, findsOneWidget);
    expect(
      tester
          .widget<Opacity>(
            find.ancestor(of: separator, matching: find.byType(Opacity)).first,
          )
          .opacity,
      1,
    );

    applyDeckFx(harness.container, [echoSlot(enabled: true)]);
    await tester.pumpAndSettle();
    final groupOn = tester.getRect(find.byType(HeaderBeatFxGroup));
    final fxOn = tester.getRect(headerTappable('FX on'));
    final settingsOn = tester.getRect(headerTappable('Beat FX settings'));
    final gapOff = settingsOff.left - fxOff.right;
    final gapOn = settingsOn.left - fxOn.right;
    expect(gapOn, closeTo(gapOff, 0.01));
    expect(fxOn, fxOff);
    expect(settingsOn, settingsOff);
    expect(groupOn, groupOff);
    expect(separator, findsOneWidget);
    expect(
      tester
          .widget<Opacity>(
            find.ancestor(of: separator, matching: find.byType(Opacity)).first,
          )
          .opacity,
      0,
    );
  });

  testWidgets('joined Effect choice draws one outer pill, not doubles', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 1400, fxSlots: [echoSlot()]);
    await openPanel(tester);

    PanelChoiceButton option(String label) => tester.widget<PanelChoiceButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is PanelChoiceButton &&
            widget.semanticsLabel == 'Effect $label',
      ),
    );
    expect(option('Echo').joined, isTrue);
    expect(option('Reverb').joined, isTrue);

    final reverb = find.byWidgetPredicate(
      (widget) =>
          widget is PanelChoiceButton &&
          widget.semanticsLabel == 'Effect Reverb',
    );
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: reverb, matching: find.byType(DecoratedBox)).first,
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.border, isNull);
    expect(decoration.color, const Color(0x00000000));
  });

  testWidgets('level slider tooltip follows wet and keeps its description', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot(wet: 0.2)],
    );
    await openPanel(tester);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppTooltip &&
            widget.tip == 'Level / depth 20%' &&
            widget.description == 'Wet/dry mix of the shared FX unit.',
      ),
      findsOneWidget,
    );

    applyDeckFx(harness.container, [echoSlot(wet: 0.9)]);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppTooltip &&
            widget.tip == 'Level / depth 90%' &&
            widget.description == 'Wet/dry mix of the shared FX unit.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('four decks use 40-wide route buttons with a 2px gap', (
    tester,
  ) async {
    await pumpAppHeader(
      tester,
      width: 1400,
      numDecks: 4,
      fxSlots: [echoSlot()],
    );
    await openPanel(tester);

    for (final letter in ['A', 'B', 'C', 'D']) {
      final finder = headerTappable('FX route Deck $letter');
      expect(finder, findsOneWidget);
      expect(tester.getSize(finder).width, 40);
    }
    final a = tester.getRect(headerTappable('FX route Deck A'));
    final b = tester.getRect(headerTappable('FX route Deck B'));
    expect(b.left - a.right, 2);
  });
}
