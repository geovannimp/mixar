import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  group('deckToolLayoutFor', () {
    test('splits ultra, stacked and wide at the layout thresholds', () {
      expect(deckToolLayoutFor(103), DeckToolLayout.ultra);
      expect(deckToolLayoutFor(104), DeckToolLayout.stacked);
      expect(deckToolLayoutFor(199), DeckToolLayout.stacked);
      expect(deckToolLayoutFor(200), DeckToolLayout.wide);
    });
  });

  group('deck tool actions', () {
    Future<void> pumpAction(
      WidgetTester tester,
      Widget action, {
      double width = 200,
    }) async {
      final theme = MixarThemeData.dark();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              (ref) async => defaultAppSettings(),
            ),
          ],
          child: MaterialApp(
            theme: materialUiThemeFromMixar(theme),
            builder: mixarMaterialAppBuilder(theme),
            home: Scaffold(
              body: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: action,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('icon action is a 48 px square', (tester) async {
      await pumpAction(
        tester,
        deckToolIconAction(
          tip: 'Increase BPM',
          icon: LucideIcons.plus,
          onPress: () {},
        ),
      );
      expect(tester.getSize(find.byType(MixerButton)), const Size.square(48));
    });

    testWidgets('labelled action is 48 px high', (tester) async {
      await pumpAction(
        tester,
        deckToolLabelledAction(label: 'Set downbeat', onPress: () {}),
      );
      expect(tester.getSize(find.byType(MixerButton)).height, 48);
    });

    testWidgets('narrow labelled action fits without losing label width', (
      tester,
    ) async {
      await pumpAction(
        tester,
        deckToolLabelledAction(label: 'Set downbeat', onPress: () {}),
        width: 100,
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MixerButton)).width, 100);
      // The label gets the full width left by the two 2 px insets.
      expect(tester.getSize(find.text('Set downbeat')).width, 96);
    });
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
