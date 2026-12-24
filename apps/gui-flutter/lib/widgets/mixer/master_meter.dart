import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';

/// Watches the 30 Hz master meter and paints the horizontal stereo ladder.
///
/// Shared by the Levels button and the Levels panel, so both read the same
/// provider without rebuilding their surrounding chrome.
class MasterMeter extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final levels = ref.watch(masterLevelsProvider);
    return LevelMeter(
      levels: levels,
      mode: LevelMeterMode.stereo,
      orientation: LevelMeterOrientation.horizontal,
    );
  }
}
