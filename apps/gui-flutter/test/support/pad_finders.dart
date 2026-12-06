import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_grid.dart';

/// The pad grid's vertical scrollable, for tests that drive its rows.
///
/// Pass [of] to scope the lookup to a mode widget; it defaults to [PadGrid].
ScrollableState gridScrollable(WidgetTester tester, {Finder? of}) {
  return tester.state<ScrollableState>(
    find
        .descendant(
          of: of ?? find.byType(PadGrid),
          matching: find.byType(Scrollable),
        )
        .first,
  );
}

/// The pad's chrome decoration (the outer [DecoratedBox] inside [pad]).
BoxDecoration padDecorationOf(WidgetTester tester, Finder pad) {
  return tester
          .widget<DecoratedBox>(
            find.descendant(of: pad, matching: find.byType(DecoratedBox)).first,
          )
          .decoration
      as BoxDecoration;
}

/// Parks a mouse pointer outside every pad, so a test can move it onto the pad
/// it means to hover. The pointer is removed when the test ends.
///
/// The default sits outside the widget tree entirely: any in-bounds point can
/// land on a pad in a small fixture.
Future<TestGesture> attachMousePointer(
  WidgetTester tester, {
  Offset at = const Offset(-1, -1),
}) async {
  final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(pointer.removePointer);
  await pointer.addPointer(location: at);
  return pointer;
}
