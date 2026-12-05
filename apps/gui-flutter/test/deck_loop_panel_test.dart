import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/widgets/mixer/deck_loop_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    bool loopActive = false,
    bool loopPending = false,
    int loopBeats = 4,
    bool hasTrack = true,
    bool disabled = false,
    Size size = const Size(360, 360),
    VoidCallback? onToggleLoop,
    VoidCallback? onHalveBeats,
    VoidCallback? onDoubleBeats,
    VoidCallback? onLoopIn,
    VoidCallback? onLoopOut,
  }) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SizedBox(
              width: size.width,
              height: size.height,
              child: DeckLoopPanel(
                loopActive: loopActive,
                loopPending: loopPending,
                loopBeats: loopBeats,
                onToggleLoop: onToggleLoop ?? () {},
                onHalveBeats: onHalveBeats ?? () {},
                onDoubleBeats: onDoubleBeats ?? () {},
                onLoopIn: onLoopIn ?? () {},
                onLoopOut: onLoopOut ?? () {},
                hasTrack: hasTrack,
                disabled: disabled,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  MixerButton button(WidgetTester tester, String semanticsLabel) {
    return tester
        .widgetList<MixerButton>(find.byType(MixerButton))
        .firstWhere((b) => b.semanticsLabel == semanticsLabel);
  }

  testWidgets('renders the Loop controls with the new labels', (tester) async {
    await pumpPanel(tester);

    expect(find.text('Loop'), findsOneWidget);
    expect(find.text('Length'), findsOneWidget);
    expect(find.text('Region'), findsOneWidget);
    expect(find.text('Set in'), findsOneWidget);
    expect(find.text('Set out'), findsOneWidget);
    expect(find.text('4 beats'), findsOneWidget);
  });

  testWidgets('Loop is secondary when active and outline otherwise', (
    tester,
  ) async {
    await pumpPanel(tester, loopActive: true);
    expect(button(tester, 'Toggle loop').variant, MixarButtonVariant.secondary);

    await pumpPanel(tester);
    expect(button(tester, 'Toggle loop').variant, MixarButtonVariant.outline);
  });

  testWidgets('no track disables all five controls', (tester) async {
    await pumpPanel(tester, hasTrack: false);

    for (final label in [
      'Halve loop length',
      'Double loop length',
      'Set loop in',
      'Set loop out',
      'Toggle loop',
    ]) {
      expect(button(tester, label).onPress, isNull, reason: label);
    }
  });

  testWidgets('pending loop lights Set in but not the Loop toggle', (
    tester,
  ) async {
    await pumpPanel(tester, loopPending: true);

    expect(button(tester, 'Set loop in').variant, MixarButtonVariant.secondary);
    expect(button(tester, 'Toggle loop').variant, MixarButtonVariant.outline);
  });

  testWidgets('stepper bounds disable Halve at 1 and Double at 32', (
    tester,
  ) async {
    await pumpPanel(tester, loopBeats: 1);
    expect(button(tester, 'Halve loop length').onPress, isNull);
    expect(button(tester, 'Double loop length').onPress, isNotNull);

    await pumpPanel(tester, loopBeats: 32);
    expect(button(tester, 'Halve loop length').onPress, isNotNull);
    expect(button(tester, 'Double loop length').onPress, isNull);
  });

  testWidgets('each control calls only its own callback', (tester) async {
    var toggle = 0;
    var halve = 0;
    var double = 0;
    var loopIn = 0;
    var loopOut = 0;
    await pumpPanel(
      tester,
      onToggleLoop: () => toggle++,
      onHalveBeats: () => halve++,
      onDoubleBeats: () => double++,
      onLoopIn: () => loopIn++,
      onLoopOut: () => loopOut++,
    );

    List<int> counts() => [halve, double, loopIn, loopOut, toggle];
    void reset() {
      halve = 0;
      double = 0;
      loopIn = 0;
      loopOut = 0;
      toggle = 0;
    }

    Future<void> tapControl(String semanticsLabel) async {
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MixerButton && w.semanticsLabel == semanticsLabel,
        ),
      );
      await tester.pumpAndSettle();
    }

    await tapControl('Halve loop length');
    expect(counts(), [1, 0, 0, 0, 0]);
    reset();

    await tapControl('Double loop length');
    expect(counts(), [0, 1, 0, 0, 0]);
    reset();

    await tapControl('Set loop in');
    expect(counts(), [0, 0, 1, 0, 0]);
    reset();

    await tapControl('Set loop out');
    expect(counts(), [0, 0, 0, 1, 0]);
    reset();

    await tester.tap(find.text('Loop'));
    await tester.pumpAndSettle();
    expect(counts(), [0, 0, 0, 0, 1]);
  });
}
