import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_panel.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/mixer/pads/hot_cue_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/key_shift_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/keyboard_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_button.dart';
import 'package:gui_flutter/widgets/mixer/pads/sampler_pads.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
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
    Size size = const Size(360, 320),
    DeckLayout layout = const DeckLayout(wide: true, tall: true),
    double textScale = 1,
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
    SamplerPlayModeSetting? samplerPlayMode,
    bool stemsReady = false,
    bool stemsLive = false,
    bool realtimeStemsEnabled = false,
    void Function(PadMode mode)? onPadMode,
    void Function(int slot, bool shift)? onHotCuePress,
    void Function(int slot)? onKeyboardPress,
    void Function(int slot)? onKeyShiftPress,
    void Function(String name, String? playMode)? onCreateBank,
    void Function(String id, String name, String? playMode)? onSaveBank,
  }) async {
    var mode = padMode;
    final cues = List<DeckHotCue>.from(hotCues);
    var bankId = activeBankId;
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            (ref) async => copyAppSettings(
              defaultAppSettings(),
              selectStyle: selectStyle,
              samplerPlayMode: samplerPlayMode,
            ),
          ),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: SizedBox(
                    width: size.width,
                    height: size.height,
                    child: DeckLayoutScope(
                      layout: layout,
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
                        onSaveBank: (id, name, playMode) =>
                            onSaveBank?.call(id, name, playMode),
                        onCreateBank: (name, playMode) =>
                            onCreateBank?.call(name, playMode),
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
                      ),
                    ),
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

  /// Geometry the header shares at every width: the select starts at the
  /// panel's inset, the gear ends at the same inset, and a fixed 6 px gap
  /// separates them. Wide panels use 8 px, narrow panels 6 px.
  void expectHeaderLayout(
    WidgetTester tester, {
    required Rect panel,
    required Rect select,
    required Rect gear,
    double inset = 8,
    double gap = 6,
    double height = 36,
  }) {
    expect(gear.size, Size.square(height));
    expect(select.height, moreOrLessEquals(height, epsilon: 0.5));
    expect(select.left - panel.left, closeTo(inset, 0.1));
    expect(panel.right - gear.right, closeTo(inset, 0.1));
    expect(gear.left - select.right, closeTo(gap, 0.1));
    expect(gear.center.dy, moreOrLessEquals(select.center.dy, epsilon: 0.5));
  }

  Rect panelRect(WidgetTester tester) =>
      tester.getRect(find.byType(DeckPadsPanel));

  Rect selectRect(WidgetTester tester) =>
      tester.getRect(find.byType(MixarSelect<PadMode>));

  Finder gearFinder() => find.byWidgetPredicate(
    (w) => w is MTappable && (w.semanticsLabel?.endsWith(' settings') ?? false),
  );

  Rect gearRect(WidgetTester tester) => tester.getRect(gearFinder());

  bool showsSettingsButton(WidgetTester tester) {
    final iconFinder = find.byIcon(LucideIcons.settings2);
    return iconFinder.evaluate().isNotEmpty;
  }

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
    final secondPad = tester.getRect(find.byType(PadButton).at(1));
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    final row2Pad = tester.getRect(find.byType(PadButton).at(4));
    final bottomPad = tester.getRect(find.byType(PadButton).at(7));

    // Wide panels use the shared 8 px inset on all edges; the grid keeps an
    // 8 px gap between cells and below the header.
    expect(select.top, closeTo(panel.top + 8, 0.5));
    expect(select.height, closeTo(36, 0.5));
    expect(firstPad.top, closeTo(select.bottom + 8, 0.5));
    expect(firstPad.left, closeTo(select.left, 0.5));
    expect(lastPad.right, closeTo(select.right, 0.5));
    expect(firstPad.left, closeTo(panel.left + 8, 0.5));
    expect(lastPad.right, closeTo(panel.right - 8, 0.5));
    expect(secondPad.left - firstPad.right, closeTo(8, 0.5));
    expect(row2Pad.top - firstPad.bottom, closeTo(8, 0.5));
    expect(bottomPad.bottom, closeTo(panel.bottom - 8, 0.5));
  });

  testWidgets('pad grid keeps the header insets symmetric', (tester) async {
    await pumpPanel(tester, hasTrack: true);
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    final bottomPad = tester.getRect(find.byType(PadButton).at(7));

    expect(select.left - panel.left, closeTo(8, 0.5));
    expect(panel.right - select.right, closeTo(8, 0.5));
    expect(firstPad.left, closeTo(panel.left + 8, 0.5));
    expect(lastPad.right, closeTo(panel.right - 8, 0.5));
    expect(firstPad.top, closeTo(select.bottom + 8, 0.5));
    expect(bottomPad.bottom, closeTo(panel.bottom - 8, 0.5));
  });

  testWidgets('header and grid share the inset and fixed gear gap', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.3;
    addTearDown(tester.view.reset);
    await pumpPanel(tester, hasTrack: true, padMode: PadMode.sampler);
    final panel = panelRect(tester);
    final select = selectRect(tester);
    final gear = gearRect(tester);
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));

    expectHeaderLayout(tester, panel: panel, select: select, gear: gear);
    expect(firstPad.left, closeTo(select.left, 0.01));
    expect(lastPad.right, closeTo(gear.right, 0.01));
    expect((select.left - panel.left) * 1.3, closeTo(8 * 1.3, 0.01));
    expect((gear.left - select.right) * 1.3, closeTo(6 * 1.3, 0.01));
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
      select.top - panel.top,
      closeTo(8, 0.01),
      reason: 'wide vertical inset stays 8 logical px',
    );
    expect(
      gear.left - select.right,
      closeTo(6, 0.01),
      reason: 'header gap stays 6 logical px',
    );
    expect(
      select.left - panel.left,
      closeTo(8, 0.01),
      reason: 'horizontal inset stays 8 logical px',
    );
    expect(panel.right - gear.right, closeTo(8, 0.01));
    expect(firstPad.left, closeTo(select.left, 0.01));
    expect(firstPad.top, closeTo(select.bottom + 8, 0.01));
  });

  testWidgets('short pad grid keeps its scrollbar in the outer inset', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true, size: const Size(360, 90));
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
      ScrollbarOrientation.right,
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
    expect(
      painter.hitTestOnlyThumbInteractive(
        Offset(bar.width - 3, 9),
        PointerDeviceKind.mouse,
      ),
      isTrue,
    );
    expect(
      painter.hitTestOnlyThumbInteractive(
        const Offset(3, 9),
        PointerDeviceKind.mouse,
      ),
      isFalse,
    );
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    expect(firstPad.left, closeTo(bar.left + 8, 0.5));
    expect(lastPad.right, closeTo(bar.right - 8, 0.5));
  });

  testWidgets('a narrow pane uses the shared 6 px inset', (tester) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      size: const Size(191, 280),
      layout: const DeckLayout(wide: false, tall: true),
    );
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    final firstPad = tester.getRect(find.byType(PadButton).first);
    final lastPad = tester.getRect(find.byType(PadButton).at(3));
    final bottomPad = tester.getRect(find.byType(PadButton).at(7));

    expect(select.left - panel.left, closeTo(6, 0.5));
    expect(panel.right - select.right, closeTo(6, 0.5));
    expect(select.height, closeTo(32, 0.5));
    expect(firstPad.left, closeTo(select.left, 0.5));
    expect(lastPad.right, closeTo(select.right, 0.5));
    expect(firstPad.top, closeTo(select.bottom + 6, 0.5));
    expect(bottomPad.bottom, closeTo(panel.bottom - 6, 0.5));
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

    final configButton = gearFinder();
    expect(configButton, findsOneWidget);
    expect(tester.widget<MTappable>(configButton).selected, isFalse);

    await tester.tap(find.bySemanticsLabel('Sample settings'));
    await tester.pumpAndSettle();
    expect(tester.widget<MTappable>(configButton).selected, isTrue);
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
    expect(find.widgetWithText(AppButton, 'Create bank'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  Future<void> openNewBankDialog(WidgetTester tester) async {
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Sample settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New bank…'));
    await tester.pumpAndSettle();
  }

  testWidgets('play mode shows four explained rows', (tester) async {
    await pumpPanel(tester, hasTrack: true);
    await openNewBankDialog(tester);

    for (final text in [
      'Default',
      'Follows Settings, now Oneshot',
      'Oneshot',
      'Press once. Plays to the end',
      'Hold',
      'Plays while you hold the pad',
      'Loop',
      'Repeats while you hold the pad',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('Default names the mode that is set in Settings', (tester) async {
    await pumpPanel(
      tester,
      hasTrack: true,
      samplerPlayMode: SamplerPlayModeSetting.hold,
    );
    await openNewBankDialog(tester);

    expect(find.text('Default'), findsOneWidget);
    expect(find.text('Follows Settings, now Hold'), findsOneWidget);
  });

  testWidgets('saving Default still sends a null play mode', (tester) async {
    String? createdName;
    String? createdPlayMode = 'sentinel';
    await pumpPanel(
      tester,
      hasTrack: true,
      onCreateBank: (name, playMode) {
        createdName = name;
        createdPlayMode = playMode;
      },
    );
    await openNewBankDialog(tester);

    await tester.tap(find.text('Create bank'));
    await tester.pumpAndSettle();

    expect(createdName, 'Bank 3');
    expect(createdPlayMode, isNull);
  });

  testWidgets('bank name has focus and Enter creates the bank', (tester) async {
    String? createdName;
    String? createdPlayMode = 'sentinel';
    await pumpPanel(
      tester,
      hasTrack: true,
      onCreateBank: (name, playMode) {
        createdName = name;
        createdPlayMode = playMode;
      },
    );
    await openNewBankDialog(tester);

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(createdName, 'Bank 3');
    expect(createdPlayMode, isNull);
    expect(find.text('New bank'), findsNothing);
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
      size: const Size(191, 280),
      layout: const DeckLayout(wide: false, tall: true),
      padMode: PadMode.sampler,
    );
    expect(tester.takeException(), isNull);

    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gearRect(tester),
      inset: 6,
      gap: 6,
      height: 32,
    );
    expect(
      tester.getRect(find.byType(MixarSelect<PadMode>)).width,
      greaterThan(40),
    );
  });

  testWidgets('settings2 shows only for Sample, Keys and Shift', (
    tester,
  ) async {
    for (final mode in [
      PadMode.hotCue,
      PadMode.loopRoll,
      PadMode.beatJump,
      PadMode.stems,
    ]) {
      await pumpPanel(tester, hasTrack: true, padMode: mode);
      expect(showsSettingsButton(tester), isFalse, reason: '$mode');
      final panel = panelRect(tester);
      final select = selectRect(tester);
      expect(select.left - panel.left, closeTo(8, 0.1), reason: '$mode');
      expect(panel.right - select.right, closeTo(8, 0.1), reason: '$mode');
      expect(select.height, closeTo(36, 0.1), reason: '$mode');
    }

    for (final mode in [PadMode.sampler, PadMode.keyboard, PadMode.keyShift]) {
      await pumpPanel(tester, hasTrack: true, padMode: mode);
      expect(showsSettingsButton(tester), isTrue, reason: '$mode');
      expectHeaderLayout(
        tester,
        panel: panelRect(tester),
        select: selectRect(tester),
        gear: gearRect(tester),
      );
      expect(
        selectRect(tester).width,
        lessThan(panelRect(tester).width),
        reason: '$mode select leaves room for the settings button',
      );
    }
  });

  testWidgets('pad select height follows the shared deck layout', (
    tester,
  ) async {
    for (final (layout, expected) in [
      (const DeckLayout(wide: true, tall: true), 36.0),
      (const DeckLayout(wide: true, tall: false), 32.0),
      (const DeckLayout(wide: false, tall: true), 32.0),
      (const DeckLayout(wide: false, tall: false), 28.0),
    ]) {
      await pumpPanel(
        tester,
        hasTrack: true,
        size: const Size(200, 200),
        layout: layout,
        padMode: PadMode.keyShift,
      );
      expect(selectRect(tester).height, closeTo(expected, 0.5));
      expect(gearRect(tester).height, closeTo(expected, 0.5));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('config button sits after the select in the header', (
    tester,
  ) async {
    await pumpPanel(tester, hasTrack: true);
    await tester.tap(find.byType(MixarSelect<PadMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sample').last);
    await tester.pumpAndSettle();

    final gear = gearRect(tester);
    expectHeaderLayout(
      tester,
      panel: panelRect(tester),
      select: selectRect(tester),
      gear: gear,
    );
    expect(tester.widget<MTappable>(gearFinder()).onPress, isNotNull);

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

  testWidgets('pads panel has no overflow at text scale 1.3 across layouts', (
    tester,
  ) async {
    for (final (layout, size) in [
      (const DeckLayout(wide: true, tall: true), const Size(360, 320)),
      (const DeckLayout(wide: true, tall: false), const Size(360, 220)),
      (const DeckLayout(wide: false, tall: true), const Size(266, 240)),
      (const DeckLayout(wide: false, tall: false), const Size(191, 176)),
    ]) {
      for (final mode in [
        PadMode.hotCue,
        PadMode.sampler,
        PadMode.keyboard,
        PadMode.keyShift,
      ]) {
        await pumpPanel(
          tester,
          hasTrack: true,
          size: size,
          layout: layout,
          padMode: mode,
          textScale: 1.3,
        );
        expect(tester.takeException(), isNull, reason: '$layout $mode');
      }
    }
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
