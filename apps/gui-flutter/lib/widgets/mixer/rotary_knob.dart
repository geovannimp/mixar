import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Matches Tauri `CONTROL_NORM_*` / EQ step mapping (`0.1 / 48`).
const kControlNormMin = 0.0;
const kControlNormMax = 1.0;
const kControlNormCenter = 0.5;
const double kControlNormStep = 0.1 / 48.0;

/// Strip fader/trim `0..1` → ±24 dB (Tauri `normToStripDb`).
const kEqMinDb = -24.0;
const kEqMaxDb = 24.0;

double normToStripDb(double norm) {
  final n = norm.clamp(kControlNormMin, kControlNormMax);
  return kEqMinDb + n * (kEqMaxDb - kEqMinDb);
}

/// Travel arc matches typical DJ pots: -135° … +135° (270° total).
const _angleMinDeg = -135.0;
const _angleSpanDeg = 270.0;
const double _angleMaxDeg = _angleMinDeg + _angleSpanDeg;

/// Pixels of vertical drag that span the full value range (Tauri parity).
const _dragPixelsPerRange = 72.0;

enum RotaryKnobSize { md, sm }

void _requireValidRange(double min, double max) {
  if (!(min.isFinite && max.isFinite && min < max)) {
    throw ArgumentError.value(
      (min: min, max: max),
      'min/max',
      'expected finite min < max',
    );
  }
}

double valueToAngle(double value, double min, double max) {
  _requireValidRange(min, max);
  final t = (value - min) / (max - min);
  return t * _angleSpanDeg + _angleMinDeg;
}

({double from, double to}) valueFillAngles(
  double value,
  double min,
  double max, {
  double? center,
}) {
  final valueAngle = valueToAngle(value, min, max);
  final detent = center ?? (min < 0 && max > 0 ? 0.0 : null);
  if (detent == null) {
    return (from: _angleMinDeg, to: valueAngle);
  }
  final zeroAngle = valueToAngle(detent, min, max);
  if (valueAngle >= zeroAngle) {
    return (from: zeroAngle, to: valueAngle);
  }
  return (from: valueAngle, to: zeroAngle);
}

double snapToStep(double value, double step, {double origin = 0.0}) {
  if (step <= 0) {
    return value;
  }
  final snapped = origin + ((value - origin) / step).round() * step;
  return snapped == 0 ? 0.0 : snapped;
}

double valueFromVerticalDrag({
  required double startValue,
  required double startY,
  required double clientY,
  required double min,
  required double max,
  required double step,
}) {
  _requireValidRange(min, max);
  final range = max - min;
  final deltaY = startY - clientY;
  final raw = startValue + (deltaY / _dragPixelsPerRange) * range;
  final snapped = snapToStep(raw, step, origin: min);
  return snapped.clamp(min, max);
}

/// DJ-style rotary control: 270° travel arc, vertical drag, center detent fill.
class RotaryKnob extends StatefulWidget {
  new({
    required this.label,
    required this.value,
    required this.onValueChange,
    this.min = kControlNormMin,
    this.max = kControlNormMax,
    this.step = kControlNormStep,
    this.center,
    this.defaultValue,
    this.disabled = false,
    this.size = RotaryKnobSize.md,
    this.accentColor,
    this.ringColor,
    super.key,
  }) {
    _requireValidRange(min, max);
  }

  final String label;
  final double value;
  final ValueChanged<double> onValueChange;
  final double min;
  final double max;
  final double step;
  final double? center;

  /// Value a double click/tap on the dial returns to. Defaults to [center],
  /// then the midpoint of [min] and [max].
  final double? defaultValue;

  final bool disabled;
  final RotaryKnobSize size;
  final Color? accentColor;
  final Color? ringColor;

  @override
  State<RotaryKnob> createState() => _RotaryKnobState();
}

class _RotaryKnobState extends State<RotaryKnob> {
  double? _startY;
  double? _startValue;

  double get _resetValue {
    final target =
        widget.defaultValue ?? widget.center ?? (widget.min + widget.max) / 2;
    final snapped = snapToStep(
      target.clamp(widget.min, widget.max),
      widget.step,
      origin: widget.min,
    );
    return snapped.clamp(widget.min, widget.max);
  }

  void _reset() {
    if (!widget.disabled) {
      widget.onValueChange(_resetValue);
    }
  }

  double get _dialExtent =>
      widget.size == RotaryKnobSize.sm ? 24.0 : MixerPaneMetrics.knobDialSize;

  double get _labelHeight => widget.size == RotaryKnobSize.sm
      ? 10.0
      : MixerPaneMetrics.knobLabelHeight;

  double get _labelGap =>
      widget.size == RotaryKnobSize.sm ? 2.0 : MixerPaneMetrics.knobLabelGap;

  double get _totalHeight =>
      widget.size == RotaryKnobSize.sm ? 36.0 : MixerPaneMetrics.knobHeight;

  double get _strokeWidth => widget.size == RotaryKnobSize.sm ? 2.4 : 3.6;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final snapped = snapToStep(widget.value, widget.step, origin: widget.min);
    final angle = valueToAngle(snapped, widget.min, widget.max);
    final fill = valueFillAngles(
      snapped,
      widget.min,
      widget.max,
      center: widget.center,
    );
    final pointerColor = widget.accentColor ?? theme.colors.foreground;
    final ringColor = widget.ringColor ?? theme.colors.primaryDim;
    final opacity = widget.disabled ? 0.45 : 1.0;

