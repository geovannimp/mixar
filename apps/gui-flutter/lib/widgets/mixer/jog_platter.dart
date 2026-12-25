import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/jog_ticks.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Test-only: read [_JogPlatterState.debugRotationDeg].
@visibleForTesting
double debugReadJogPlatterRotation(State state) {
  if (state is! _JogPlatterState) {
    throw StateError('expected JogPlatter state');
  }
  return state.debugRotationDeg;
}

/// Test-only: latch local-drag freeze without a private cast.
@visibleForTesting
void debugSetJogPlatterDragging(State state, {required bool dragging}) {
  if (state is! _JogPlatterState) {
    throw StateError('expected JogPlatter state');
  }
  state.debugSetDragging(dragging);
}

/// Test-only: read [_JogPlatterState.debugDragging].
@visibleForTesting
bool debugReadJogPlatterDragging(State state) {
  if (state is! _JogPlatterState) {
    throw StateError('expected JogPlatter state');
  }
  return state.debugDragging;
}

/// Cover diameter as a fraction of the platter diameter.
const double kJogCoverDiameterFraction = 0.78;

/// Ring geometry: 48 ticks, each 5° wide with a 2.5° gap, as thick as 10% of
/// the ring radius.
const int kJogTickCount = 48;
const double kJogTickSweepDeg = 5;
const double kJogTickGapDeg = 2.5;
const double kJogTickThicknessFraction = 0.10;

/// Tick ring outer edge, as a fraction of the plate radius.
const double kJogTickOuterFraction = 0.976;

/// Platter angles are tracked in degrees (matching the jog tick maths); the
/// painter and the turning cover both convert through here so they cannot
/// drift apart.
double _degreesToRadians(double degrees) => degrees * math.pi / 180;

class JogPlatter extends StatefulWidget {
  const new({
    required this.accent,
    required this.playing,
    required this.hasTrack,
    this.bpm,
    this.artwork,
    this.enabled = false,
    this.jogTouching = false,
    this.positionMs = 0,
    this.durationMs,
    this.speed = 1,
    this.onJogTouch,
    this.onJogTurn,
    super.key,
  });

  /// Retained for caller compatibility; the platter paints no deck colour.
  final DeckAccent accent;
  final bool playing;
  final double? bpm;
  final bool hasTrack;

  /// Cover art for the turning cover disc (the loaded track's artwork bytes).
  /// Null falls back to the plain disc.
  final Uint8List? artwork;
  final bool enabled;
  final bool jogTouching;
  final int positionMs;
  final int? durationMs;
  final double speed;
  final ValueChanged<bool>? onJogTouch;
  final ValueChanged<int>? onJogTurn;

  @override
  State<JogPlatter> createState() => _JogPlatterState();
}

class _JogPlatterState extends State<JogPlatter> {
  var _rotationDeg = 0.0;
  var _lastPositionMs = 0;
  var _trackerInitialized = false;
  var _dragging = false;
  double? _lastAngleDeg;

  @visibleForTesting
  double get debugRotationDeg => _rotationDeg;

  @visibleForTesting
  bool get debugDragging => _dragging;

  /// Test-only: latch local-drag freeze without synthesizing pointer events.
  @visibleForTesting
  void debugSetDragging(bool value) {
    if (!mounted) {
      return;
    }
    setState(() {
      _dragging = value;
      if (value) {
        _lastPositionMs = widget.positionMs;
      } else {
        _lastAngleDeg = null;
      }
    });
  }

  bool get _interactive => widget.enabled && widget.hasTrack;

  @override
  void initState() {
    super.initState();
    _syncRotationFromPlayhead();
  }

  void _releaseJogTouchAfterFrame() {
    final onJogTouch = widget.onJogTouch;
    if (onJogTouch == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => onJogTouch(false));
  }

  @override
  void didUpdateWidget(covariant JogPlatter oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasInteractive = oldWidget.enabled && oldWidget.hasTrack;
    if (wasInteractive && !_interactive && _dragging) {
      _dragging = false;
      _lastAngleDeg = null;
      _releaseJogTouchAfterFrame();
    }
    _syncRotationFromPlayhead();
  }

  void _syncRotationFromPlayhead() {
    if (!widget.hasTrack) {
      _trackerInitialized = false;
      _lastPositionMs = 0;
      _rotationDeg = 0;
      return;
    }
    // Visual spin uses the vinyl timebase (one rev ↔ one hardware/UI circle),
    // not the 4-bar phrase cycle — otherwise playback lags the platter.
    final revMs = vinylRevolutionMs();
    // Only freeze playhead sync during a local pointer drag. Hardware
    // `jogTouching` must still rotate the disc from positionMs (Mixxx-like).
    // Checked before init so a first update mid-drag cannot snap the disc.
    if (_dragging) {
      _trackerInitialized = true;
      _lastPositionMs = widget.positionMs;
      return;
    }
    if (!_trackerInitialized) {
      _trackerInitialized = true;
      _lastPositionMs = widget.positionMs;
      _rotationDeg = vinylRotationDeg(widget.positionMs);
      return;
    }
    final delta = widget.positionMs - _lastPositionMs;
    _lastPositionMs = widget.positionMs;
    final seekThreshold = math.max(200, revMs * 0.15);
    if (delta.abs() > seekThreshold) {
      _rotationDeg = vinylRotationDeg(widget.positionMs);
    } else {
      _rotationDeg += (delta / revMs) * 360;
    }
  }

