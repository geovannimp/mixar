import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/models/waveform_peaks.dart';
import 'package:gui_flutter/core/utils/waveform_gain.dart';
import 'package:gui_flutter/core/utils/waveform_picture.dart';
import 'package:gui_flutter/core/utils/waveform_shader.dart';
import 'package:gui_flutter/core/utils/waveform_spectral_color.dart';

const _background = Color(0xFFF4F4F5);
const _bg = (0xF4, 0xF4, 0xF5);
const _low = (255, 72, 48);
const _mid = (118, 228, 88);
const _high = (72, 188, 255);

/// Rasterised picture bytes, addressable by pixel.
class _Raster {
  new(this._bytes, this.width);

  final Uint8List _bytes;
  final int width;

  (int, int, int, int) at(int x, int y) {
    final i = (y * width + x) * 4;
    return (_bytes[i], _bytes[i + 1], _bytes[i + 2], _bytes[i + 3]);
  }

  (int, int, int) rgb(int x, int y) {
    final (r, g, b, _) = at(x, y);
    return (r, g, b);
  }
}

/// Paints the shader into a picture the way the lane and overview do, then
/// rasters it. The texture the painter samples is owned by the call.
Future<_Raster> _paint({
  required List<SpectralPeak> peaks,
  required Size size,
  Color background = _background,
  WaveformDisplayMode mode = WaveformDisplayMode.rgb,
  double gain = 1,
  WaveformBandGain bandGain = flatWaveformBandGain,
}) async {
  final texture = peaks.isEmpty ? null : await encodeWaveformTexture(peaks);
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  WaveformShaderPainter(
    texture: texture,
    background: background,
    mode: mode,
    gain: gain,
    bandGain: bandGain,
  ).paint(canvas, size);
  final picture = recorder.endRecording();
  try {
    return await _rasterPicture(
      picture,
      width: size.width.toInt(),
      height: size.height.toInt(),
    );
  } finally {
    picture.dispose();
    texture?.dispose();
  }
}

/// Paints the shader at a subpixel translation and scale, rasterising into a
/// separate physical pixel grid. [offsetX] is applied outside [scaleX], so it
/// is a physical-pixel translation of the scaled quad.
Future<_Raster> _paintTransformed({
  required List<SpectralPeak> peaks,
  required Size size,
  required double offsetX,
  required double scaleX,
  required double devicePixelWidth,
  required Size raster,
  Color background = _background,
  WaveformDisplayMode mode = WaveformDisplayMode.rgb,
  double gain = 1,
  WaveformBandGain bandGain = flatWaveformBandGain,
  bool anchorToStrip = false,
}) async {
  final texture = peaks.isEmpty ? null : await encodeWaveformTexture(peaks);
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & raster)
    ..translate(offsetX, 0)
    ..scale(scaleX, 1);
  WaveformShaderPainter(
    texture: texture,
    background: background,
    mode: mode,
    gain: gain,
    bandGain: bandGain,
    devicePixelWidth: devicePixelWidth,
    devicePixelOrigin: anchorToStrip ? null : () => Offset(offsetX, 0),
  ).paint(canvas, size);
  final picture = recorder.endRecording();
  try {
    return await _rasterPicture(
      picture,
      width: raster.width.toInt(),
      height: raster.height.toInt(),
    );
  } finally {
    picture.dispose();
    texture?.dispose();
  }
}

const size100 = Size(4, 100);

Future<_Raster> _rasterPicture(
  Picture picture, {
  int width = 4,
  int height = 100,
}) async {
  final image = await picture.toImage(width, height);
  try {
    final data = await image.toByteData();
    return _Raster(data!.buffer.asUint8List(), width);
  } finally {
    image.dispose();
  }
}

Matcher _near(int r, int g, int b, {int tolerance = 0}) => predicate(
  (value) =>
      value is (int, int, int) &&
      (value.$1 - r).abs() <= tolerance &&
      (value.$2 - g).abs() <= tolerance &&
      (value.$3 - b).abs() <= tolerance,
  'colour within $tolerance of ($r, $g, $b)',
);

