import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';

void main() {
  group('deckToolLayoutFor', () {
    test('splits ultra, stacked and wide at the layout thresholds', () {
      expect(deckToolLayoutFor(103), DeckToolLayout.ultra);
      expect(deckToolLayoutFor(104), DeckToolLayout.stacked);
      expect(deckToolLayoutFor(199), DeckToolLayout.stacked);
      expect(deckToolLayoutFor(200), DeckToolLayout.wide);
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
