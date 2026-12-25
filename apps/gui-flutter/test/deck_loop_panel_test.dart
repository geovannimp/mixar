import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_loop_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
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
    DeckLayout layout = const DeckLayout(wide: true, tall: true),
    Size size = const Size(520, 360),
    VoidCallback? onToggleLoop,
    ValueChanged<int>? onSelectBeats,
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
              child: DeckLayoutScope(
                layout: layout,
                child: DeckLoopPanel(
                  loopActive: loopActive,
                  loopPending: loopPending,
                  loopBeats: loopBeats,
                  onToggleLoop: onToggleLoop ?? () {},
                  onSelectBeats: onSelectBeats ?? (_) {},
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
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Pumps the real pane (vertical tab rail included) with Loop selected.
  Future<void> pumpPerformancePanel(
    WidgetTester tester, {
    Size size = const Size(360, 320),
    DeckLayout? layout,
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
              child: DeckPerformancePanel(hasTrack: true, layout: layout),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.repeat2).first);
    await tester.pumpAndSettle();
  }

  Finder control(String semanticsLabel) => find.byWidgetPredicate(
    (w) => w is MTappable && w.semanticsLabel == semanticsLabel,
  );

  MTappable tappable(WidgetTester tester, String semanticsLabel) =>
      tester.widget<MTappable>(control(semanticsLabel));

  BoxDecoration decorationOf(WidgetTester tester, String semanticsLabel) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: control(semanticsLabel),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    return box.decoration as BoxDecoration;
  }

  /// The Loop panel's own scrollable, inside the tab rail.
  Finder loopScrollable() => find
      .descendant(
        of: find.byKey(const ValueKey('deck-loop-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;

  testWidgets('wide layout lays six lengths over the three actions', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(520, 240));

    for (final label in [
      '1 beat',
      '2 beats',
      '4 beats',
      '8 beats',
      '16 beats',
      '32 beats',
    ]) {
      expect(control(label), findsOneWidget, reason: label);
    }
    expect(control('Set loop in'), findsOneWidget);
    expect(control('Set loop out'), findsOneWidget);
    expect(control('Toggle loop'), findsOneWidget);
    expect(find.text('In'), findsNothing);
    expect(find.text('Out'), findsNothing);

    final one = tester.getRect(control('1 beat'));
    final two = tester.getRect(control('2 beats'));
    final four = tester.getRect(control('4 beats'));
    final eight = tester.getRect(control('8 beats'));
    final sixteen = tester.getRect(control('16 beats'));
    final thirtyTwo = tester.getRect(control('32 beats'));
    expect(one.height, closeTo(52, 0.5));
    expect(one.top, closeTo(two.top, 0.5));
    expect(two.top, closeTo(four.top, 0.5));
    expect(eight.top, closeTo(one.top, 0.5));
    expect(sixteen.top, closeTo(one.top, 0.5));
    expect(thirtyTwo.top, closeTo(one.top, 0.5));
    expect(two.left - one.right, closeTo(8, 0.5));
    expect(four.left - two.right, closeTo(8, 0.5));
    expect(eight.left - four.right, closeTo(8, 0.5));
    expect(sixteen.left - eight.right, closeTo(8, 0.5));
    expect(thirtyTwo.left - sixteen.right, closeTo(8, 0.5));

    final setIn = tester.getRect(control('Set loop in'));
    final setOut = tester.getRect(control('Set loop out'));
    final toggle = tester.getRect(control('Toggle loop'));
    expect(setIn.height, closeTo(52, 0.5));
    expect(setOut.top, closeTo(setIn.top, 0.5));
    expect(toggle.top, closeTo(setIn.top, 0.5));
    expect(setIn.top - one.bottom, closeTo(8, 0.5));
    expect(setOut.left - setIn.right, closeTo(8, 0.5));
    expect(toggle.left - setOut.right, closeTo(8, 0.5));
    // Centred vertically in the panel.
    final panel = tester.getRect(find.byType(DeckLoopPanel));
    final contentTop = one.top;
    final contentBottom = setIn.bottom;
    expect(contentTop - panel.top, closeTo(panel.bottom - contentBottom, 1));
  });

  testWidgets('narrow layout uses three rows of three with In/Out/Loop', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      layout: const DeckLayout(wide: false, tall: true),
      size: const Size(266, 240),
    );

    expect(find.text('In'), findsOneWidget);
    expect(find.text('Out'), findsOneWidget);
    expect(find.text('Loop'), findsOneWidget);
    expect(find.text('Set in'), findsNothing);
    expect(find.text('Set out'), findsNothing);

    final rects = [
      for (final label in [
        '1 beat',
        '2 beats',
        '4 beats',
        '8 beats',
        '16 beats',
        '32 beats',
        'Set loop in',
        'Set loop out',
        'Toggle loop',
      ])
        tester.getRect(control(label)),
    ];
    for (final rect in rects) {
      expect(rect.height, closeTo(48, 0.5));
    }
    // Rows: 0-2, 3-5, 6-8.
    expect(rects[1].top, closeTo(rects[0].top, 0.5));
    expect(rects[3].top - rects[0].bottom, closeTo(6, 0.5));
    expect(rects[6].top - rects[3].bottom, closeTo(6, 0.5));
    expect(rects[1].left - rects[0].right, closeTo(6, 0.5));
    expect(rects[2].left - rects[1].right, closeTo(6, 0.5));
    expect(rects[7].left - rects[6].right, closeTo(6, 0.5));
    expect(rects[8].left - rects[7].right, closeTo(6, 0.5));
  });

  testWidgets('current loop length is highlighted', (tester) async {
    await pumpPanel(tester, loopBeats: 8, size: const Size(520, 240));
    final theme = MixarThemeData.dark();

    expect(tappable(tester, '8 beats').selected, isTrue);
    expect(tappable(tester, '4 beats').selected, isFalse);
    final selected = decorationOf(tester, '8 beats');
    expect(selected.color, theme.colors.primaryTint);
    expect(selected.border, isNull);

    final unselected = decorationOf(tester, '4 beats');
    expect(unselected.color, theme.colors.secondary);
    expect((unselected.border! as Border).top.color, theme.colors.border);
  });

  testWidgets('Loop is tonal when active and outlined otherwise', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpPanel(tester, loopActive: true, size: const Size(520, 240));
    expect(tappable(tester, 'Toggle loop').selected, isTrue);
    final active = decorationOf(tester, 'Toggle loop');
    expect(active.color, theme.colors.primaryTint);
    expect(active.border, isNull);

    await pumpPanel(tester, size: const Size(520, 240));
    expect(tappable(tester, 'Toggle loop').selected, isFalse);
    final idle = decorationOf(tester, 'Toggle loop');
    expect(idle.color, const Color(0x00000000));
    expect((idle.border! as Border).top.color, theme.colors.border);
  });

  testWidgets('pending loop lights Set in but not the Loop toggle', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpPanel(tester, loopPending: true, size: const Size(520, 240));

    final setIn = decorationOf(tester, 'Set loop in');
    expect(setIn.color, theme.colors.secondary);
    expect((setIn.border! as Border).top.color, theme.colors.border);
    final toggle = decorationOf(tester, 'Toggle loop');
    expect(toggle.color, const Color(0x00000000));
  });

  testWidgets('no track disables every loop control', (tester) async {
    await pumpPanel(tester, hasTrack: false, size: const Size(520, 240));

    for (final label in [
      '1 beat',
      '2 beats',
      '4 beats',
      '8 beats',
      '16 beats',
      '32 beats',
      'Set loop in',
      'Set loop out',
      'Toggle loop',
    ]) {
      expect(tappable(tester, label).onPress, isNull, reason: label);
    }
  });

  testWidgets('disabled flag disables every loop control', (tester) async {
    await pumpPanel(tester, disabled: true, size: const Size(520, 240));

    for (final label in [
      '1 beat',
      '2 beats',
      '4 beats',
      '8 beats',
      '16 beats',
      '32 beats',
      'Set loop in',
      'Set loop out',
      'Toggle loop',
    ]) {
      expect(tappable(tester, label).onPress, isNull, reason: label);
    }
  });

  testWidgets('each control calls only its own callback', (tester) async {
    final selectedLengths = <int>[];
    var toggle = 0;
    var loopIn = 0;
    var loopOut = 0;
    await pumpPanel(
      tester,
      onSelectBeats: selectedLengths.add,
      onToggleLoop: () => toggle++,
      onLoopIn: () => loopIn++,
      onLoopOut: () => loopOut++,
    );

    List<int> counts() => [loopIn, loopOut, toggle, ...selectedLengths];
    void reset() {
      loopIn = 0;
      loopOut = 0;
      toggle = 0;
      selectedLengths.clear();
    }

    Future<void> tapControl(String semanticsLabel) async {
      await tester.tap(control(semanticsLabel));
      await tester.pumpAndSettle();
    }

    await tapControl('1 beat');
    expect(counts(), [0, 0, 0, 1]);
    reset();

    await tapControl('32 beats');
    expect(counts(), [0, 0, 0, 32]);
    reset();

    await tapControl('Set loop in');
    expect(counts(), [1, 0, 0]);
    reset();

    await tapControl('Set loop out');
    expect(counts(), [0, 1, 0]);
    reset();

    await tapControl('Toggle loop');
    expect(counts(), [0, 0, 1]);
  });

  testWidgets('Loop tab fits a 300x250 pane without scrolling', (tester) async {
    await pumpPerformancePanel(tester, size: const Size(300, 250));

    final panel = tester.getRect(find.byType(DeckPerformancePanel));
    for (final label in ['1 beat', '4 beats', '32 beats']) {
      final finder = control(label);
      expect(finder, findsOneWidget, reason: label);
      final rect = tester.getRect(finder);
      expect(rect.top, greaterThanOrEqualTo(panel.top), reason: label);
      expect(rect.bottom, lessThanOrEqualTo(panel.bottom), reason: label);
    }
    expect(find.text('Set in'), findsOneWidget);
    expect(find.text('Set out'), findsOneWidget);
    expect(find.text('Loop'), findsOneWidget);

    final scroll = loopScrollable();
    expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow Loop panel fits a 266x176 short pane', (tester) async {
    await pumpPerformancePanel(
      tester,
      size: const Size(266, 176),
      layout: const DeckLayout(wide: false, tall: false),
    );

    expect(find.text('In'), findsOneWidget);
    expect(find.text('Out'), findsOneWidget);
    final scroll = loopScrollable();
    expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Loop tab scrolls a short narrow pane and keeps controls tappable',
    (tester) async {
      await pumpPerformancePanel(
        tester,
        size: const Size(191, 140),
        layout: const DeckLayout(wide: false, tall: false),
      );

      expect(find.byKey(const ValueKey('deck-loop-scroll')), findsOneWidget);
      final scroll = loopScrollable();
      expect(
        tester.state<ScrollableState>(scroll).position.maxScrollExtent,
        greaterThan(0),
      );

      for (final label in ['Set loop out', 'Toggle loop']) {
        final finder = control(label);
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(finder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Loop panel has no overflow at text scale 1.3 in wide and narrow',
    (tester) async {
      for (final (layout, size) in [
        (const DeckLayout(wide: true, tall: true), const Size(294, 240)),
        (const DeckLayout(wide: false, tall: false), const Size(191, 176)),
      ]) {
        final theme = MixarThemeData.dark();
        await tester.pumpWidget(
          ProviderScope(
            child: mixarTestMaterialApp(
              theme: theme,
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: SizedBox(
                    width: size.width,
                    height: size.height,
                    child: DeckLayoutScope(
                      layout: layout,
                      child: DeckLoopPanel(
                        loopActive: false,
                        loopBeats: 4,
                        onToggleLoop: () {},
                        onSelectBeats: (_) {},
                        onLoopIn: () {},
                        onLoopOut: () {},
                        hasTrack: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}