    return Opacity(
      opacity: opacity,
      child: SizedBox(
        width: _dialExtent,
        height: _totalHeight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: _labelHeight,
              width: _dialExtent,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label.toUpperCase(),
                    key: const ValueKey('rotary-knob-label'),
                    maxLines: 1,
                    style: theme.typography.body.xs.copyWith(
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.17,
                      fontSize: widget.size == RotaryKnobSize.sm
                          ? 8
                          : MixerPaneMetrics.knobLabelFontSize,
                      color: theme.colors.mutedForeground,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: _labelGap),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onDoubleTap: widget.disabled ? null : _reset,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: widget.disabled
                    ? null
                    : (event) {
                        _startY = event.position.dy;
                        _startValue = widget.value;
                      },
                onPointerMove: widget.disabled
                    ? null
                    : (event) {
                        final startY = _startY;
                        final startValue = _startValue;
                        if (startY == null || startValue == null) {
                          return;
                        }
                        widget.onValueChange(
                          valueFromVerticalDrag(
                            startValue: startValue,
                            startY: startY,
                            clientY: event.position.dy,
                            min: widget.min,
                            max: widget.max,
                            step: widget.step,
                          ),
                        );
                      },
                onPointerUp: (_) {
                  _startY = null;
                  _startValue = null;
                },
                onPointerCancel: (_) {
                  _startY = null;
                  _startValue = null;
                },
                child: SizedBox(
                  key: const ValueKey('rotary-knob-dial'),
                  width: _dialExtent,
                  height: _dialExtent,
                  child: CustomPaint(
                    painter: _RotaryKnobPainter(
                      fillFromDeg: fill.from,
                      fillToDeg: fill.to,
                      angleDeg: angle,
                      strokeWidth: _strokeWidth,
                      trackColor: theme.colors.background,
                      fillColor: ringColor,
                      faceColor: theme.rotaryFace,
                      tickColor: pointerColor,
                      size: widget.size,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RotaryKnobPainter extends CustomPainter {
  new({
    required this.fillFromDeg,
    required this.fillToDeg,
    required this.angleDeg,
    required this.strokeWidth,
    required this.trackColor,
    required this.fillColor,
    required this.faceColor,
    required this.tickColor,
    required this.size,
  });

  final double fillFromDeg;
  final double fillToDeg;
  final double angleDeg;
  final double strokeWidth;
  final Color trackColor;
  final Color fillColor;
  final Color faceColor;
  final Color tickColor;
  final RotaryKnobSize size;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final scale = side / 100;
    canvas.save();
    canvas.scale(scale);

    final stroke = strokeWidth / scale;
    final radius = 50 - stroke / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = .stroke
      ..strokeWidth = stroke
      ..strokeCap = .butt
      ..isAntiAlias = true;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = .stroke
      ..strokeWidth = stroke
      ..strokeCap = .butt
      ..isAntiAlias = true;

    final track = _clockwiseArcPath(_angleMinDeg, _angleMaxDeg, radius);
    if (track != null) {
      canvas.drawPath(track, trackPaint);
    }
    final valuePath = _clockwiseArcPath(fillFromDeg, fillToDeg, radius);
    if (valuePath != null) {
      canvas.drawPath(valuePath, fillPaint);
    }

    final faceInset = this.size == RotaryKnobSize.sm ? 12.5 : 13.64;
    final faceRadius = 50 - faceInset;
    canvas.drawCircle(
      const Offset(50, 50),
      faceRadius,
      Paint()
        ..color = faceColor
        ..style = .fill
        ..isAntiAlias = true,
    );

    canvas.save();
    canvas.translate(50, 50);
    canvas.rotate(angleDeg * math.pi / 180);
    final tickH = this.size == RotaryKnobSize.sm
        ? faceRadius * 0.64
        : faceRadius * 0.68;
    final tickW = this.size == RotaryKnobSize.sm ? 1.8 : 4.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(0, -tickH / 2),
          width: tickW,
          height: tickH,
        ),
        const Radius.circular(1),
      ),
      Paint()
        ..color = tickColor
        ..style = .fill
        ..isAntiAlias = true,
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RotaryKnobPainter oldDelegate) {
    return fillFromDeg != oldDelegate.fillFromDeg ||
        fillToDeg != oldDelegate.fillToDeg ||
        angleDeg != oldDelegate.angleDeg ||
        strokeWidth != oldDelegate.strokeWidth ||
        trackColor != oldDelegate.trackColor ||
        fillColor != oldDelegate.fillColor ||
        faceColor != oldDelegate.faceColor ||
        tickColor != oldDelegate.tickColor ||
        size != oldDelegate.size;
  }
}

/// CSS angle: 0° = up, clockwise → point in a 100×100 square.
Offset _polarToSvg(double angleDeg, double radius, [double center = 50]) {
  final rad = angleDeg * math.pi / 180;
  return Offset(
    center + radius * math.sin(rad),
    center - radius * math.cos(rad),
  );
}

Path? _clockwiseArcPath(double fromDeg, double toDeg, double radius) {
  final span = toDeg - fromDeg;
  if (span <= 0.05) {
    return null;
  }
  final start = _polarToSvg(fromDeg, radius);
  final end = _polarToSvg(toDeg, radius);
  final largeArc = span > 180;
  return Path()
    ..moveTo(start.dx, start.dy)
    ..arcToPoint(end, radius: Radius.circular(radius), largeArc: largeArc);
}
