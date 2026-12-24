import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/mixer/levels_panel.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'support/bus_events.dart';
import 'support/fx_events.dart';
import 'support/header_harness.dart';

Finder inPanel(Finder matching) =>
    find.descendant(of: find.byType(LevelsPanel), matching: matching);

Finder slider(String label) => find.descendant(
  of: find.byType(LevelsPanel),
  matching: find.byWidgetPredicate(
    (widget) => widget is FaderSlider && widget.semanticLabel == label,
  ),
);

Future<void> openLevels(WidgetTester tester) async {
  await tester.tap(headerTappable('Master levels'));
  await tester.pumpAndSettle();
  expect(find.byType(LevelsPanel), findsOneWidget);
}

Future<void> dragAllPanelFaders(WidgetTester tester) async {
  await tester.drag(slider('Master level'), const Offset(-40, 0));
  await tester.pumpAndSettle();
  await tester.drag(slider('Headphone level'), const Offset(-40, 0));
  await tester.pumpAndSettle();
  await tester.drag(slider('Cue/Mst'), const Offset(30, 0));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('keeps the master, cue, headphone and mix controls', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 1400,
      fxSlots: [echoSlot()],
    );
    await openLevels(tester);

    final panelRect = tester.getRect(find.byType(LevelsPanel));
    final divider = tester.getRect(
      find.byKey(const ValueKey('levels-divider')),
    );
    expect(divider.left, panelRect.left);
    expect(divider.width, panelRect.width);
    expect(divider.height, 1);

    expect(inPanel(find.text('Master')), findsNWidgets(2));
    expect(inPanel(find.text('Headphones')), findsOneWidget);
    expect(inPanel(find.text('Volume')), findsNWidgets(2));
    expect(inPanel(find.text('Cue')), findsOneWidget);
    expect(inPanel(find.byIcon(LucideIcons.headphones)), findsOneWidget);
    expect(inPanel(find.byType(LevelMeter)), findsOneWidget);
    expect(
      tester.getSize(inPanel(find.byType(LevelMeter))),
      const Size(196, 13),
    );

    expect(inPanel(find.byType(FaderSlider)), findsNWidgets(3));
    expect(inPanel(find.byType(MixarSlider)), findsNothing);
    final master = tester.widget<FaderSlider>(slider('Master level'));
    final headphone = tester.widget<FaderSlider>(slider('Headphone level'));
    final mix = tester.widget<FaderSlider>(slider('Cue/Mst'));
    expect(master.value, 100);
    expect(headphone.value, 100);
    expect(mix.value, 50);
    for (final s in [master, headphone, mix]) {
      expect(s.orientation, FaderOrientation.horizontal);
      expect(s.step, 0.05);
      expect(s.disabled, isFalse);
      expect(s.semanticFormatterCallback!(50), '50%');
    }
    expect(master.defaultValue, 100);
    expect(headphone.defaultValue, 100);
    expect(master.showIndicator, isTrue);
    expect(headphone.showIndicator, isTrue);
    expect(mix.defaultValue, 50);
    expect(mix.showIndicator, isFalse);
    expect(mix.showMarkers, isTrue);
    expect(mix.centerNotch, isTrue);

    final masterCue = tester.widget<MTappable>(
      find.descendant(
        of: find.byType(LevelsPanel),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is MTappable && widget.semanticsLabel == 'Master cue',
        ),
      ),
    );
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is MTappable && widget.semanticsLabel == 'Master cue',
      ),
    );
    await tester.pumpAndSettle();
    expect(harness.engine.masterCues, [true]);
    expect(masterCue.onPress, isNotNull);
  });

  testWidgets('stopped engine disables all panel faders and blocks changes', (
    tester,
  ) async {
    final harness = await pumpAppHeader(tester, width: 1400, running: false);
    harness.container
        .read(engineUiProvider.notifier)
        .apply(
          engineSnapshotEvent(
            running: false,
            masterVolume: 0.4,
            cueVolume: 0.6,
            cueMix: 0.25,
          ),
        );
    await tester.pumpAndSettle();
    await openLevels(tester);

    final faders = tester
        .widgetList<FaderSlider>(inPanel(find.byType(FaderSlider)))
        .toList();
    expect(faders, hasLength(3));
    for (final fader in faders) {
      expect(fader.disabled, isTrue);
    }
    expect(tester.widget<FaderSlider>(slider('Master level')).value, 40);
    expect(tester.widget<FaderSlider>(slider('Headphone level')).value, 60);
    expect(tester.widget<FaderSlider>(slider('Cue/Mst')).value, 25);
    expect(inPanel(find.text('40%')), findsOneWidget);
    expect(inPanel(find.text('60%')), findsOneWidget);

    await dragAllPanelFaders(tester);

    expect(harness.container.read(engineRunningProvider), isFalse);
    expect(harness.engine.masterVolumes, isEmpty);
    expect(harness.engine.cueVolumes, isEmpty);
    expect(harness.engine.cueMixes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('master, cue and mix sliders drive the engine', (tester) async {
    final harness = await pumpAppHeader(tester, width: 1400);
    await openLevels(tester);

    await tester.drag(slider('Master level'), const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(harness.engine.masterVolumes, isNotEmpty);
    expect(harness.engine.masterVolumes.last, lessThan(1.0));
    expect(harness.engine.masterVolumes.last, greaterThanOrEqualTo(0.0));

    await tester.drag(slider('Headphone level'), const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(harness.engine.cueVolumes, isNotEmpty);
    expect(harness.engine.cueVolumes.last, lessThan(1.0));

    await tester.drag(slider('Cue/Mst'), const Offset(30, 0));
    await tester.pumpAndSettle();
    expect(harness.engine.cueMixes, isNotEmpty);
    expect(harness.engine.cueMixes.last, inInclusiveRange(0.0, 1.0));
  });

  testWidgets('volume and cue values follow engine snapshots', (tester) async {
    final harness = await pumpAppHeader(tester, width: 1400);
    harness.container
        .read(engineUiProvider.notifier)
        .apply(engineSnapshotEvent(masterVolume: 0.3, cueMix: 0.2));
    await tester.pumpAndSettle();
    await openLevels(tester);

    expect(tester.widget<FaderSlider>(slider('Master level')).value, 30);
    expect(tester.widget<FaderSlider>(slider('Cue/Mst')).value, 20);
    expect(inPanel(find.text('30%')), findsOneWidget);
  });

  testWidgets('double-tap on a slider thumb resets to its default', (
    tester,
  ) async {
    final harness = await pumpAppHeader(tester, width: 1400);
    harness.container
        .read(engineUiProvider.notifier)
        .apply(engineSnapshotEvent(masterVolume: 0.3, cueMix: 0.2));
    await tester.pumpAndSettle();
    await openLevels(tester);

    Future<void> doubleTapThumb(Finder finder, double t) async {
      final rect = tester.getRect(finder);
      // Horizontal fader thumb centre travels between 6px end caps.
      final thumbX = rect.left + 6 + t * (rect.width - 12);
      final point = Offset(thumbX, rect.center.dy);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point);
      await tester.pumpAndSettle();
    }

    await doubleTapThumb(slider('Master level'), 0.3);
    expect(harness.engine.masterVolumes, isNotEmpty);
    expect(harness.engine.masterVolumes.last, closeTo(1.0, 1e-6));

    await doubleTapThumb(slider('Cue/Mst'), 0.2);
    expect(harness.engine.cueMixes, isNotEmpty);
    expect(harness.engine.cueMixes.last, closeTo(0.5, 1e-6));
  });

  testWidgets('master cue uses primary state colours when on', (tester) async {
    final harness = await pumpAppHeader(tester, width: 1400);
    harness.container
        .read(engineUiProvider.notifier)
        .apply(engineSnapshotEvent(masterCue: true));
    await tester.pumpAndSettle();
    await openLevels(tester);

    final theme = MixarThemeData.dark();
    final cue = tester.widget<MTappable>(
      find.byWidgetPredicate(
        (widget) =>
            widget is MTappable && widget.semanticsLabel == 'Master cue',
      ),
    );
    expect(cue.selected, isTrue);
    final box = tester.widget<DecoratedBox>(
      inPanel(
        find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  theme.colors.primaryTint,
        ),
      ),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, theme.colors.primaryTint);
    expect((decoration.border as Border).top.color, theme.colors.primary);
    final icon = tester.widget<Icon>(
      inPanel(find.byIcon(LucideIcons.headphones)),
    );
    expect(icon.color, theme.colors.primary);
  });

  testWidgets('Enable in settings links to the Preview bus and closes', (
    tester,
  ) async {
    final harness = await pumpAppHeader(tester, width: 1400);
    await openLevels(tester);

    final link = find.descendant(
      of: find.byType(LevelsPanel),
      matching: find.widgetWithText(AppButton, 'Enable in settings'),
    );
    expect(link, findsOneWidget);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    final deepLink = harness.container.read(pendingSettingsDeepLinkProvider);
    expect(deepLink, isNotNull);
    expect(deepLink!.section, SettingsSection.audio);
    expect(deepLink.scrollToPreviewBus, isTrue);
  });

  testWidgets('Enable in settings is absent when preview bus is on', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 1400, previewEnabled: true);
    await openLevels(tester);
    expect(
      find.descendant(
        of: find.byType(LevelsPanel),
        matching: find.widgetWithText(AppButton, 'Enable in settings'),
      ),
      findsNothing,
    );
  });
}
