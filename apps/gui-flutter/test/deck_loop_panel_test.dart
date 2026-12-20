import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_loop_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
    bool railOnRight = false,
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
                railOnRight: railOnRight,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Pumps the real pane (vertical tab rail included) with Loop selected.
  Future<void> pumpPerformancePanel(
    WidgetTester tester, {
    Size size = const Size(360, 320),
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
            body: SizedBox(
              width: size.width,
              height: size.height,
              child: const DeckPerformancePanel(hasTrack: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.repeat2));
    await tester.pumpAndSettle();
  }

  MixerButton button(WidgetTester tester, String semanticsLabel) {
    return tester
        .widgetList<MixerButton>(find.byType(MixerButton))
        .firstWhere((b) => b.semanticsLabel == semanticsLabel);
  }

  /// A button by its semantics label, without relying on the merged semantic
  /// node (labelled actions also carry their visible text).
  Finder control(String semanticsLabel) => find.byWidgetPredicate(
    (w) => w is MixerButton && w.semanticsLabel == semanticsLabel,
  );

  /// The Loop panel's own scrollable, inside the tab rail.
  Finder loopScrollable() => find
      .descendant(
        of: find.byKey(const ValueKey('deck-loop-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;

  testWidgets('renders the Loop controls with the new labels', (tester) async {
    await pumpPanel(tester);

    expect(find.text('Loop'), findsOneWidget);
    expect(find.text('Length'), findsOneWidget);
    expect(find.text('Region'), findsOneWidget);
    expect(find.text('Set in'), findsOneWidget);
    expect(find.text('Set out'), findsOneWidget);
    expect(find.text('4 beats'), findsOneWidget);
  });

  for (final railOnRight in [false, true]) {
    testWidgets('Loop pane padding shifts toward the '
        '${railOnRight ? 'right' : 'left'} rail', (tester) async {
      await pumpPanel(tester, railOnRight: railOnRight);

      final panel = tester.getRect(find.byType(DeckLoopPanel));
      final scroll = tester.getRect(
        find.byKey(const ValueKey('deck-loop-scroll')),
      );
      final leading = railOnRight ? 24 : 8;
      final trailing = railOnRight ? 8 : 24;
      expect(scroll.left - panel.left, closeTo(leading, 0.5));
      expect(panel.right - scroll.right, closeTo(trailing, 0.5));
      // Vertical padding stays 16 px in the wide form.
      expect(scroll.top - panel.top, closeTo(16, 0.5));
      expect(panel.bottom - scroll.bottom, closeTo(16, 0.5));
    });
  }

  testWidgets('Loop is tonal when active and outline otherwise', (
    tester,
  ) async {
    await pumpPanel(tester, loopActive: true);
    expect(button(tester, 'Toggle loop').variant, MixarButtonVariant.tonal);

    await pumpPanel(tester);
    expect(button(tester, 'Toggle loop').variant, MixarButtonVariant.outline);
  });

  testWidgets('active loop tints only the Loop button, not the panel', (
    tester,
  ) async {
    await pumpPanel(tester, loopActive: true);
    final theme = MixarThemeData.dark();

    // The panel's outermost DecoratedBox is the tool surface, above the body.
    final surface = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(DeckLoopPanel),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = surface.decoration as BoxDecoration;
    expect(decoration.color, theme.colors.background.withValues(alpha: 0.8));
    expect(decoration.color, isNot(theme.colors.primaryTint));
    expect((decoration.border! as Border).top.color, theme.colors.border);

    // The loop length chip stays neutral too; only the Loop action is active.
    final chip = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.text('4 beats'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final chipDecoration = chip.decoration as BoxDecoration;
    expect(
      chipDecoration.color,
      theme.colors.background.withValues(alpha: 0.8),
    );
    expect(chipDecoration.color, isNot(theme.colors.primaryTint));
    expect((chipDecoration.border! as Border).top.color, theme.colors.border);

    expect(button(tester, 'Toggle loop').variant, MixarButtonVariant.tonal);
    expect(button(tester, 'Set loop in').variant, MixarButtonVariant.outline);
    expect(button(tester, 'Set loop out').variant, MixarButtonVariant.outline);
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

  testWidgets('disabled flag disables all five controls', (tester) async {
    await pumpPanel(tester, disabled: true);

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
    expect(find.text('1 beat'), findsOneWidget);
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

  testWidgets('Loop tab fits a 300x250 pane without scrolling', (tester) async {
    await pumpPerformancePanel(tester, size: const Size(300, 250));

    final panel = tester.getRect(find.byType(DeckPerformancePanel));
    for (final label in ['Loop', 'Length', 'Set in', 'Set out']) {
      final finder = find.text(label);
      expect(finder, findsOneWidget, reason: label);
      final rect = tester.getRect(finder);
      expect(rect.top, greaterThanOrEqualTo(panel.top), reason: label);
      expect(rect.bottom, lessThanOrEqualTo(panel.bottom), reason: label);
    }

    final scroll = loopScrollable();
    expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Loop tab stacks in a 216x250 pane and keeps Set out reachable', (
    tester,
  ) async {
    // A 300 px deck gives its performance panel 216 px after the 84 px tempo
    // rail; the 48 px tab rail and 16 px padding leave 136 px of content.
    await pumpPerformancePanel(tester, size: const Size(216, 250));

    expect(find.text('Length'), findsOneWidget);
    expect(find.text('Set in'), findsOneWidget);
    expect(find.text('Set out'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Stacked branch: the stepper icons sit under the value chip.
    final chip = tester.getRect(find.text('4 beats'));
    final minus = tester.getRect(find.bySemanticsLabel('Halve loop length'));
    expect(minus.top, greaterThan(chip.bottom));

    final setOut = control('Set loop out');
    await tester.ensureVisible(setOut);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(setOut);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Loop tab scrolls a 129x168 pane and keeps Set out tappable', (
    tester,
  ) async {
    await pumpPerformancePanel(tester, size: const Size(129, 168));
    expect(tester.takeException(), isNull);

    expect(find.byKey(const ValueKey('deck-loop-scroll')), findsOneWidget);
    final scroll = loopScrollable();
    expect(
      tester.state<ScrollableState>(scroll).position.maxScrollExtent,
      greaterThan(0),
    );

    final setOut = control('Set loop out');
    await tester.ensureVisible(setOut);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(setOut);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The toggle sits below Set out in the ultra column; it must scroll into
    // reach too.
    final toggle = control('Toggle loop');
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Loop tab keeps Double tappable in a short wide 294x168 pane', (
    tester,
  ) async {
    await pumpPerformancePanel(tester, size: const Size(294, 168));
    expect(tester.takeException(), isNull);

    final plus = find.bySemanticsLabel('Double loop length');
    expect(plus, findsOneWidget);

    // The plus must sit inside the scroll viewport at rest, not just inside
    // the panel: no scrolling is needed to reach it.
    final scroll = loopScrollable();
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.pixels, 0);
    final viewport = tester.getRect(scroll);
    final rect = tester.getRect(plus);
    expect(rect.top, greaterThanOrEqualTo(viewport.top));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));

    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
