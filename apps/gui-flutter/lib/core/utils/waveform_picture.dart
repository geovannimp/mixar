import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/waveform_gain.dart';
import 'package:gui_flutter/core/utils/waveform_shader.dart';
import 'package:gui_flutter/core/utils/waveform_spectral_color.dart';

/// Paints one waveform quad from a cached peak texture.
///
/// The texture is the only per-track cache: gains, display mode and lane fill
/// are uniforms, so a deck's EQ can shape its bars without re-recording
/// anything.
class WaveformShaderPainter extends CustomPainter {
  new({
    required this.texture,
    required this.background,
    this.mode = WaveformDisplayMode.rgb,
    this.gain = 1,
    this.bandGain = flatWaveformBandGain,
    this.devicePixelWidth,
    this.devicePixelRatio = 1,
    this.devicePixelOrigin,
  });

  /// Bucket texture for exactly the pixels this painter covers.
  final WaveformPeaksTexture? texture;
  final Color background;
  final WaveformDisplayMode mode;

  /// Channel gain, 1.0 = unity.
  final double gain;

  /// Per-band EQ gain, 1.0 = flat.
  final WaveformBandGain bandGain;

  /// Physical pixel width of the quad after any ancestor scale (`FittedBox`)
  /// and the device pixel ratio. `null` means a 1:1 raster and falls back to
  /// `size.width`.
  final double? devicePixelWidth;

  /// Device pixel ratio used to convert [devicePixelOrigin] to physical pixels.
  final double devicePixelRatio;

  /// Global logical top-left of the painted quad, evaluated at paint time.
  ///
  /// A strip moved by a [Flow] delegate reports its current subpixel
  /// position here; null means the quad starts at the physical origin.
  final Offset Function()? devicePixelOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final shader = WaveformShader.shader;
    final peaks = texture;
    // A reload keeps the previous value visible until the new one lands, so a
    // painter can be handed a texture whose scheduled disposal already ran.
    // Sampling it would assert in debug and read a freed image in release.
    if (shader == null || peaks == null || peaks.disposed || peaks.count < 1) {
      return;
    }
    if (size.width <= 0 || size.height <= 0) {
      return;
    }
    shader.getUniformVec2('uSize').set(size.width, size.height);
    shader.getUniformFloat('uPeakCount').set(peaks.count.toDouble());
    final targetWidth = devicePixelWidth ?? size.width;
    final texelsPerPixel = peaks.count > 1
        ? (peaks.count - 1) / targetWidth
        : 0.0;
    shader.getUniformFloat('uTexelsPerPixel').set(texelsPerPixel);
    shader.getUniformFloat('uDevicePixelWidth').set(targetWidth);
    final origin = devicePixelOrigin?.call();
    final physicalLeft = (origin?.dx ?? 0.0) * devicePixelRatio;
    final phase = physicalLeft - physicalLeft.floorToDouble();
    shader.getUniformFloat('uDevicePixelPhase').set(phase);
    shader
        .getUniformFloat('uMode')
        .set(mode == WaveformDisplayMode.filtered ? 1.0 : 0.0);
    shader
        .getUniformVec4('uBackground')
        .set(background.r, background.g, background.b, 1);
    shader
        .getUniformVec4('uLowColor')
        .set(kLowColor.r, kLowColor.g, kLowColor.b, 1);
    shader
        .getUniformVec4('uMidColor')
        .set(kMidColor.r, kMidColor.g, kMidColor.b, 1);
    shader
        .getUniformVec4('uHighColor')
        .set(kHighColor.r, kHighColor.g, kHighColor.b, 1);
    shader.getUniformFloat('uGain').set(gain);
    shader
        .getUniformVec3('uBandGain')
        .set(bandGain.$1, bandGain.$2, bandGain.$3);
    // `low` is bilinear: one linear filter and no mipmap, so a picture wider
    // than the texture interpolates between neighbouring buckets instead of
    // picking one.
    shader.setImageSampler(0, peaks.image, filterQuality: FilterQuality.low);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..isAntiAlias = false
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(WaveformShaderPainter oldDelegate) =>
      !identical(texture, oldDelegate.texture) ||
      background != oldDelegate.background ||
      mode != oldDelegate.mode ||
      gain != oldDelegate.gain ||
      bandGain != oldDelegate.bandGain ||
      devicePixelWidth != oldDelegate.devicePixelWidth ||
      devicePixelRatio != oldDelegate.devicePixelRatio ||
      (devicePixelOrigin == null) != (oldDelegate.devicePixelOrigin == null);
}

/// Global logical origin and local +X axis of the render box behind [context].
///
/// The axis includes ancestor rotations (the vertical waveform lane rotates
/// the lane by three quarter turns), while translations applied to children by
/// a [Flow] delegate are not part of this render object's transform.
({Offset origin, Offset xAxis}) globalPaintFrame(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is RenderBox &&
      renderObject.attached &&
      renderObject.hasSize) {
    final origin = renderObject.localToGlobal(Offset.zero);
    return (
      origin: origin,
      xAxis: renderObject.localToGlobal(const Offset(1, 0)) - origin,
    );
  }
  return (origin: Offset.zero, xAxis: const Offset(1, 0));
}

/// Logical global top-left of the render object behind [context].
///
/// Painters evaluate this at paint time so a Flow-translated strip sees its
/// current subpixel position without rebuilding its widget tree.
Offset globalPaintOrigin(BuildContext context) =>
    globalPaintFrame(context).origin;
