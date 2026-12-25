import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

enum LevelMeterMode { mono, stereo }

enum LevelMeterOrientation { vertical, horizontal }

@immutable
class DeckLevels {
  const new({
    required this.peakL,
    required this.peakR,
    required this.peakHoldL,
    required this.peakHoldR,
  });

  final double peakL;
  final double peakR;
  final double peakHoldL;
  final double peakHoldR;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeckLevels &&
          peakL == other.peakL &&
          peakR == other.peakR &&
          peakHoldL == other.peakHoldL &&
          peakHoldR == other.peakHoldR;

  @override
  int get hashCode => Object.hash(peakL, peakR, peakHoldL, peakHoldR);
}

const zeroDeckLevels = DeckLevels(
  peakL: 0,
  peakR: 0,
  peakHoldL: 0,
  peakHoldR: 0,
);

const kLevelMeterSegments = MixerPaneMetrics.meterSegments;
const kLevelMeterYellowFrom = 8;
const kLevelMeterRedFrom = 10;
const kLevelMeterSegmentGap = MixerPaneMetrics.meterSegmentGap;
const kLevelMeterSegmentHeight = MixerPaneMetrics.meterSegmentHeight;
const kLevelMeterHeight = MixerPaneMetrics.meterHeight;

bool segmentOn(double level, int indexFromBottom) {
  final threshold = (indexFromBottom + 1) / kLevelMeterSegments;
  return level >= threshold - 1e-6;
}

/// Bottom segment covers [1/SEGMENTS, 2/SEGMENTS). Tiny residual hold must not light.
int? holdSegment(double hold) {
  if (hold < 1 / kLevelMeterSegments - 1e-6) return null;
  return math.min(
    kLevelMeterSegments - 1,
    (hold * kLevelMeterSegments).ceil() - 1,
  );
}

// Lit bands: teal/amber/red; idle uses Mixar muted (readable on MCard).
final Color _green = const Color(0xff14b8a6)
    .withValues(alpha: 0.45); // teal-500/45
final Color _amber = const Color(0xfffbbf24)
    .withValues(alpha: 0.45); // amber-400/45
final Color _red = const Color(0xffef4444)
    .withValues(alpha: 0.50); // red-500/50

// Static paints keep the 30 Hz meter path allocation-free for lit segments.
final Paint _greenPaint = Paint()..color = _green;
final Paint _amberPaint = Paint()..color = _amber;
final Paint _redPaint = Paint()..color = _red;

Paint _segmentPaint(Paint off, int fromBottom, {required bool lit}) {
  if (!lit) return off;
  if (fromBottom >= kLevelMeterRedFrom) return _redPaint;
  if (fromBottom >= kLevelMeterYellowFrom) return _amberPaint;
  return _greenPaint;
}

/// LED ladder matching Tauri `LevelMeter` / `Ladder`.
class LevelMeter extends StatelessWidget {
  const new({
    required this.levels,
    required this.mode,
    this.orientation = LevelMeterOrientation.vertical,
    super.key,
  });

  final DeckLevels levels;
  final LevelMeterMode mode;
  final LevelMeterOrientation orientation;

  @override
  Widget build(BuildContext context) {
    switch (mode) {
      case LevelMeterMode.mono:
        final peak = math.max(levels.peakL, levels.peakR);
        final hold = math.max(levels.peakHoldL, levels.peakHoldR);
        return _Ladder(peak: peak, hold: hold, orientation: orientation);
      case LevelMeterMode.stereo:
        final left = _Ladder(
          peak: levels.peakL,
          hold: levels.peakHoldL,
          orientation: orientation,
        );
        final right = _Ladder(
          peak: levels.peakR,
          hold: levels.peakHoldR,
          orientation: orientation,
        );
        if (orientation == LevelMeterOrientation.horizontal) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              const SizedBox(height: kLevelMeterSegmentGap),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: left),
            const SizedBox(width: kLevelMeterSegmentGap),
            Expanded(child: right),
          ],
        );
    }
  }
}

class _Ladder extends StatelessWidget {
  const new({
    required this.peak,
    required this.hold,
    required this.orientation,
  });

  final double peak;
  final double hold;
  final LevelMeterOrientation orientation;

  @override
  Widget build(BuildContext context) {
    final painter = _LevelLadderPainter(
      peak: peak,
      hold: hold,
      orientation: orientation,
      offColor: context.theme.colors.muted,
    );
    if (orientation == LevelMeterOrientation.horizontal) {
      // Quiet (0) at left → loud/red at right.
      return SizedBox(
        height: 6,
        width: double.infinity,
        child: CustomPaint(painter: painter),
      );
    }
    return SizedBox.expand(child: CustomPaint(painter: painter));
  }
}

class _LevelLadderPainter extends CustomPainter {
  const new({
    required this.peak,
    required this.hold,
    required this.orientation,
    required this.offColor,
  });

  final double peak;
  final double hold;
  final LevelMeterOrientation orientation;
  final Color offColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }
    final horizontal = orientation == LevelMeterOrientation.horizontal;
    const totalGap = kLevelMeterSegmentGap * (kLevelMeterSegments - 1);
    final span = horizontal ? size.width : size.height;
    final extent = horizontal
        ? (span - totalGap) / kLevelMeterSegments
        : kLevelMeterSegmentHeight;
    if (extent <= 0) {
      return;
    }
    final holdIdx = holdSegment(hold);
    final offPaint = Paint()..color = offColor;
    for (var fromBottom = 0; fromBottom < kLevelMeterSegments; fromBottom++) {
      final lit = segmentOn(peak, fromBottom) || holdIdx == fromBottom;
      final paint = _segmentPaint(offPaint, fromBottom, lit: lit);
      final Rect rect;
      if (horizontal) {
        final left = fromBottom * (extent + kLevelMeterSegmentGap);
        rect = Rect.fromLTWH(left, 0, extent, size.height);
      } else {
        // Fixed 5px rungs, bottom aligned, one every 6px.
        final top =
            size.height -
            (fromBottom + 1) * kLevelMeterSegmentHeight -
            fromBottom * kLevelMeterSegmentGap;
        rect = Rect.fromLTWH(0, top, size.width, kLevelMeterSegmentHeight);
      }
      final radius = math.min<double>(1, math.min(rect.width, rect.height) / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LevelLadderPainter oldDelegate) =>
      peak != oldDelegate.peak ||
      hold != oldDelegate.hold ||
      orientation != oldDelegate.orientation ||
      offColor != oldDelegate.offColor;
}
