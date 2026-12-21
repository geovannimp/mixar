import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/mixer/waveform/scrolling_lane.dart';

const _originFrame = (origin: Offset.zero, xAxis: Offset(1, 0));

Future<void> _pumpFrame(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
}

BeatGridFrameNotifier _createNotifier(
  ({Offset origin, Offset xAxis}) Function() frame, {
  bool addDisposeTearDown = true,
}) {
  final notifier = BeatGridFrameNotifier(frame);
  if (addDisposeTearDown) {
    addTearDown(notifier.dispose);
  }
  return notifier;
}

({int Function() notifications, VoidCallback listener}) _addCounter(
  BeatGridFrameNotifier notifier,
) {
  var count = 0;
  void listener() => count++;
  notifier.addListener(listener);
  return (notifications: () => count, listener: listener);
}

void main() {
  testWidgets('BeatGridFrameNotifier checks on metrics only when armed '
      'and does not self re-arm', (tester) async {
    var frame = _originFrame;
    final notifier = _createNotifier(() => frame);
    final counter = _addCounter(notifier);

    await _pumpFrame(tester);
    expect(counter.notifications(), 0);

    frame = (origin: const Offset(1, 0), xAxis: const Offset(1, 0));
    await _pumpFrame(tester);
    expect(counter.notifications(), 0);

    tester.binding.handleMetricsChanged();
    await _pumpFrame(tester);
    expect(counter.notifications(), 1);

    frame = (origin: const Offset(2, 0), xAxis: const Offset(1, 0));
    await _pumpFrame(tester);
    expect(counter.notifications(), 1);

    notifier.scheduleCheck();
    await _pumpFrame(tester);
    expect(counter.notifications(), 2);
  });

  testWidgets(
    'BeatGridFrameNotifier releases observer when last listener leaves '
    'and can reattach',
    (tester) async {
      var frame = _originFrame;
      final notifier = _createNotifier(() => frame);
      final counter = _addCounter(notifier);
      await _pumpFrame(tester);
      expect(counter.notifications(), 0);

      frame = (origin: const Offset(1, 0), xAxis: const Offset(1, 0));
      notifier.removeListener(counter.listener);
      tester.binding.handleMetricsChanged();
      await _pumpFrame(tester);
      expect(counter.notifications(), 0);

      notifier.addListener(counter.listener);
      await _pumpFrame(tester);
      expect(counter.notifications(), 1);
    },
  );

  testWidgets('BeatGridFrameNotifier dispose removes observer safely', (
    tester,
  ) async {
    var frame = _originFrame;
    final notifier = _createNotifier(() => frame, addDisposeTearDown: false);
    final counter = _addCounter(notifier);
    await _pumpFrame(tester);
    expect(counter.notifications(), 0);

    frame = (origin: const Offset(1, 0), xAxis: const Offset(1, 0));
    notifier.dispose();
    tester.binding.handleMetricsChanged();
    await _pumpFrame(tester);
    expect(counter.notifications(), 0);
  });
}
