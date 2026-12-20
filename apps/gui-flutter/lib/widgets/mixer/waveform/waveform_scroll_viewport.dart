import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/waveform_layout.dart';

/// Slides a wide waveform strip behind a fixed, centred playhead.
///
/// The strip used to be repositioned with a `Positioned` rebuilt on every
/// display tick, which dirtied its parent's layout each time. The same geometry
/// is applied here by a [Flow] delegate during paint: a tick only marks the
/// viewport for repaint, so neither the strip's widget tree nor its layout is
/// touched while it moves.
///
/// [Flow] keeps the transform it painted each child with, so hit tests are
/// inverted through it and pointer positions still land on the translated
/// strip.
class WaveformScrollViewport extends StatelessWidget {
  const new({
    required this.playhead,
    required this.displayMs,
    required this.originMs,
    required this.pxPerMs,
    required this.stripSize,
    required this.child,
    super.key,
  });

  /// Ticks that move the strip. Painting listens to it; nothing rebuilds.
  final Listenable playhead;

  /// Signed source position that belongs under the playhead, read at paint.
  final double Function() displayMs;

  /// Source time of the strip's first painted pixel.
  final int originMs;

  /// Horizontal density of the strip.
  final double pxPerMs;

  /// Size the strip lays out at; it may be wider than the viewport.
  final Size stripSize;

  /// The strip, painted under the playhead.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final devicePixelRatio =
        MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1;
    return Flow(
      // The lane's ClipRect owns clipping. The strip paints a beat grid that
      // starts before its audio window and reaches past its far edge; clipping
      // here would cut it at the strip instead of the lane.
      clipBehavior: Clip.none,
      delegate: _WaveformScrollDelegate(
        playhead: playhead,
        displayMs: displayMs,
        originMs: originMs,
        pxPerMs: pxPerMs,
        stripSize: stripSize,
        devicePixelRatio: devicePixelRatio,
      ),
      children: [child],
    );
  }
}

class _WaveformScrollDelegate extends FlowDelegate {
  new({
    required this.playhead,
    required this.displayMs,
    required this.originMs,
    required this.pxPerMs,
    required this.stripSize,
    required this.devicePixelRatio,
  }) : super(repaint: playhead);

  final Listenable playhead;
  final double Function() displayMs;
  final int originMs;
  final double pxPerMs;
  final Size stripSize;
  final double devicePixelRatio;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(stripSize);

  @override
  void paintChildren(FlowPaintingContext context) {
    final target = stripTranslateX(
      positionMs: displayMs(),
      originMs: originMs,
      viewportWidth: context.size.width,
      pxPerMs: pxPerMs,
    );
    // Snap to physical device pixels so the waveform's pixel-footprint max
    // pooling and 1-px marker lines stay on a fixed raster grid. Fractional
    // translation made every pooled column change source texels each frame and
    // made Impeller split 1-px grid strokes across two pixels.
    final x =
        (target * devicePixelRatio).roundToDouble() / devicePixelRatio;
    context.paintChild(0, transform: Matrix4.translationValues(x, 0, 0));
  }

  @override
  bool shouldRelayout(covariant _WaveformScrollDelegate oldDelegate) =>
      stripSize != oldDelegate.stripSize;

  @override
  bool shouldRepaint(covariant _WaveformScrollDelegate oldDelegate) =>
      playhead != oldDelegate.playhead ||
      displayMs != oldDelegate.displayMs ||
      originMs != oldDelegate.originMs ||
      pxPerMs != oldDelegate.pxPerMs ||
      stripSize != oldDelegate.stripSize ||
      devicePixelRatio != oldDelegate.devicePixelRatio;
}
