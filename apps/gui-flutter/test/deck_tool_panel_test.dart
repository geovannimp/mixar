import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpWidget(
    WidgetTester tester,
    Widget child, {
    double width = 220,
  }) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: Scaffold(
            body: Center(
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder control(String semanticsLabel) => find.byWidgetPredicate(
    (w) => w is MTappable && w.semanticsLabel == semanticsLabel,
  );

  testWidgets('deckToolButton renders a pill action at the requested height', (
    tester,
  ) async {
    await pumpWidget(
      tester,
      deckToolButton(
        height: 52,
        semanticsLabel: '4 beats',
        onPress: () {},
        child: const Text('4'),
      ),
    );
    expect(tester.getSize(control('4 beats')).height, 52);
    expect(find.text('4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deckToolButton styles filled, selected, pending and disabled', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpWidget(
      tester,
      Column(
        children: [
          deckToolButton(
            height: 48,
            semanticsLabel: 'idle',
            onPress: () {},
            child: const Text('idle'),
          ),
          deckToolButton(
            height: 48,
            semanticsLabel: 'selected',
            selected: true,
            onPress: () {},
            child: const Text('selected'),
          ),
          deckToolButton(
            height: 48,
            semanticsLabel: 'pending',
            tone: DeckToolButtonTone.outlined,
            pending: true,
            onPress: () {},
            child: const Text('pending'),
          ),
          deckToolButton(
            height: 48,
            semanticsLabel: 'outlined',
            tone: DeckToolButtonTone.outlined,
            onPress: () {},
            child: const Text('outlined'),
          ),
          deckToolButton(
            height: 48,
            semanticsLabel: 'disabled',
            child: const Text('disabled'),
          ),
        ],
      ),
    );

    BoxDecoration deco(String key) {
      return (tester
              .widget<DecoratedBox>(
                find
                    .descendant(
                      of: control(key),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              )
              .decoration
          as BoxDecoration);
    }

    expect(deco('idle').color, theme.colors.secondary);
    expect((deco('idle').border! as Border).top.color, theme.colors.border);
    expect(deco('selected').color, theme.colors.primaryTint);
    expect(deco('selected').border, isNull);
    expect(deco('pending').color, theme.colors.secondary);
    expect(deco('outlined').color, const Color(0x00000000));
    expect((deco('outlined').border! as Border).top.color, theme.colors.border);
    expect(tester.widget<MTappable>(control('disabled')).onPress, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deckToolButton calls its callback and wraps its tooltip', (
    tester,
  ) async {
    var presses = 0;
    await pumpWidget(
      tester,
      deckToolButton(
        height: 48,
        semanticsLabel: 'Toggle loop',
        tip: 'Loop tooltip',
        onPress: () => presses++,
        child: const Text('Loop'),
      ),
    );
    await tester.tap(control('Toggle loop'));
    await tester.pumpAndSettle();
    expect(presses, 1);
  });

  testWidgets('grid shared controls have 56 px end and labelled centre', (
    tester,
  ) async {
    await pumpWidget(
      tester,
      Row(
        children: [
          deckToolGlyphButton(
            icon: LucideIcons.minus,
            tip: 'Decrease BPM',
            semanticsLabel: 'Decrease BPM',
            width: 56,
            height: 48,
            onPress: () {},
          ),
          Expanded(
            child: deckToolTextButton(
              label: 'Set downbeat',
              semanticsLabel: 'Set downbeat at playhead',
              height: 48,
              onPress: () {},
            ),
          ),
        ],
      ),
    );
    expect(tester.getSize(control('Decrease BPM')), const Size(56, 48));
    expect(find.text('Set downbeat'), findsOneWidget);
    expect(tester.getSize(control('Set downbeat at playhead')).height, 48);
  });

  group('DeckToolScrollArea', () {
    Future<void> pumpArea(
      WidgetTester tester, {
      required double height,
      required Widget child,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: height,
              child: DeckToolScrollArea(
                center: true,
                scrollKey: const ValueKey('x'),
                child: child,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('centres its child and keeps the caller scroll key', (
      tester,
    ) async {
      await pumpArea(
        tester,
        height: 120,
        child: const SizedBox(key: ValueKey('child'), height: 50),
      );

      expect(find.byKey(const ValueKey('x')), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const ValueKey('child'))).top,
        closeTo(35, 0.5),
        reason: 'a 50 px child in a 120 px area centres with 35 px above it',
      );
    });

    testWidgets('shows a scrollbar when the child overflows', (tester) async {
      await pumpArea(
        tester,
        height: 40,
        child: const SizedBox(key: ValueKey('child'), height: 50),
      );

      expect(find.byType(RawScrollbar), findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DeckToolScrollArea),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
    });
  });
}