  void _pointerDown(PointerDownEvent event, Size size) {
    if (!_interactive || event.buttons != 1) {
      return;
    }
    _dragging = true;
    _lastAngleDeg = pointerAngleDeg(
      event.localPosition.dx,
      event.localPosition.dy,
      size.width,
      size.height,
    );
    widget.onJogTouch?.call(true);
  }

  void _pointerMove(PointerMoveEvent event, Size size) {
    if (!_dragging || !_interactive) {
      return;
    }
    final angle = pointerAngleDeg(
      event.localPosition.dx,
      event.localPosition.dy,
      size.width,
      size.height,
    );
    final prev = _lastAngleDeg;
    _lastAngleDeg = angle;
    if (prev == null) {
      return;
    }
    var deltaDeg = angle - prev;
    if (deltaDeg > 180) {
      deltaDeg -= 360;
    } else if (deltaDeg < -180) {
      deltaDeg += 360;
    }
    setState(() => _rotationDeg += deltaDeg);
    final ticks = degreesToJogTicks(deltaDeg);
    if (ticks != 0) {
      widget.onJogTurn?.call(ticks);
    }
  }

  void _pointerUp() {
    if (!_dragging) {
      return;
    }
    _dragging = false;
    _lastAngleDeg = null;
    widget.onJogTouch?.call(false);
  }

