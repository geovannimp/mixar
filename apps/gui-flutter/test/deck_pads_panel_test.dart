import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/mixer/pads/hot_cue_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/key_shift_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/keyboard_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_button.dart';
import 'package:gui_flutter/widgets/mixer/pads/sampler_pads.dart';
import 'package:gui_flutter/widgets/shell/mixar_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'support/mixar_material_app.dart';
import 'support/pad_finders.dart';

Finder padLabel(String text) => find.text(text, findRichText: true);

TextSpan padSuffixSpan(WidgetTester tester, String label, String suffixText) {
  final rich = tester.widget<RichText>(padLabel(label));
  final inner = (rich.text as TextSpan).children!.single as TextSpan;
  return inner.children!.cast<TextSpan>().singleWhere(
    (span) => span.text == suffixText,
  );
}

/// The pad-mode suffix must render in the muted foreground colour.
void expectMutedPadSuffix(
  WidgetTester tester,
  String label,
  String suffixText,
) {
  expect(
    padSuffixSpan(tester, label, suffixText).style?.color,
    MixarThemeData.dark().colors.mutedForeground,
  );
}

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    required bool hasTrack,
    bool disabled = false,
    bool bordered = true,
    bool railOnRight = false,
    Size size = const Size(360, 320),
    SelectStyleSetting selectStyle = SelectStyleSetting.auto,
    PadMode padMode = PadMode.hotCue,
    List<DeckHotCue> hotCues = const [DeckHotCue(slot: 0, positionMs: 12500)],
    List<SamplerSlot> samplerSlots = const [
      SamplerSlot(label: 'Kick', durationMs: 500, path: 'demo'),
    ],
    List<SamplerBank> samplerBanks = const [
      SamplerBank(id: 'bank-1', name: 'Bank 1'),
      SamplerBank(id: 'bank-2', name: 'Bank 2', playMode: kSamplerPlayModeHold),
    ],
    String? activeBankId = 'bank-1',
    bool stemsReady = false,
    bool stemsLive = false,
    bool realtimeStemsEnabled = false,
    void Function(PadMode mode)? onPadMode,
    void Function(int slot, bool shift)? onHotCuePress,
    void Function(int slot)? onKeyboardPress,
    void Function(int slot)? onKeyShiftPress,
  }) async {
    var mode = padMode;
    final cues = List<DeckHotCue>.from(hotCues);
    var bankId = activeBankId;
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            (ref) async =>
                copyAppSettings(defaultAppSettings(), selectStyle: selectStyle),
          ),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return SizedBox(
                  width: size.width,
                  height: size.height,
                  child: DeckPadsPanel(
                    padMode: mode,
                    onPadMode: (next) {
                      onPadMode?.call(next);
                      setState(() => mode = next);
                    },
                    hotCues: cues,
                    onHotCuePress: (slot, shift) {
                      onHotCuePress?.call(slot, shift);
                      if (!hasTrack || disabled) {
                        return;
                      }
                      setState(() {
                        cues.removeWhere((c) => c.slot == slot);
                        cues.add(
                          DeckHotCue(slot: slot, positionMs: slot * 1000),
                        );
                      });
                    },
                    onHotCueRelease: (_) {},
                    onLoopRollPress: (_) {},
                    onLoopRollRelease: (_) {},
                    onBeatJumpPress: (_) {},
                    onBeatJumpRelease: (_) {},
                    samplerSlots: [
                      ...samplerSlots,
                      for (var i = samplerSlots.length; i < 8; i++)
                        const SamplerSlot(),
                    ],
                    samplerBanks: samplerBanks,
                    activeBankId: bankId,
                    onSamplerPress: (_, _) {},
                    onSamplerRelease: (_) {},
                    onSelectBank: (id) => setState(() => bankId = id),
                    onSaveBank: (_, _, _) {},
                    onCreateBank: (_, _) {},
                    onSelectPage: (_) {},
                    onKeyShiftPress: onKeyShiftPress ?? (_) {},
                    onKeyboardPress: onKeyboardPress ?? (_) {},
                    onKeyboardRelease: (_) {},
                    stemsReady: stemsReady,
                    stemsLive: stemsLive,
                    realtimeStemsEnabled: realtimeStemsEnabled,
                    hasTrack: hasTrack,
                    disabled: disabled,
                    bordered: bordered,
                    railOnRight: railOnRight,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Geometry the header shares at every width: the select starts `leading`
  /// from the panel, the gear ends `trailing` from it, and `gap` separates
  /// them. Wide panes leave 4 near the rail and 12 on the outer side.
  void expectHeaderLayout(
    WidgetTester tester, {
    required Rect panel,
    required Rect select,
    required Rect gear,
    double leading = 4,
    double trailing = 12,
    double gap = 8,
    Size gearSize = const Size(32, 32),
  }) {
    expect(gear.size, gearSize);
    expect(select.height, moreOrLessEquals(gear.height, epsilon: 0.5));
    expect(select.left - panel.left, leading);
    expect(panel.right - gear.right, trailing);
    expect(gear.left - select.right, gap);
    expect(gear.center.dy, moreOrLessEquals(select.center.dy, epsilon: 0.5));
  }

  Rect panelRect(WidgetTester tester) =>
      tester.getRect(find.byType(DeckPadsPanel));

  Rect selectRect(WidgetTester tester) =>
      tester.getRect(find.byType(MixarSelect<PadMode>));

  Rect gearRect(WidgetTester tester) => tester.getRect(
    find.descendant(
      of: find.byType(DeckPadsPanel),
      matching: find.byType(MixerButton),
    ),
  );

  testWidgets('compact cue pads remain usable without a config button', (
    tester,
  ) async {
    final pressed = <int>[];
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(200, 70),
      hotCues: const [],
      onHotCuePress: (slot, _) => pressed.add(slot),
    );
    expect(tester.takeException(), isNull);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(HotCuePads)),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    final scroller = gridScrollable(tester, of: find.byType(HotCuePads));
    expect(scroller.position.pixels, greaterThan(0));
    expect(pressed, isEmpty, reason: 'scrolling must not trigger a pad');
    await tester.ensureVisible(find.text('8'));
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    expect(pressed, [7]);
    expect(find.text('0:07.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mode select switches grids', (tester) async {
    await pumpPanel(tester, hasTrack: true);

    expect(find.byType(MixarSelect<PadMode>), findsOneWidget);
    expect(find.text('Cue'), findsOneWidget);
    expect(find.text('0:12.5'), findsOneWidget);

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jump').last);
    await tester.pumpAndSettle();
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('0:12.5'), findsNothing);

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();
    expect(padLabel('Sample (Bank 1)'), findsOneWidget);
    expectMutedPadSuffix(tester, 'Sample (Bank 1)', ' (Bank 1)');
    expect(find.text('Kick'), findsOneWidget);
  });

  testWidgets('stems mode shows its source only when realtime is enabled', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      padMode: PadMode.stems,
      stemsReady: true,
      stemsLive: true,
      realtimeStemsEnabled: true,
    );
    expect(padLabel('Stems (Realtime)'), findsOneWidget);
    expectMutedPadSuffix(tester, 'Stems (Realtime)', ' (Realtime)');

    // The open list uses plain mode names; only the collapsed chip carries
    // the selected mode's source suffix.
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    expect(find.text('Stems'), findsOneWidget);
    expect(padLabel('Stems (Realtime)'), findsOneWidget);
    await tester.tap(find.text('Stems'));
    await tester.pumpAndSettle();

    await pumpPanel(
      tester,
      hasTrack: true,
      padMode: PadMode.stems,
      stemsReady: true,
      realtimeStemsEnabled: true,
    );
    expect(padLabel('Stems (Offline)'), findsOneWidget);

    await pumpPanel(
      tester,
      hasTrack: true,
      padMode: PadMode.stems,
      stemsReady: true,
      stemsLive: true,
    );
    expect(find.text('Stems'), findsOneWidget);
    expect(padLabel('Stems (Realtime)'), findsNothing);
  });

  testWidgets('mobile pad mode select shows Pad mode title', (tester) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      selectStyle: SelectStyleSetting.mobile,
    );

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    expect(find.text('Pad mode'), findsOneWidget);
    expect(find.text('Jump'), findsOneWidget);
  });

  testWidgets('the mode select keeps the shared rounded border', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    final select = tester.widget<MixarSelect<PadMode>>(
      find.byType(MixarSelect<PadMode>),
    );
    // No per-header overrides: the shared select draws the full control.
    expect(select.borderRadius, isNull);
    expect(select.borderColor, isNull);
    expect(select.borderSides, isNull);

    final theme = MixarThemeData.dark();
    final frame = tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.byType(MixarSelect<PadMode>),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((widget) => widget.decoration)
        .whereType<BoxDecoration>()
        .firstWhere(
          (decoration) =>
              decoration.borderRadius != null && decoration.border != null,
        );
    final frameBorder = frame.border! as Border;
    expect(frameBorder.top.color, theme.colors.border);
    expect(frameBorder.right.color, theme.colors.border);
    expect(frameBorder.bottom.color, theme.colors.border);
  });

  testWidgets('pads share the mode header inset on the sides and bottom', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    final bottomPad = tester.getRect(find.byType(PadButton).at(7));

    // The header and grid share one asymmetric horizontal inset: 4 px beside
    // the left rail and 12 px on the outer side. The grid's top inset leaves
    // the 8 px gap below the header, and the bottom stays 8 px.
    expect(select.top, closeTo(panel.top + 8, 0.5));
    expect(firstPad.top, closeTo(select.bottom + 8, 0.5));
    expect(firstPad.left, closeTo(select.left, 0.5));
    expect(lastPad.right, closeTo(select.right, 0.5));
    expect(firstPad.left, closeTo(panel.left + 4, 0.5));
    expect(lastPad.right, closeTo(panel.right - 12, 0.5));
    expect(bottomPad.bottom, closeTo(panel.bottom - 8, 0.5));
  });

  testWidgets('right-rail pad grid mirrors the header insets', (tester) async {
    await pumpPanel(tester, hasTrack: true, railOnRight: true);
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    final bottomPad = tester.getRect(find.byType(PadButton).at(7));

    // 12 px on the outer (left) side and 4 px beside the right rail.
    expect(select.left - panel.left, closeTo(12, 0.5));
    expect(panel.right - select.right, closeTo(4, 0.5));
    expect(firstPad.left, closeTo(panel.left + 12, 0.5));
    expect(lastPad.right, closeTo(panel.right - 4, 0.5));
    expect(firstPad.top, closeTo(select.bottom + 8, 0.5));
    expect(bottomPad.bottom, closeTo(panel.bottom - 8, 0.5));
  });

  testWidgets('header and grid share a device-snapped inset', (tester) async {
    tester.view.devicePixelRatio = 1.3;
    addTearDown(tester.view.reset);
    await pumpPanel(tester, hasTrack: true, padMode: PadMode.sampler);
    final panel = panelRect(tester);
    final select = selectRect(tester);
    final gear = gearRect(tester);
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    const leading = 5 / 1.3;
    const trailing = 15 / 1.3;
    const gap = 10 / 1.3;

    expect(select.left - panel.left, closeTo(leading, 0.01));
    expect(panel.right - gear.right, closeTo(trailing, 0.01));
    expect(gear.left - select.right, closeTo(gap, 0.01));
    expect(firstPad.left, closeTo(select.left, 0.01));
    expect(lastPad.right, closeTo(gear.right, 0.01));
    // The asymmetric split shares one snapped total: 20 physical pixels, as
    // the symmetric 8 px insets did before the rail-side shift.
    expect(
      ((select.left - panel.left) + (panel.right - gear.right)) * 1.3,
      closeTo(20, 0.01),
    );
  });

  testWidgets('header and grid keep spacing at a fractional pixel ratio', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.2;
    addTearDown(tester.view.reset);
    await pumpPanel(tester, hasTrack: true, padMode: PadMode.sampler);
    final panel = panelRect(tester);
    final select = selectRect(tester);
    final gear = gearRect(tester);
    final firstPad = tester.getRect(find.byType(PadButton).first);

    expect(
      (select.top - panel.top) * 1.2,
      closeTo(10, 0.01),
      reason: 'vertical inset stays 10 physical px',
    );
    expect(
      (gear.left - select.right) * 1.2,
      closeTo(10, 0.01),
      reason: 'header gap stays 10 physical px',
    );
    expect(
      ((select.left - panel.left) + (panel.right - gear.right)) * 1.2,
      closeTo(20, 0.01),
      reason: 'horizontal total stays 20 physical px',
    );
    expect(firstPad.left, closeTo(select.left, 0.01));
  });

  testWidgets('short right-rail grid keeps its scrollbar in the outer inset', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      railOnRight: true,
      size: const Size(360, 90),
    );
    expect(tester.takeException(), isNull);
    final scroll = gridScrollable(tester, of: find.byType(HotCuePads));
    expect(scroll.position.maxScrollExtent, greaterThan(0));

    final rawScrollbar = find.descendant(
      of: find.byType(DeckPadsPanel),
      matching: find.byType(RawScrollbar),
    );
    expect(rawScrollbar, findsOneWidget);
    expect(
      tester.widget<RawScrollbar>(rawScrollbar).scrollbarOrientation,
      ScrollbarOrientation.left,
    );

    final customPaint = find.descendant(
      of: rawScrollbar,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.foregroundPainter is ScrollbarPainter,
      ),
    );
    expect(customPaint, findsOneWidget);
    final painter =
        tester.widget<CustomPaint>(customPaint).foregroundPainter!
            as ScrollbarPainter;
    final bar = tester.getRect(customPaint);
    // The thumb sits on the wide leading inset instead of the 4 px rail side.
    expect(
      painter.hitTestOnlyThumbInteractive(
        const Offset(3, 9),
        PointerDeviceKind.mouse,
      ),
      isTrue,
    );
    expect(
      painter.hitTestOnlyThumbInteractive(
        Offset(bar.width - 3, 9),
        PointerDeviceKind.mouse,
      ),
      isFalse,
    );
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    expect(firstPad.left, closeTo(bar.left + 12, 0.5));
    expect(bar.left + 6, lessThanOrEqualTo(firstPad.left));
    expect(lastPad.right, closeTo(bar.right - 4, 0.5));
  });

  testWidgets('a narrow pane keeps the pads flush with the header', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true, size: const Size(81, 280));
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    final bottomPad = tester.getRect(find.byType(PadButton).at(7));

    // Below the wide-header threshold both the header and the grid go flush.
    expect(firstPad.left, closeTo(select.left, 0.5));
    expect(lastPad.right, closeTo(select.right, 0.5));
    expect(firstPad.left, closeTo(panel.left, 0.5));
    expect(bottomPad.bottom, closeTo(panel.bottom, 0.5));
  });

  testWidgets('hot cue press on empty slot reports the pad', (tester) async {
    final pressed = <(int, bool)>[];
    await pumpPanel(
      tester,
      hasTrack: true,
      onHotCuePress: (slot, shift) => pressed.add((slot, shift)),
    );

    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(pressed, [(1, false)]);
    expect(find.text('0:01.0'), findsOneWidget);
  });

  testWidgets('sampler config menu switches banks', (tester) async {
    await pumpPanel(tester, hasTrack: true);
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();
    expect(padLabel('Sample (Bank 1)'), findsOneWidget);

    final configButton = find.byType(MixerButton);
    final button = tester.widget<MixerButton>(configButton);
    expect(button.variant, MixarButtonVariant.outline);
    expect(button.selected, isFalse);

    await tester.tap(find.bySemanticsLabel('Sample settings'));
    await tester.pumpAndSettle();
    expect(tester.widget<MixerButton>(configButton).selected, isTrue);
    expect(find.text('New bank…'), findsOneWidget);
    expect(find.text('Edit bank…'), findsOneWidget);

    await tester.tap(find.text('Bank 2'));
    await tester.pumpAndSettle();
    expect(padLabel('Sample (Bank 2)'), findsOneWidget);
  });

  testWidgets('wheel over the bank list scrolls the menu', (tester) async {
    tester.view.physicalSize = const Size(800, 180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpPanel(
      tester,
      hasTrack: true,
      padMode: PadMode.sampler,
      size: const Size(360, 260),
      samplerBanks: [
        for (var i = 0; i < 20; i++)
          SamplerBank(id: 'bank-$i', name: 'Bank $i'),
      ],
    );
    await tester.tap(find.bySemanticsLabel('Sample settings'));
    await tester.pumpAndSettle();

    // The bank rows have no scroll view of their own; the wheel must move the
    // single menu viewport. Twenty banks overflow the old 240 px inner cap.
    final ancestorScrollables = find.ancestor(
      of: find.text('Bank 1'),
      matching: find.byType(Scrollable),
    );
    expect(ancestorScrollables, findsOneWidget);
    final outer = tester.state<ScrollableState>(ancestorScrollables).position;
    expect(outer.maxScrollExtent, greaterThan(0));
    expect(outer.pixels, 0);

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.text('Bank 1')),
        scrollDelta: const Offset(0, 120),
      ),
    );
    await tester.pumpAndSettle();

    expect(outer.pixels, greaterThan(0));
  });

  /// keep main's Keyboard / Key Shift coverage, driven through the dropdown
  testWidgets('keyboard and key shift select renders their own pad grids', (
    tester,
  ) async {
    final pressed = <int>[];
    await pumpPanel(
      tester,
      hasTrack: true,
      padMode: PadMode.keyboard,
      onKeyboardPress: pressed.add,
    );

    expect(find.byType(KeyboardPads), findsOneWidget);
    expect(find.byType(KeyShiftPads), findsNothing);
    // Default page range is part of the selected mode label.
    expect(padLabel('Keys (0…+7)'), findsOneWidget);

    // A pad hold forwards the pressed slot to the host.
    await tester.tap(find.text('+1'));
    await tester.pumpAndSettle();
    expect(pressed, [1]);

    // Root cue and page live in the config menu.
    await tester.tap(find.bySemanticsLabel('Keys settings'));
    await tester.pumpAndSettle();
    expect(find.text('Root hot cue'), findsOneWidget);
    expect(find.text('Hot cue 1'), findsOneWidget);
    expect(find.text('-1…-8'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shift').last);
    await tester.pumpAndSettle();
    expect(find.byType(KeyShiftPads), findsOneWidget);
    expect(find.byType(KeyboardPads), findsNothing);
    expect(padLabel('Shift (0…+7)'), findsOneWidget);
  });

  testWidgets('pad mode can change without a track', (tester) async {
    await pumpPanel(tester, hasTrack: false);

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roll').last);
    await tester.pumpAndSettle();
    expect(find.text('ROLL'), findsWidgets);
  });

  testWidgets('momentary pads highlight primary while held', (tester) async {
    await pumpPanel(tester, hasTrack: true);
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jump').last);
    await tester.pumpAndSettle();

    final theme = MixarThemeData.dark();
    final pad = find.byType(PadButton).first;
    expect(padDecorationOf(tester, pad).color, theme.colors.card);
    final gesture = await tester.startGesture(tester.getCenter(pad));
    await tester.pump();
    // The fill carries the state; the pad keeps its own outline.
    expect(padDecorationOf(tester, pad).color, theme.colors.primary);

    await gesture.up();
    await tester.pump();
    expect(padDecorationOf(tester, pad).color, theme.colors.card);
  });

  testWidgets('new bank dialog opens from the config menu', (tester) async {
    await pumpPanel(tester, hasTrack: true);
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Sample settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New bank…'));
    await tester.pumpAndSettle();
    expect(find.text('New bank'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('configurable modes fit the compact pane header', (tester) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(200, 70),
      padMode: PadMode.keyShift,
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.bySemanticsLabel('Shift settings')).width,
      greaterThan(0),
    );
  });

  testWidgets('a narrow configurable header keeps both controls', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(81, 280),
      padMode: PadMode.sampler,
    );
    expect(tester.takeException(), isNull);

    // The narrow header drops the insets and shrinks the gear so the select
    // keeps room for its label row and chevron.
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gearRect(tester),
      leading: 0,
      trailing: 0,
      gap: 4,
      gearSize: const Size(24, 24),
    );
    expect(
      tester.getRect(find.byType(MixarSelect<PadMode>)).width,
      greaterThan(40),
    );
  });

  testWidgets('the header narrows in steps and drops the gear at its floor', (
    tester,
  ) async {
    // 112 px: the wide tier keeps the asymmetric insets and 32 px gear.
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(112, 280),
      padMode: PadMode.sampler,
    );
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gearRect(tester),
    );

    // 111 px: the narrow tier trades the insets and gear size for the select.
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(111, 280),
      padMode: PadMode.sampler,
    );
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gearRect(tester),
      leading: 0,
      trailing: 0,
      gap: 4,
      gearSize: const Size(24, 24),
    );

    // 72 px: the narrowest header that still holds the select and the gear.
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(72, 280),
      padMode: PadMode.sampler,
    );
    expect(tester.takeException(), isNull);
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gearRect(tester),
      leading: 0,
      trailing: 0,
      gap: 4,
      gearSize: const Size(24, 24),
    );

    // 71 px: the gear yields so the select keeps the full width instead of
    // overflowing its label row.
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(71, 280),
      padMode: PadMode.sampler,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(MixerButton), findsNothing);
    expect(tester.getRect(find.byType(MixarSelect<PadMode>)).width, 71);
  });

  testWidgets('config button sits after the select in the header', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();

    final gearFinder = find.descendant(
      of: find.byType(DeckPadsPanel),
      matching: find.byType(MixerButton),
    );
    final gear = tester.getRect(gearFinder);
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gear,
    );
    expect(
      tester.widget<MixerButton>(gearFinder).variant,
      MixarButtonVariant.outline,
    );

    final pads = find.byType(PadButton);
    for (var i = 0; i < pads.evaluate().length; i++) {
      expect(tester.getRect(pads.at(i)).top, greaterThanOrEqualTo(gear.bottom));
    }

    // Anchored to the header, the menu must open into the panel, not above it.
    await tester.tap(find.bySemanticsLabel('Sample settings'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('New bank…')).top,
      greaterThanOrEqualTo(gear.bottom),
    );
  });

  testWidgets('config button clears the select in a tabs-hosted panel', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      bordered: false,
      padMode: PadMode.sampler,
    );
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gearRect(tester),
    );
  });

  testWidgets('configurable modes use the same pad size as plain modes', (
    tester,
  ) async {
    // Wide and short: the grid is height-limited, which is where the old
    // floating-button reserve shrank the configurable modes' pads.
    const size = Size(480, 240);

    await pumpPanel(tester, hasTrack: true, size: size);
    final plain = tester.getSize(find.byType(PadButton).first);

    for (final mode in [PadMode.sampler, PadMode.keyboard, PadMode.keyShift]) {
      await pumpPanel(tester, hasTrack: true, size: size, padMode: mode);
      expect(
        tester.getSize(find.byType(PadButton).first),
        plain,
        reason: '$mode pads must match non-configurable modes',
      );
    }
  });

  testWidgets('sampler duration sits bottom-right like a cue time', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();

    final padRect = tester.getRect(find.byType(PadButton).first);
    final time = tester.getRect(find.text('0:00.5'));
    expect(time.right, closeTo(padRect.right - 8, 0.5));
    expect(time.bottom, closeTo(padRect.bottom - 8, 0.5));
    // The centred name stays above the footer.
    expect(
      tester.getRect(find.text('Kick')).bottom,
      lessThanOrEqualTo(time.top),
    );
  });

  testWidgets('assigned cue rests neutral and fills while held', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    final theme = MixarThemeData.dark();
    final pad = find.byType(PadButton).first;
    BoxDecoration decoration() =>
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(of: pad, matching: find.byType(DecoratedBox))
                      .first,
                )
                .decoration
            as BoxDecoration;

    expect(decoration().color, theme.colors.card);
    // Each pad owns a hairline outline; the accent dot and the held fill carry
    // the state.
    expect(decoration().border, isNotNull);

    final gesture = await tester.startGesture(tester.getCenter(pad));
    await tester.pump();
    expect(decoration().color, hotCueAccent(0).fill.withValues(alpha: 1));

    await gesture.up();
    await tester.pump();
    expect(decoration().color, theme.colors.card);
  });

  testWidgets('pad actions stay disabled without a track', (tester) async {
    await pumpPanel(tester, hasTrack: false);

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roll').last);
    await tester.pumpAndSettle();
    expect(find.text('ROLL'), findsWidgets);
  });

  testWidgets('disabled panel blocks mode selection and pad actions', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true, disabled: true);

    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    expect(find.text('Jump'), findsNothing);
    expect(find.text('0:12.5'), findsOneWidget);

    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(find.text('0:01.0'), findsNothing);
  });

  testWidgets('pointer selection does not leave pad mode select focused', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    final select = find.byType(ShadSelect<PadMode>);

    await tester.tap(select, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roll').last, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(
      tester.state<ShadSelectState<PadMode>>(select).focusNode.hasFocus,
      isFalse,
    );
  });

  testWidgets('keyboard selection keeps pad mode select focused', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    final select = find.byType(ShadSelect<PadMode>);
    final state = tester.state<ShadSelectState<PadMode>>(select);

    state.focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('ROLL'), findsWidgets);
    expect(state.focusNode.hasFocus, isTrue);
  });
}