List<SpectralPeak> _singlePeak(int count, int index) => [
  for (var i = 0; i < count; i++)
    if (i == index)
      const SpectralPeak(low: 1, mid: 0, high: 0)
    else
      const SpectralPeak(low: 0, mid: 0, high: 0),
];

const _subpixelOffsets = [
  0.0,
  0.125,
  0.25,
  0.375,
  0.5,
  0.625,
  0.75,
  0.875,
];

bool _isNearLow((int, int, int) rgb, {int tolerance = 4}) =>
    (rgb.$1 - _low.$1).abs() <= tolerance &&
    (rgb.$2 - _low.$2).abs() <= tolerance &&
    (rgb.$3 - _low.$3).abs() <= tolerance;

/// Asserts exactly one column carries a full-height low bar: it matches the
/// low colour at the lane centre and reaches row 4, the bar's top row.
void _expectOneFullHeightLowColumn(_Raster raster, String reason) {
  final columns = [
    for (var x = 0; x < raster.width; x++)
      if (_isNearLow(raster.rgb(x, 50))) x,
  ];
  expect(
    columns,
    hasLength(1),
    reason: '$reason: expected exactly one full-height column, got $columns',
  );
  expect(
    raster.rgb(columns.single, 4),
    _near(_low.$1, _low.$2, _low.$3, tolerance: 4),
    reason: '$reason: the bar must reach row 4',
  );
}

/// Paints an isolated peak at [peakIndex] in the 64-bucket strip drawn into 16
/// physical pixels (so each pixel covers several texels) at each of [offsets]
/// translations, asserting exactly one full-height low column per offset.
Future<void> _expectSinglePeak64To16({
  required int peakIndex,
  required Iterable<double> offsets,
}) async {
  final peaks = _singlePeak(64, peakIndex);
  for (final offsetX in offsets) {
    final raster = await _paintTransformed(
      peaks: peaks,
      size: const Size(64, 100),
      offsetX: offsetX,
      scaleX: 16 / 64,
      devicePixelWidth: 16,
      raster: const Size(18, 100),
    );
    _expectOneFullHeightLowColumn(raster, 'texel $peakIndex offsetX $offsetX');
  }
}

