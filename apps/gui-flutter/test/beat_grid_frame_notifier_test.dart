import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/mixer/waveform/scrolling_lane.dart';

Future<void> _pumpFrame(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
}

void main() {
  testWidgets('BeatGridFrameNotifier checks on metrics only when armed '
      'and does not self re-arm', (tester) async {
    var frame = (origin: Offset.zero, xAxis: const Offset(1, 0));
    final notifier = BeatGridFrameNotifier(() => frame);
    addTearDown(notifier.dispose);
    var notifications = 0;
    notifier.addListener(() => notifications++);

    await _pumpFrame(tester);
    expect(notifications, 0);

    frame = (origin: const Offset(1, 0), xAxis: const Offset(1, 0));
    await _pumpFrame(tester);
    expect(notifications, 0);

    tester.binding.handleMetricsChanged();
    await _pumpFrame(tester);
    expect(notifications, 1);

    frame = (origin: const Offset(2, 0), xAxis: const Offset(1, 0));
    await _pumpFrame(tester);
    expect(notifications, 1);

    notifier.scheduleCheck();
    await _pumpFrame(tester);
    expect(notifications, 2);
  });

  testWidgets(
    'BeatGridFrameNotifier releases observer when last listener leaves '
    'and can reattach',
    (tester) async {
      var frame = (origin: Offset.zero, xAxis: const Offset(1, 0));
      final notifier = BeatGridFrameNotifier(() => frame);
      addTearDown(notifier.dispose);
      var notifications = 0;
      void listener() => notifications++;
      notifier.addListener(listener);
      await _pumpFrame(tester);
      expect(notifications, 0);

      frame = (origin: const Offset(1, 0), xAxis: const Offset(1, 0));
      notifier.removeListener(listener);
      tester.binding.handleMetricsChanged();
      await _pumpFrame(tester);
      expect(notifications, 0);

      notifier.addListener(listener);
      await _pumpFrame(tester);
      expect(notifications, 1);
    },
  );

  testWidgets('BeatGridFrameNotifier dispose removes observer safely', (
    tester,
  ) async {
    var frame = (origin: Offset.zero, xAxis: const Offset(1, 0));
    final notifier = BeatGridFrameNotifier(() => frame);
    var notifications = 0;
    notifier.addListener(() => notifications++);
    await _pumpFrame(tester);
    expect(notifications, 0);

    frame = (origin: const Offset(1, 0), xAxis: const Offset(1, 0));
    notifier.dispose();
    tester.binding.handleMetricsChanged();
    await _pumpFrame(tester);
    expect(notifications, 0);
  });
}
