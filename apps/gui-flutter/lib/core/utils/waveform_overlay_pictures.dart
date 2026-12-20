import 'dart:ui';

import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_geometry.dart';

const _beatGridBar = Color.fromRGBO(150, 155, 165, 0.42);
const _beatGridBeat = Color.fromRGBO(150, 155, 165, 0.26);
// Grid editing keeps the same geometry but paints the active deck's marks in
// its accent, with the bars still clearly heavier than the beat ticks.
const _beatGridEditBarAlpha = 0.9;
const _beatGridEditBeatAlpha = 0.38;
// Phase arrows sit on top of the bar lines, so they get more weight than the
// grid itself without becoming chrome.
const _phaseArrow = Color.fromRGBO(190, 195, 205, 0.9);
const _pendingLoopIn = Color.fromRGBO(251, 191, 36, 0.95);

/// Paints beat lines and one phase arrow per bar directly onto [canvas].
///
/// Shared by the recorded strip picture and the lane-wide grid, so both layers
/// use the same weights and arrow geometry.
void paintBeatGrid(
  Canvas canvas, {
  required List<BeatMark> marks,
  required Size size,
  List<double> phaseArrows = const [],
  Color? editAccent,
}) {
  final accent = editAccent;
  final bar = Paint()
    ..color = accent == null
        ? _beatGridBar
        : accent.withValues(alpha: _beatGridEditBarAlpha)
    ..isAntiAlias = false;
  final beat = Paint()
    ..color = accent == null
        ? _beatGridBeat
        : accent.withValues(alpha: _beatGridEditBeatAlpha)
    ..isAntiAlias = false;
  // On Impeller 1-px strokes under fractional transforms become MSAA
  // coverage-split; filled rects stay crisp once the beat-grid painter snaps
  // this picture to physical pixels.
  for (final mark in marks) {
    final x = mark.x.roundToDouble();
    canvas.drawRect(
      Rect.fromLTWH(x, 0, 1, size.height),
      mark.isBar ? bar : beat,
    );
  }
  final arrow = Paint()..color = _phaseArrow;
  for (final x in phaseArrows) {
    final arrowX = x.roundToDouble();
    // The stored downbeat phase can differ from the even beat grid, so the
    // arrow carries its own bar line instead of trusting one to be there.
    canvas.drawRect(Rect.fromLTWH(arrowX, 0, 1, size.height), bar);
    _paintPhaseArrow(canvas, x: arrowX, height: size.height, paint: arrow);
  }
}

/// Records [paintBeatGrid] for overlays that replay a static strip window.
Picture recordBeatGridPicture({
  required List<BeatMark> marks,
  required Size size,
  List<double> phaseArrows = const [],
  Color? editAccent,
}) {
  final recorder = PictureRecorder();
  paintBeatGrid(
    Canvas(recorder),
    marks: marks,
    phaseArrows: phaseArrows,
    size: size,
    editAccent: editAccent,
  );
  return recorder.endRecording();
}

/// Down (top edge) and up (bottom edge) triangles marking a phase point.
void _paintPhaseArrow(
  Canvas canvas, {
  required double x,
  required double height,
  required Paint paint,
}) {
  const halfWidth = 5.0;
  const tip = 8.0;
  canvas.drawPath(
    Path()
      ..moveTo(x - halfWidth, 0)
      ..lineTo(x + halfWidth, 0)
      ..lineTo(x, tip)
      ..close(),
    paint,
  );
  canvas.drawPath(
    Path()
      ..moveTo(x - halfWidth, height)
      ..lineTo(x + halfWidth, height)
      ..lineTo(x, height - tip)
      ..close(),
    paint,
  );
}

/// Vertical amber marker for a pending Loop In (no active region yet).
Picture? recordPendingLoopInPicture({
  required int? pendingInMs,
  required int originMs,
  required int spanMs,
  required Size size,
}) {
  if (pendingInMs == null || spanMs <= 0) {
    return null;
  }
  final x = msToX(
    ms: pendingInMs,
    originMs: originMs,
    spanMs: spanMs,
    width: size.width,
  );
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  final line = Paint()
    ..color = _pendingLoopIn
    ..strokeWidth = 2
    ..isAntiAlias = false;
  canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
  final flag = Paint()..color = _pendingLoopIn;
  canvas.drawPath(
    Path()
      ..moveTo(x, 0)
      ..lineTo(x + 8, 0)
      ..lineTo(x, 8)
      ..close(),
    flag,
  );
  return recorder.endRecording();
}