  @override
  void dispose() {
    if (_dragging) {
      _dragging = false;
      _releaseJogTouchAfterFrame();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final light = theme.colors.brightness == Brightness.light;
    final restTick = light ? MixarZinc.s300 : MixarZinc.s700;
    final progress =
        widget.hasTrack && widget.durationMs != null && widget.durationMs! > 0
        ? (widget.positionMs / widget.durationMs!).clamp(0.0, 1.0)
        : 0.0;
    final touched = widget.jogTouching || _dragging;

    return Padding(
      padding: const .symmetric(vertical: 8),
      child: Semantics(
        label: 'Jog wheel',
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final coverSide = size.shortestSide * kJogCoverDiameterFraction;
              return MouseRegion(
                cursor: _interactive
                    ? (_dragging
                          ? SystemMouseCursors.grabbing
                          : SystemMouseCursors.grab)
                    : MouseCursor.defer,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _interactive
                      ? (e) => _pointerDown(e, size)
                      : null,
                  onPointerMove: _interactive
                      ? (e) => _pointerMove(e, size)
                      : null,
                  onPointerUp: _interactive ? (_) => _pointerUp() : null,
                  onPointerCancel: _interactive ? (_) => _pointerUp() : null,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          key: const ValueKey('jog-plate'),
                          painter: _JogPlatePainter(
                            plate: theme.colors.background,
                            outline: touched
                                ? theme.colors.foreground
                                : theme.colors.border,
                            outlineWidth: touched ? 2.0 : 1.0,
                            elapsed: theme.colors.foreground,
                            rest: restTick,
                            progress: progress,
                            hasTrack: widget.hasTrack,
                          ),
                        ),
                      ),
                      Center(
                        child: SizedBox.square(
                          key: const ValueKey('jog-cover'),
                          dimension: coverSide,
                          child: RepaintBoundary(
                            child: _JogCover(
                              artwork: widget.artwork,
                              rotationDeg: _rotationDeg,
                              fill: theme.colors.card,
                              border: theme.colors.border,
                            ),
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            key: const ValueKey('jog-marker-layer'),
                            painter: _JogMarkerPainter(
                              spindle: theme.colors.background,
                              marker: theme.colors.foreground,
                              markerOutline: theme.colors.background,
                              rotationDeg: _rotationDeg,
                              hasTrack: widget.hasTrack,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Draws the plate, its 48-tick progress ring and the outline.
///
/// The elapsed part of the ring is `foreground`; the remainder is
/// `MixarZinc.s700` in dark and `MixarZinc.s300` in light. While touched, the
/// outline is `foreground`. No deck colour is used anywhere on the jog.
class _JogPlatePainter extends CustomPainter {
  const new({
    required this.plate,
    required this.outline,
    required this.outlineWidth,
    required this.elapsed,
    required this.rest,
    required this.progress,
    required this.hasTrack,
  });

  final Color plate;
  final Color outline;
  final double outlineWidth;
  final Color elapsed;
  final Color rest;
  final double progress;
  final bool hasTrack;

  static const double _top = -math.pi / 2;

  // Impeller's OpenGL circle shader squares local distances at half precision.
  // Cap the local radius so those distances stay small as the wheel grows.
  static const double _maxLocalRadius = 100;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final discR = size.shortestSide / 2 - 1.5;
    if (discR <= 0) {
      return;
    }
    final scale = math.max<double>(1, discR / _maxLocalRadius);
    final radius = discR / scale;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale);

    // Plate.
    canvas.drawCircle(Offset.zero, radius, Paint()..color = plate);

    // 48 equal ticks: 5° each with a 2.5° gap, radial thickness 10% of the
    // tick ring's outer radius.
    final tickOuter = radius * kJogTickOuterFraction;
    final tickThickness = tickOuter * kJogTickThicknessFraction;
    final tickRadius = tickOuter - tickThickness / 2;
    final sweep = _degreesToRadians(kJogTickSweepDeg);
    final period = _degreesToRadians(kJogTickSweepDeg + kJogTickGapDeg);
    final tickRect = Rect.fromCircle(center: Offset.zero, radius: tickRadius);
    for (var i = 0; i < kJogTickCount; i++) {
      final isElapsed =
          hasTrack && progress > 0 && (i + 0.5) / kJogTickCount <= progress;
      canvas.drawArc(
        tickRect,
        _top + i * period,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = tickThickness
          ..strokeCap = StrokeCap.butt
          ..color = isElapsed ? elapsed : rest,
      );
    }

    // Plate outline; touched takes foreground.
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = outlineWidth / scale
        ..color = outline,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _JogPlatePainter old) =>
      old.plate != plate ||
      old.outline != outline ||
      old.outlineWidth != outlineWidth ||
      old.elapsed != elapsed ||
      old.rest != rest ||
      old.progress != progress ||
      old.hasTrack != hasTrack;
}

/// Draws the centre spindle and the turning foreground marker above the cover.
class _JogMarkerPainter extends CustomPainter {
  const new({
    required this.spindle,
    required this.marker,
    required this.markerOutline,
    required this.rotationDeg,
    required this.hasTrack,
  });

  final Color spindle;
  final Color marker;
  final Color markerOutline;
  final double rotationDeg;
  final bool hasTrack;

  static const double _maxLocalRadius = 100;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final discR = size.shortestSide / 2 - 1.5;
    if (discR <= 0) {
      return;
    }
    final scale = math.max<double>(1, discR / _maxLocalRadius);
    final radius = discR / scale;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale);

    // Small background spindle in the centre.
    canvas.drawCircle(Offset.zero, radius * 0.047, Paint()..color = spindle);

    // Foreground marker turning with the platter; its tip ends inside the
    // cover's edge (78% diameter) and starts clear of the spindle. An empty
    // deck keeps only the plain disc and spindle.
    if (hasTrack) {
      final markerWidth = radius * 0.0566;
      final inner = radius * 0.345;
      final outer = radius * 0.745;
      canvas
        ..save()
        ..rotate(_degreesToRadians(rotationDeg));
      canvas.drawLine(
        Offset(0, -inner),
        Offset(0, -outer),
        Paint()
          ..color = markerOutline
          ..strokeWidth = markerWidth + 2 / scale
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        Offset(0, -inner),
        Offset(0, -outer),
        Paint()
          ..color = marker
          ..strokeWidth = markerWidth
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _JogMarkerPainter old) =>
      old.spindle != spindle ||
      old.marker != marker ||
      old.markerOutline != markerOutline ||
      old.rotationDeg != rotationDeg ||
      old.hasTrack != hasTrack;
}

/// Turning cover disc: artwork clipped to a circle, or the plain disc.
class _JogCover extends StatelessWidget {
  const new({
    required this.artwork,
    required this.rotationDeg,
    required this.fill,
    required this.border,
  });

  final Uint8List? artwork;
  final double rotationDeg;
  final Color fill;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final bytes = artwork;
    final Widget disc;
    if (bytes == null || bytes.isEmpty) {
      disc = Transform.rotate(
        key: const ValueKey('jog-cover-rotation'),
        angle: _degreesToRadians(rotationDeg),
        child: _plainDisc(),
      );
    } else {
      disc = Transform.rotate(
        key: const ValueKey('jog-cover-rotation'),
        angle: _degreesToRadians(rotationDeg),
        child: ClipOval(
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            // A corrupt cover must not blank the centre: fall back to the same
            // plain disc the empty cover draws.
            errorBuilder: (context, error, stackTrace) => _plainDisc(),
          ),
        ),
      );
    }
    return disc;
  }

  Widget _plainDisc() {
    return DecoratedBox(
      key: const ValueKey('jog-cover-plain'),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: Border.all(color: border),
      ),
    );
  }
}