/// Paints an isolated peak at [peakIndex] in the 4096-bucket strip drawn into
/// 2442 physical pixels at [offsetX], asserting exactly one full-height low
/// column.
Future<void> _expectSinglePeak4096To2442({
  required int peakIndex,
  required double offsetX,
}) async {
  final raster = await _paintTransformed(
    peaks: _singlePeak(4096, peakIndex),
    size: const Size(2442, 100),
    offsetX: offsetX,
    scaleX: 1,
    devicePixelWidth: 2442,
    raster: const Size(2444, 100),
  );
  _expectOneFullHeightLowColumn(raster, 'texel $peakIndex offsetX $offsetX');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(WaveformShader.load);

  test('empty peaks paint nothing but the opaque lane fill', () async {
    // L1 tiles are drawn over the L0 strip, so a lane fill that is not opaque
    // would let the coarse strip show through the gaps between bars.
    final raster = await _paint(peaks: const [], size: const Size(2, 2));
    for (var y = 0; y < 2; y++) {
      for (var x = 0; x < 2; x++) {
        expect(raster.at(x, y), (0xF4, 0xF4, 0xF5, 0xFF));
      }
    }
  });

  test('rgb bar spans 0.46 x height around the lane centre', () async {
    final raster = await _paint(
      peaks: const [SpectralPeak(low: 1, mid: 0, high: 0)],
      size: const Size(4, 100),
    );

    for (var y = 0; y < 100; y++) {
      for (var x = 0; x < 4; x++) {
        // Anti-aliasing never lightens a solid bar, so alpha stays opaque
        // across the whole lane.
        expect(raster.at(x, y).$4, 0xFF);
        final inside = y >= 4 && y <= 95;
        expect(
          raster.rgb(x, y),
          inside ? _low : _bg,
          reason: 'row $y column $x',
        );
      }
    }
  });

  test('rgb bar fades with the 0.65 + amp * 0.35 alpha ramp', () async {
    final raster = await _paint(
      peaks: const [SpectralPeak(low: 128 / 255, mid: 0, high: 0)],
      size: const Size(4, 100),
    );
    // 0.65 + (128/255) * 0.35 = 0.8257 over the #F4F4F5 lane with #FF4830.
    expect(raster.rgb(0, 50), _near(253, 102, 82, tolerance: 2));
  });

  test('filtered mode stacks low under mid under high', () async {
    final raster = await _paint(
      peaks: const [SpectralPeak(low: 1, mid: 128 / 255, high: 64 / 255)],
      size: const Size(2, 100),
      mode: WaveformDisplayMode.filtered,
    );

    for (final y in [50, 44]) {
      expect(raster.rgb(0, y), _high, reason: 'row $y');
    }
    expect(raster.rgb(0, 36), _mid);
    expect(raster.rgb(0, 25), _low);
    for (final y in [3, 96]) {
      expect(raster.rgb(0, y), _bg, reason: 'row $y');
    }

    // Row 38 straddles the high band's edge (38.45): 0.545 of the pixel is
    // inside it, so the colour is a mix of mid and high, not either one.
    final edge = raster.rgb(0, 38);
    const t = 0.54509;
    final expected = (
      (_mid.$1 + (_high.$1 - _mid.$1) * t).round(),
      (_mid.$2 + (_high.$2 - _mid.$2) * t).round(),
      (_mid.$3 + (_high.$3 - _mid.$3) * t).round(),
    );
    expect(edge, _near(expected.$1, expected.$2, expected.$3, tolerance: 3));
    expect(edge, isNot(_mid));
    expect(edge, isNot(_high));
  });

  test('texture is one texel per bucket', () async {
    const peaks = [
      SpectralPeak(low: 1, mid: 0, high: 0),
      SpectralPeak(low: 0, mid: 1, high: 0),
      SpectralPeak(low: 0, mid: 0, high: 1),
    ];
    final texture = await encodeWaveformTexture(peaks);
    addTearDown(texture.dispose);
    expect(texture.count, 3);
    expect(texture.image.height, 1);
  });

  test('display mode changes the same peak from one bar to three', () async {
    const peaks = [SpectralPeak(low: 1, mid: 128 / 255, high: 64 / 255)];
    final rgbCentre = (await _paint(
      peaks: peaks,
      size: const Size(2, 100),
    )).rgb(0, 50);
    final filteredCentre = (await _paint(
      peaks: peaks,
      size: const Size(2, 100),
      mode: WaveformDisplayMode.filtered,
    )).rgb(0, 50);
    expect(filteredCentre, _high);
    expect(rgbCentre, isNot(filteredCentre));
    // The RGB bar is the band-weighted mix of the same three colours, so it
    // sits between them rather than on one.
    expect(rgbCentre, isNot(_low));
    expect(rgbCentre, isNot(_mid));
  });

  test(
    'columns walk the peak texture without clamping at either edge',
    () async {
      // Two buckets, low then high. The shader samples bucket centres with
      // linear filtering, so every column is a blend whose weight moves from
      // low to high across the picture. If the mapping overran the texture, the
      // first and last columns would clamp to a pure band colour instead.
      final raster = await _paint(
        peaks: const [
          SpectralPeak(low: 1, mid: 0, high: 0),
          SpectralPeak(low: 0, mid: 0, high: 1),
        ],
        size: const Size(4, 100),
      );
      final columns = [for (var x = 0; x < 4; x++) raster.rgb(x, 50)];

      for (var i = 1; i < columns.length; i++) {
        expect(
          columns[i].$3,
          greaterThan(columns[i - 1].$3),
          reason: 'blue must rise towards the last bucket',
        );
        expect(
          columns[i].$1,
          lessThan(columns[i - 1].$1),
          reason: 'red must fall away from the first bucket',
        );
      }
      expect(columns.first.$1, greaterThan(columns.first.$3));
      expect(columns.last.$3, greaterThan(columns.last.$1));
      expect(columns.first, isNot(_low), reason: 'left edge is interpolated');
      expect(columns.last, isNot(_high), reason: 'right edge is interpolated');
    },
  );

  test(
    'a one-texel peak stays at full height across subpixel scroll positions',
    () => _expectSinglePeak64To16(
      peakIndex: 32,
      offsets: _subpixelOffsets,
    ),
  );

  test(
    'endpoint texel 0 stays at full height across subpixel scroll positions',
    () => _expectSinglePeak64To16(
      peakIndex: 0,
      offsets: _subpixelOffsets,
    ),
  );

  test(
    'endpoint texel 63 stays at full height across subpixel scroll positions',
    () => _expectSinglePeak64To16(
      peakIndex: 63,
      offsets: _subpixelOffsets,
    ),
  );

  test(
    'endpoint texel 0 is not duplicated just below half-pixel scroll',
    () => _expectSinglePeak64To16(peakIndex: 0, offsets: const [0.4995]),
  );

  test(
    'endpoint texel 0 stays in one column within the half-pixel window',
    () => _expectSinglePeak64To16(
      peakIndex: 0,
      offsets: const [0.499995, 0.500005],
    ),
  );

  test(
    'endpoint texel 63 stays in one column within the half-pixel window',
    () => _expectSinglePeak64To16(
      peakIndex: 63,
      offsets: const [0.499995, 0.500005],
    ),
  );

  test(
    '4096-to-2442 texel 0 stays in one column at half-pixel scroll',
    () => _expectSinglePeak4096To2442(peakIndex: 0, offsetX: 0.5),
  );

  test(
    '4096-to-2442 texel 4095 stays in one column at half-pixel scroll',
    () => _expectSinglePeak4096To2442(peakIndex: 4095, offsetX: 0.5),
  );

  test(
    'minified columns stay fixed across subpixel translations within one pixel',
    () async {
      final peaks = [
        for (var i = 0; i < 64; i++)
          if (i == 0 ||
              i == 8 ||
              i == 16 ||
              i == 24 ||
              i == 32 ||
              i == 40 ||
              i == 48 ||
              i == 56 ||
              i == 63)
            const SpectralPeak(low: 1, mid: 0, high: 0)
          else
            const SpectralPeak(low: 0, mid: 0, high: 0),
      ];
      Future<_Raster> paintAt(double offsetX) => _paintTransformed(
        peaks: peaks,
        size: const Size(64, 100),
        offsetX: offsetX,
        scaleX: 16 / 64,
        devicePixelWidth: 16,
        raster: const Size(18, 100),
        anchorToStrip: true,
      );

      final at20 = await paintAt(0.2);
      final at30 = await paintAt(0.3);
      final at60 = await paintAt(0.6);
      var differsFromHalf = false;
      for (var y = 0; y < 100; y++) {
        for (var x = 2; x <= 15; x++) {
          expect(
            at20.rgb(x, y),
            at30.rgb(x, y),
            reason: 'columns must keep their pooled texels at x $x y $y',
          );
          if (at20.rgb(x, y) != at60.rgb(x, y)) {
            differsFromHalf = true;
          }
        }
      }
      expect(
        differsFromHalf,
        isTrue,
        reason: 'crossing the half-pixel boundary snaps all columns coherently',
      );
    },
  );

  test('a near-integer footprint seam does not skip texel 2048', () async {
    final peaks = _singlePeak(4096, 2048);
    // The seam's rounding can land on either side of the reviewer's exact
    // offset depending on fragment-coordinate precision, so cover all sides.
    for (final offsetX in const [
      -814.2981567382812,
      -814.2982,
      -814.2991943359375,
    ]) {
      final raster = await _paintTransformed(
        peaks: peaks,
        size: const Size(2442, 100),
        offsetX: offsetX,
        scaleX: 1,
        devicePixelWidth: 2442,
        raster: const Size(500, 100),
      );
      _expectOneFullHeightLowColumn(raster, 'offsetX $offsetX');
    }
  });

  test(
    'a near-integer seam does not skip texel 2048 at the production ratio',
    () async {
      final raster = await _paintTransformed(
        peaks: _singlePeak(4096, 2048),
        size: const Size(4096, 100),
        offsetX: -814.2991943359375,
        scaleX: 2442 / 4096,
        devicePixelWidth: 2442,
        raster: const Size(500, 100),
      );
      _expectOneFullHeightLowColumn(
        raster,
        'production ratio offsetX -814.2991943359375',
      );
    },
  );

  test('a 4096-to-2047.5 seam does not duplicate texel 2047', () async {
    final raster = await _paintTransformed(
      peaks: _singlePeak(4096, 2047),
      size: const Size(4096, 100),
      offsetX: 0.49996,
      scaleX: 2047.5 / 4096,
      devicePixelWidth: 2047.5,
      raster: const Size(2048, 100),
    );
    expect(
      _isNearLow(raster.rgb(1023, 50)),
      isTrue,
      reason: 'column 1023 owns texel 2047',
    );
    expect(
      raster.rgb(1024, 50),
      _bg,
      reason: 'column 1024 must not duplicate texel 2047',
    );
  });

  test('channel gain and EQ scale bar height and band presence', () async {
    // Unity gain, flat EQ: the full 0.46 half-height.
    final flat = await _paint(
      peaks: const [SpectralPeak(low: 1, mid: 0, high: 0)],
      size: const Size(2, 100),
    );
    expect(flat.rgb(0, 4), isNot(_bg));
    expect(flat.rgb(0, 3), _bg);

    // Half channel gain halves the bar: 0.5 * 46 = 23 px around row 50.
    final quieter = await _paint(
      peaks: const [SpectralPeak(low: 1, mid: 0, high: 0)],
      size: const Size(2, 100),
      gain: 0.5,
    );
    expect(quieter.rgb(0, 26), _bg);
    expect(quieter.rgb(0, 27), isNot(_bg));
    expect(quieter.rgb(0, 72), isNot(_bg));
    expect(quieter.rgb(0, 73), _bg);

    // A killed band takes its bars with it; the other bands stay.
    final killed = await _paint(
      peaks: const [SpectralPeak(low: 1, mid: 0, high: 1)],
      size: const Size(2, 100),
      mode: WaveformDisplayMode.filtered,
      bandGain: (1, 1, 0),
    );
    expect(killed.rgb(0, 50), _low, reason: 'low band survives the high kill');
    expect(killed.rgb(0, 4), _low);
  });

  test('a flat channel maps to unity and a killed band to zero', () {
    // 0.5 is a flat engine knob; if it did not map to 1.0 every loaded deck
    // would render half-height bars.
    expect(waveformBandGainFor(MixerChannelUi.defaults), (1, 1, 1));
    expect(
      waveformBandGainFor(
        const MixerChannelUi(eqLow: 0, eqMid: 1, eqHigh: 0.25),
      ),
      (0, 2, 0.5),
    );
  });

  test('shaping follows the gain knob, never the fader', () {
    // `gainTrim` is how hot the deck arrives: 0.5 is the knob centre and maps
    // to unity, full doubles the bars, and the channel fader is a mix move
    // that must leave the lane alone.
    const channel = MixerChannelUi(gainTrim: 0.75, volume: 0.3);
    final shaped = waveformGainsFor(channel);
    expect(shaped.gain, 1.5);
    expect(
      waveformGainsFor(const MixerChannelUi(gainTrim: 0)).gain,
      0,
      reason: 'a closed gain collapses the bars',
    );

    // The fader moved, the gain did not: the shape is unchanged.
    const quieter = MixerChannelUi(gainTrim: 0.75, volume: 0.1);
    expect(waveformGainsFor(quieter).gain, shaped.gain);
  });

  test('shaping off draws the stored peaks at unity', () {
    // Settings → Waveform off must leave the lane static, so a killed band, a
    // boosted band and a hot gain knob all render exactly what was stored.
    const channel = MixerChannelUi(
      eqLow: 0,
      eqMid: 1,
      eqHigh: 0.25,
      gainTrim: 0.9,
    );
    expect(waveformGainsFor(channel).bandGain, (0, 2, 0.5));

    final flat = waveformGainsFor(channel, shaped: false);
    expect(flat.gain, 1);
    expect(flat.bandGain, (1, 1, 1));
    expect(flat.bandGain, flatWaveformBandGain);
  });

  test('a graph wider than the GPU limit is max-pooled, not dropped', () async {
    // Vulkan only guarantees maxImageDimension2D = 4096 while the library emits
    // up to 16384 overview buckets; a wider texture would fail to decode and
    // leave the lane blank, so the encoder narrows the graph instead.
    final peaks = [
      for (var i = 0; i < 10000; i++)
        i == 7500
            ? const SpectralPeak(low: 0, mid: 0, high: 1)
            : const SpectralPeak(low: 0.1, mid: 0, high: 0),
    ];
    final texture = await encodeWaveformTexture(peaks);
    addTearDown(texture.dispose);
    expect(texture.count, kMaxPeakTextureWidth);

    final image = texture.image;
    final data = await image.toByteData();
    final bytes = data!.buffer.asUint8List();
    var blues = 0;
    for (var i = 0; i < bytes.length; i += 4) {
      if (bytes[i + 2] > 200) {
        blues++;
      }
    }
    // Bucket 7500 lands in texel 7500 ~/ (10000/4096) = 3072: max-pooling keeps
    // the lone full-height high bucket instead of averaging it away.
    expect(bytes[3072 * 4 + 2], 255);
    expect(blues, 1);
  });

  test('every painter keeps its own uniforms and texture', () async {
    // All painters configure one process-wide FragmentShader. The engine
    // snapshots a draw's uniforms and sampler into the recorded display list,
    // so a picture rasterised later must still show its own band colour and
    // texture. If that ever stops holding, this test is what catches it before
    // a lane paints another deck's bars.
    Future<Picture> record(List<SpectralPeak> peaks) async {
      final texture = await encodeWaveformTexture(peaks);
      addTearDown(texture.dispose);
      final recorder = PictureRecorder();
      WaveformShaderPainter(
        texture: texture,
        background: _background,
      ).paint(Canvas(recorder, const Rect.fromLTWH(0, 0, 4, 100)), size100);
      final picture = recorder.endRecording();
      addTearDown(picture.dispose);
      return picture;
    }

    final lowPicture = await record(const [
      SpectralPeak(low: 1, mid: 0, high: 0),
    ]);
    final highPicture = await record(const [
      SpectralPeak(low: 0, mid: 0, high: 1),
    ]);

    expect(
      (await _rasterPicture(lowPicture)).rgb(0, 50),
      _low,
      reason: 'low picture kept its texture and colours',
    );
    expect(
      (await _rasterPicture(highPicture)).rgb(0, 50),
      _high,
      reason: 'high picture kept its texture and colours',
    );
  });

  test('a disposed texture only paints the lane fill', () async {
    // Provider reloads keep the previous value visible until the next one
    // lands, so a painter can be handed a texture whose scheduled disposal
    // already ran. Sampling it asserts in debug and reads a freed image in
    // release, so the painter must degrade instead.
    final texture = await encodeWaveformTexture(const [
      SpectralPeak(low: 1, mid: 0, high: 0),
    ]);
    texture.dispose();
    expect(texture.dispose, returnsNormally, reason: 'disposal is idempotent');
    expect(texture.disposed, isTrue);

    final recorder = PictureRecorder();
    WaveformShaderPainter(texture: texture, background: _background).paint(
      Canvas(recorder, const Rect.fromLTWH(0, 0, 2, 2)),
      const Size(2, 2),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    final data = await image.toByteData();
    image.dispose();
    picture.dispose();
    expect(data!.buffer.asUint8List(), [
      for (var i = 0; i < 4; i++) ...[0xF4, 0xF4, 0xF5, 0xFF],
    ]);
  });
}
