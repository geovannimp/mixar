import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/theme/app_typography.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart'
    show defaultAppSettings;
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_tempo_panel.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'support/mixar_material_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpPanel(
    WidgetTester tester, {
    double speed = 0.5,
    double tempoRange = kDefaultTempoRange,
    SyncMode syncMode = SyncMode.off,
    bool isMaster = false,
    double? trackBpm,
    double? playbackRatio,
    List<double> tempoRangeSteps = kTempoRangeSteps,
    ValueChanged<double>? onSpeedChange,
    ValueChanged<double>? onTempoRangeChange,
    ValueChanged<bool>? onToggleSync,
    DeckLayout layout = const DeckLayout(wide: true, tall: true),
    bool tempoOnRight = true,
    Size size = const Size(88, 520),
    bool enabled = true,
    bool loading = false,
  }) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: DeckTempoPanel(
                  accent: DeckAccent.a,
                  speed: speed,
                  tempoRange: tempoRange,
                  syncMode: syncMode,
                  isMaster: isMaster,
                  trackBpm: trackBpm,
                  playbackRatio: playbackRatio,
                  tempoRangeSteps: tempoRangeSteps,
                  enabled: enabled,
                  loading: loading,
                  layout: layout,
                  tempoOnRight: tempoOnRight,
                  onSpeedChange: onSpeedChange ?? (_) {},
                  onTempoRangeChange: onTempoRangeChange ?? (_) {},
                  onToggleSync: onToggleSync ?? (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  BoxDecoration surfaceOfText(WidgetTester tester, String text) {
    final decorated = tester.widget<DecoratedBox>(
      find
          .ancestor(of: find.text(text), matching: find.byType(DecoratedBox))
          .first,
    );
    return decorated.decoration as BoxDecoration;
  }

  testWidgets('rail renders the deck sizes, colours and readouts', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpPanel(
      tester,
      trackBpm: 128,
      tempoRange: 0.08,
      size: const Size(88, 410),
    );

    expect(tester.getSize(find.byType(DeckTempoPanel)), const Size(88, 410));
    final bpm = find.text(formatBpm(effectiveBpm(128, 0.5)));
    expect(bpm, findsOneWidget);
    final bpmStyle = tester.widget<Text>(bpm).style!;
    expect(bpmStyle.fontSize, 18);
    expect(bpmStyle.fontWeight, FontWeight.w600);
    expect(bpmStyle.fontFamily, MixarFonts.notoSansMono);
    expect(bpmStyle.color, deckInk(DeckAccent.a, theme.colors.brightness));
    expect(bpmStyle.fontFeatures, contains(const FontFeature.tabularFigures()));

    final pitch = find.text(formatPitchPercent(0.5, 0.08));
    expect(pitch, findsOneWidget);
    final pitchStyle = tester.widget<Text>(pitch).style!;
    expect(pitchStyle.fontSize, 12);
    expect(pitchStyle.color, theme.colors.mutedForeground);

    final fader = tester.widget<FaderSlider>(find.byType(FaderSlider));
    expect(fader.orientation, FaderOrientation.vertical);
    expect(fader.disabled, isFalse);
    expect(fader.showMarkers, isTrue);
    expect(fader.showIndicator, isFalse);

    expect(find.text('Sync'), findsOneWidget);
    expect(find.text('Master'), findsNothing);
    expect(find.byIcon(LucideIcons.crown), findsNothing);
    expect(find.byIcon(LucideIcons.lock), findsNothing);
    expect(find.byIcon(LucideIcons.lockOpen), findsNothing);
    final syncDecoration = surfaceOfText(tester, 'Sync');
    expect(syncDecoration.color, const Color(0x00000000));
    expect(syncDecoration.border!.top.color, theme.colors.border);
    expect(find.text(formatTempoRange(0.08)), findsOneWidget);
  });

  testWidgets('short rail keeps the 80 width and 56 range pill', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      layout: const DeckLayout(wide: true, tall: false),
      size: const Size(80, 280),
    );

    expect(tester.getSize(find.byType(DeckTempoPanel)).width, 80);
    final range = tester.getRect(find.text('±6%'));
    expect(range.width, lessThanOrEqualTo(56));
    expect(tester.takeException(), isNull);
  });

  testWidgets('master deck shows disabled dim Sync and leaves fader enabled', (
    tester,
  ) async {
    final beats = <bool>[];
    await pumpPanel(
      tester,
      isMaster: true,
      syncMode: SyncMode.tempo,
      trackBpm: 128,
      onToggleSync: beats.add,
    );

    expect(find.text('Sync'), findsOneWidget);
    expect(find.text('Tempo'), findsNothing);
    expect(find.text('Master'), findsNothing);
    expect(find.text('Set master'), findsNothing);
    expect(find.byIcon(LucideIcons.crown), findsNothing);
    expect(find.byIcon(LucideIcons.lock), findsNothing);
    expect(
      tester.widget<FaderSlider>(find.byType(FaderSlider)).disabled,
      isFalse,
    );
    final opacity = tester.widget<Opacity>(
      find
          .ancestor(of: find.text('Sync'), matching: find.byType(Opacity))
          .first,
    );
    expect(opacity.opacity, MixarThemeData.dark().colors.disabledOpacity);

    await tester.tap(find.text('Sync'));
    await tester.longPress(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(beats, isEmpty);
  });

  testWidgets('sync labels and fills follow off, tempo, beat and master', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    final beats = <bool>[];
    await pumpPanel(tester, syncMode: SyncMode.tempo, onToggleSync: beats.add);

    expect(find.text('Tempo'), findsOneWidget);
    final tempoDecoration = surfaceOfText(tester, 'Tempo');
    expect(tempoDecoration.color, theme.colors.primaryTint);
    expect(
      tester.widget<Text>(find.text('Tempo')).style!.color,
      theme.colors.primary,
    );
    expect(
      tester.widget<FaderSlider>(find.byType(FaderSlider)).disabled,
      isTrue,
    );

    await pumpPanel(tester, syncMode: SyncMode.beat, onToggleSync: beats.add);
    expect(find.text('Beat'), findsOneWidget);
    expect(surfaceOfText(tester, 'Beat').color, theme.colors.primaryTint);
    expect(
      tester.widget<Text>(find.text('Beat')).style!.color,
      theme.colors.primary,
    );
  });

  testWidgets('only the Sync button toggles: tap, Shift+press and long press', (
    tester,
  ) async {
    final beats = <bool>[];
    await pumpPanel(tester, trackBpm: 128, onToggleSync: beats.add);

    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(beats, [false]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Sync'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(beats, [false, true]);

    await tester.longPress(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(beats, [false, true, true]);

    final bpmText = formatBpm(effectiveBpm(128, 0.5));
    await tester.tap(find.text(bpmText));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text(bpmText));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(beats, [false, true, true]);
  });

  testWidgets(
    'Sync is a focusable button with semantics and keyboard activation',
    (tester) async {
      bool focusInSync() {
        final context = FocusManager.instance.primaryFocus?.context;
        if (context == null) {
          return false;
        }
        var found = false;
        context.visitAncestorElements((element) {
          if (element.widget.key == const ValueKey('tempo-sync-button')) {
            found = true;
            return false;
          }
          return true;
        });
        return found;
      }

      final beats = <bool>[];
      await pumpPanel(tester, onToggleSync: beats.add);
      expect(find.bySemanticsLabel('Sync'), findsOneWidget);

      for (var i = 0; i < 6 && !focusInSync(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focusInSync(), isTrue);
      final focusedSurface = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(const ValueKey('tempo-sync-button')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (focusedSurface.decoration as BoxDecoration).border!.top.color,
        MixarThemeData.dark().colors.primary,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(beats, [false]);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(beats, [false, false]);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(beats, [false, false, true]);
    },
  );

  testWidgets('bar lays out from the mixer side and mirrors for deck B', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      layout: const DeckLayout(wide: false, tall: true),
      size: const Size(306, 40),
      trackBpm: 128,
      tempoRange: 0.08,
    );

    expect(tester.getSize(find.byType(DeckTempoPanel)), const Size(306, 40));
    final bpmText = formatBpm(effectiveBpm(128, 0.5));
    final rangeText = formatTempoRange(0.08);
    final sync = tester.getRect(find.text('Sync'));
    final range = tester.getRect(find.text(rangeText));
    final fader = tester.getRect(find.byType(FaderSlider));
    final bpm = tester.getRect(find.text(bpmText));
    expect(sync.left, lessThan(range.left));
    expect(range.left, lessThan(fader.left));
    expect(fader.left, lessThan(bpm.left));

    expect(find.byType(FaderSlider).evaluate().length, 1);
    expect(
      tester.widget<FaderSlider>(find.byType(FaderSlider)).orientation,
      FaderOrientation.horizontal,
    );
    expect(tester.getRect(find.byType(FaderSlider)).height, 30);

    final syncBox = find
        .ancestor(of: find.text('Sync'), matching: find.byType(DecoratedBox))
        .first;
    final rangeBox = find
        .ancestor(of: find.text(rangeText), matching: find.byType(DecoratedBox))
        .first;
    expect(tester.getSize(syncBox).width, 56);
    expect(tester.getSize(syncBox).height, 32);
    expect(tester.getSize(rangeBox).width, 44);
    expect(tester.getSize(rangeBox).height, 32);

    // Pitch is hidden in the bar; its value is still in the BPM tooltip and
    // semantics label.
    final pitchText = formatPitchPercent(0.5, 0.08);
    expect(find.text(pitchText), findsNothing);
    final tip = tester.widget<AppTooltip>(
      find
          .ancestor(of: find.text(bpmText), matching: find.byType(AppTooltip))
          .first,
    );
    expect(tip.description, contains(pitchText));
    expect(
      find.bySemanticsLabel(RegExp(RegExp.escape(pitchText))),
      findsOneWidget,
    );
    expect(tester.widget<Text>(find.text(bpmText)).style!.fontSize, 15);

    // Mirror: BPM sits on the mixer side (left) and Sync on the outer side.
    await pumpPanel(
      tester,
      layout: const DeckLayout(wide: false, tall: true),
      tempoOnRight: false,
      size: const Size(306, 40),
      trackBpm: 128,
      tempoRange: 0.08,
    );
    final syncB = tester.getRect(find.text('Sync'));
    final rangeB = tester.getRect(find.text(rangeText));
    final faderB = tester.getRect(find.byType(FaderSlider));
    final bpmB = tester.getRect(find.text(bpmText));
    expect(bpmB.left, lessThan(faderB.left));
    expect(faderB.left, lessThan(rangeB.left));
    expect(rangeB.left, lessThan(syncB.left));
    expect(find.byType(FaderSlider).evaluate().length, 1);
  });

  testWidgets('short bar is 36 high and keeps its controls', (tester) async {
    await pumpPanel(
      tester,
      layout: const DeckLayout(wide: false, tall: false),
      size: const Size(300, 36),
    );

    expect(tester.getSize(find.byType(DeckTempoPanel)).height, 36);
    expect(find.text('Sync'), findsOneWidget);
    expect(find.text('±6%'), findsOneWidget);
    expect(find.byType(FaderSlider), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bar BPM tap does not toggle sync', (tester) async {
    final beats = <bool>[];
    await pumpPanel(
      tester,
      layout: const DeckLayout(wide: false, tall: true),
      size: const Size(306, 40),
      trackBpm: 128,
      onToggleSync: beats.add,
    );

    await tester.tap(find.text(formatBpm(effectiveBpm(128, 0.5))));
    await tester.pumpAndSettle();
    expect(beats, isEmpty);
  });

  testWidgets('synced deck mirrors master BPM outside the fader range', (
    tester,
  ) async {
    for (final range in [kDefaultTempoRange, 0.25]) {
      await pumpPanel(
        tester,
        speed: 0,
        tempoRange: range,
        syncMode: SyncMode.tempo,
        trackBpm: 100,
        playbackRatio: 1.2,
      );

      expect(find.text(formatBpm(120)), findsOneWidget);
      expect(find.text(formatRatioPercent(1.2)), findsOneWidget);
    }
  });

  testWidgets('range tap reports next step without local display change', (
    tester,
  ) async {
    final ranges = <double>[];
    await pumpPanel(tester, onTempoRangeChange: ranges.add);

    await tester.tap(find.text('±6%'));
    await tester.pumpAndSettle();

    expect(ranges, [0.10]);
    expect(find.text('±6%'), findsOneWidget);
    expect(find.text('±10%'), findsNothing);
  });

  testWidgets('short rail and bar keep every readout on one line at 1.3x', (
    tester,
  ) async {
    for (final (layout, size) in [
      (const DeckLayout(wide: true, tall: false), const Size(80, 280)),
      (const DeckLayout(wide: false, tall: false), const Size(300, 36)),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPanel(
        tester,
        layout: layout,
        size: size,
        trackBpm: 174,
        speed: 0,
        tempoRange: 0.25,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Sync'), findsOneWidget);
    }
  });
}
