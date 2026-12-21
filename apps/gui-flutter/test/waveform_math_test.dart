import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/waveform_peaks.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_layout.dart';
import 'package:gui_flutter/src/rust/api/library.dart' show BeatGridSegmentData;

BeatGridSegmentData segment({
  double startMs = 0,
  double bpm = 120,
  int beatsPerBar = 4,
  int startBeat = 0,
  int? beatsToNext,
  int downbeatOffset = 0,
}) => BeatGridSegmentData(
  startTimeMs: startMs.round(),
  bpm: bpm,
  beatsPerBar: beatsPerBar,
  beatUnit: 4,
  startBeatIndex: startBeat,
  beatsToNext: beatsToNext,
  downbeatOffsetBeats: downbeatOffset,
);

void main() {
  test('decodeRgbPeaks maps uint8 triples to 0..1 peaks', () {
    final peaks = decodeRgbPeaks([64, 128, 255, 0, 0, 0]);
    expect(peaks, hasLength(2));
    expect(peaks[0].low, closeTo(64 / 255, 1e-6));
    expect(peaks[0].mid, closeTo(128 / 255, 1e-6));
    expect(peaks[0].high, closeTo(1.0, 1e-6));
    expect(peaks[1].low, 0);
  });

  test('decodeRgbPeaks rejects truncated payloads', () {
    expect(decodeRgbPeaks([1, 2]), isEmpty);
  });

  test('l1BucketCount stays one bucket per viewport pixel', () {
    expect(
      l1BucketCount(startMs: 0, endMs: 36_000, visibleMs: 24_000, width: 1920),
      2880,
    );
    expect(
      l1BucketCount(startMs: 0, endMs: 72_000, visibleMs: 24_000, width: 1920),
      5760,
    );
  });

  test('l1CoversVisible is true when the window contains the viewport', () {
    expect(
      l1CoversVisible(
        positionMs: 0,
        visibleMs: 24_000,
        startMs: 0,
        endMs: 36_000,
        durationMs: 180_000,
      ),
      isTrue,
    );
    expect(
      l1CoversVisible(
        positionMs: 12_000,
        visibleMs: 24_000,
        startMs: 0,
        endMs: 36_000,
      ),
      isTrue,
    );
    expect(
      l1CoversVisible(
        positionMs: 30_000,
        visibleMs: 24_000,
        startMs: 0,
        endMs: 36_000,
      ),
      isFalse,
    );
  });

  test('visibleSourceMs scales with speed and clamps', () {
    expect(visibleSourceMs(1), kWaveformVisibleMs);
    expect(visibleSourceMs(2), kWaveformVisibleMs * 2);
    expect(visibleSourceMs(8), kWaveformVisibleMs * 2);
    expect(visibleSourceMs(0), kWaveformVisibleMs);
    expect(visibleSourceMs(1, kWaveformMinVisibleMs), kWaveformMinVisibleMs);
  });

  test('zoomedVisibleMs scrolls in on wheel up and clamps to the range', () {
    final zoomedIn = zoomedVisibleMs(
      visibleMs: kWaveformVisibleMs,
      scrollDeltaY: -120,
    );
    expect(zoomedIn, lessThan(kWaveformVisibleMs));
    final zoomedOut = zoomedVisibleMs(
      visibleMs: kWaveformVisibleMs,
      scrollDeltaY: 120,
    );
    expect(zoomedOut, greaterThan(kWaveformVisibleMs));
    expect(
      zoomedVisibleMs(visibleMs: kWaveformMinVisibleMs, scrollDeltaY: -5000),
      kWaveformMinVisibleMs,
    );
    expect(
      zoomedVisibleMs(visibleMs: kWaveformMaxVisibleMs, scrollDeltaY: 5000),
      kWaveformMaxVisibleMs,
    );
    expect(zoomedVisibleMs(visibleMs: 5000, scrollDeltaY: 0), 5000);
  });

  test('l1Range clamps to the track so t=0 maps to the first L1 peak', () {
    final range = l1Range(
      positionMs: 0,
      visibleMs: 24_000,
      durationMs: 180_000,
    );
    expect(range.startMs, 0);
    expect(range.endMs, 36_000);

    final tail = l1Range(
      positionMs: 170_000,
      visibleMs: 24_000,
      durationMs: 180_000,
    );
    expect(tail.startMs, 134_000);
    expect(tail.endMs, 180_000);
  });

  test('l1NeedsRefresh is false at t=0 once the clamped window is loaded', () {
    expect(
      l1NeedsRefresh(
        positionMs: 0,
        detailStartMs: 0,
        detailEndMs: 36_000,
        visibleMs: 24_000,
        durationMs: 180_000,
      ),
      isFalse,
    );
    expect(
      l1NeedsRefresh(
        positionMs: 28_000,
        detailStartMs: 0,
        detailEndMs: 36_000,
        visibleMs: 24_000,
        durationMs: 180_000,
      ),
      isTrue,
    );
    expect(
      l1NeedsRefresh(
        positionMs: 179_000,
        detailStartMs: 144_000,
        detailEndMs: 180_000,
        visibleMs: 24_000,
        durationMs: 180_000,
      ),
      isFalse,
    );
  });

  test(
    'a clamped strip that stopped covering the viewport asks to refresh',
    () {
      // A window clamped at the track start is only 1.5 viewports wide, so its
      // right edge is reached while the playhead is still 25 s in: the lane's
      // right band has no strip left to paint.
      expect(
        l1CoversVisible(
          positionMs: 25_000,
          visibleMs: 24_000,
          startMs: 0,
          endMs: 36_000,
        ),
        isFalse,
      );
      expect(
        l1NeedsRefresh(
          positionMs: 25_000,
          detailStartMs: 0,
          detailEndMs: 36_000,
          visibleMs: 24_000,
          durationMs: 180_000,
        ),
        isTrue,
      );
    },
  );

  test('a loaded strip covers the lane until the next refresh is queued', () {
    // The lane paints the strip at its own origin while the playhead moves;
    // the next window is only fetched once l1NeedsRefresh says so. Every
    // position that keeps the current window must therefore stay covered,
    // otherwise the lane shows a blank band until an unrelated seek arrives.
    const visibleMs = 24_000;
    const durationMs = 181_000;
    const stepMs = 250;
    for (var fetchedAt = 0; fetchedAt < durationMs; fetchedAt += 1_000) {
      final window = l1Range(
        positionMs: fetchedAt,
        visibleMs: visibleMs,
        durationMs: durationMs,
      );
      for (var pos = fetchedAt; pos <= durationMs; pos += stepMs) {
        final refresh = l1NeedsRefresh(
          positionMs: pos.toDouble(),
          detailStartMs: window.startMs,
          detailEndMs: window.endMs,
          visibleMs: visibleMs,
          durationMs: durationMs,
        );
        if (refresh) {
          break;
        }
        expect(
          l1CoversVisible(
            positionMs: pos.toDouble(),
            visibleMs: visibleMs,
            startMs: window.startMs,
            endMs: window.endMs,
            durationMs: durationMs,
          ),
          isTrue,
          reason:
              'window ${window.startMs}..${window.endMs} loaded at '
              '$fetchedAt ms leaves a blank band at $pos ms',
        );
      }
    }
  });

  test('centerScrubMs subtracts pointer delta across the span', () {
    expect(
      centerScrubMs(anchorPosMs: 10_000, deltaX: 50, width: 100, spanMs: 1000),
      9500,
    );
  });

  test('grid edit helpers clamp bpm and shift phase', () {
    expect(nudgeFirstBeatSecs(1, 10), closeTo(1.01, 1e-9));
    expect(stepGridBpm(128, 0.01), 128.01);
    expect(stepGridBpm(20, -1), 20.01);
    expect(stepGridBpm(399, 1), 399.99);
    expect(parseGridBpm('128.5'), 128.5);
    expect(parseGridBpm(''), isNull);
    expect(parseGridBpm('10'), isNull);
    expect(stepGridBpm(128, kGridBpmCoarseStep), 129.0);
  });

  test(
    'beatGridXs is origin-relative so marks stay put while the lane scrolls',
    () {
      final xs = beatGridXs(
        segments: [segment()],
        originMs: 0,
        spanMs: 2000,
        width: 200,
      );
      expect(xs.first.x, closeTo(0, 1e-6));
      expect(xs[1].x, closeTo(50, 1e-6));
      expect(xs.where((m) => m.isBar), isNotEmpty);
      expect(xs.where((m) => !m.isBar), isNotEmpty);
    },
  );

  test('phaseMarkXs anchors on the first downbeat, one arrow per bar', () {
    // 120 bpm, 4/4: one bar every 2 s, so arrows run 2 s apart from the first
    // downbeat (1 s here). A window starting at 0 has nothing before it.
    final xs = phaseMarkXs(
      segments: [segment(downbeatOffset: 2)],
      originMs: 0,
      spanMs: 40_000,
      width: 400,
    );
    expect(xs.take(4), [
      closeTo(10, 1e-6), // 1 s
      closeTo(30, 1e-6), // 3 s
      closeTo(50, 1e-6), // 5 s
      closeTo(70, 1e-6), // 7 s
    ]);
    expect(xs, hasLength(20));
    expect(xs.last, closeTo(390, 1e-6)); // 39 s
  });

  test('phaseMarkXs extrapolates bars before the track starts', () {
    final xs = phaseMarkXs(
      segments: [segment(downbeatOffset: 2)],
      originMs: -4000,
      spanMs: 8000,
      width: 800,
    );
    expect(xs, [
      closeTo(100, 1e-6), // -3 s
      closeTo(300, 1e-6), // -1 s
      closeTo(500, 1e-6), // 1 s
      closeTo(700, 1e-6), // 3 s
    ]);
  });

  test('beatGridXs extrapolates beats before the track starts', () {
    final xs = beatGridXs(
      segments: [segment()],
      originMs: -1000,
      spanMs: 2000,
      width: 200,
    );
    expect(xs.map((mark) => mark.x), [
      closeTo(0, 1e-6), // -1 s
      closeTo(50, 1e-6), // -0.5 s
      closeTo(100, 1e-6), // 0 s
      closeTo(150, 1e-6), // 0.5 s
      closeTo(200, 1e-6), // 1 s
    ]);
  });

  test('phaseMarkXs keeps arrowing past the analyzed span', () {
    final xs = phaseMarkXs(
      segments: [segment(startMs: 63.8549, bpm: 96, downbeatOffset: 1)],
      originMs: 0,
      spanMs: 200_000,
      width: 200,
    );
    // 1 bar at 96 bpm = 2.5 s = 2.5 px here.
    expect(xs, hasLength(80));
    expect(xs.first, closeTo(0.69, 0.01));
    expect(xs.last, closeTo(198.19, 0.01));
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i] - xs[i - 1], closeTo(2.5, 1e-6));
    }
  });

  test('phaseMarkXs follows the segment meter, not 4/4', () {
    // 3/4 at 60 bpm: bars every 3 s.
    final xs = phaseMarkXs(
      segments: [segment(bpm: 60, beatsPerBar: 3)],
      originMs: 0,
      spanMs: 30_000,
      width: 300,
    );
    expect(xs.take(3), [
      closeTo(0, 1e-6),
      closeTo(30, 1e-6),
      closeTo(60, 1e-6),
    ]);
    expect(xs, hasLength(11));
  });

  test('beatGridXs follows a tempo change at the segment boundary', () {
    final xs = beatGridXs(
      segments: [
        segment(beatsToNext: 4),
        segment(startMs: 2000, startBeat: 4, bpm: 60),
      ],
      originMs: 0,
      spanMs: 6000,
      width: 600,
    );
    expect(xs.map((mark) => mark.x), [
      closeTo(0, 1e-6),
      closeTo(50, 1e-6),
      closeTo(100, 1e-6),
      closeTo(150, 1e-6),
      closeTo(200, 1e-6),
      closeTo(300, 1e-6),
      closeTo(400, 1e-6),
      closeTo(500, 1e-6),
      closeTo(600, 1e-6),
    ]);
  });

  test('beatGridXs bounds a terminal segment to the visible window', () {
    final xs = beatGridXs(
      segments: [
        segment(beatsToNext: 4),
        segment(startMs: 2000, startBeat: 4, bpm: 60),
      ],
      originMs: 3500,
      spanMs: 3000,
      width: 300,
    );
    expect(xs.map((mark) => mark.x), [
      closeTo(50, 1e-6), // 4 s
      closeTo(150, 1e-6), // 5 s
      closeTo(250, 1e-6), // 6 s, a downbeat
    ]);
    expect(xs.last.isBar, isTrue);
    expect(xs.where((mark) => mark.isBar), hasLength(1));
  });

  test('phaseMarkXs yields nothing without a BPM', () {
    expect(
      phaseMarkXs(segments: const [], originMs: 0, spanMs: 20_000, width: 200),
      isEmpty,
    );
  });

  test('late engine poll under 60ms does not yank the playhead', () {
    expect(correctPlayheadDrift(displayMs: 1040, estimateMs: 1000), 1040);
  });

  test('large playhead drift is pulled 25 percent', () {
    expect(correctPlayheadDrift(displayMs: 1000, estimateMs: 1080), 1020);
  });

  test('playheadDriftDuration bounds denormal and huge inputs', () {
    // A denormal speed makes the quotient infinite; ceil() would throw.
    expect(
      playheadDriftDuration(deltaMs: 20, speed: 1e-320),
      const Duration(milliseconds: 86400000),
    );
    // A huge correction would overflow the Duration conversion.
    expect(
      playheadDriftDuration(deltaMs: 1e20, speed: 1),
      const Duration(milliseconds: 86400000),
    );
  });

  test('playheadDriftDuration keeps corrections slow and linear', () {
    expect(
      playheadDriftDuration(deltaMs: 20, speed: 1),
      const Duration(milliseconds: 100),
    );
    expect(
      playheadDriftDuration(deltaMs: 20, speed: 0.5),
      const Duration(milliseconds: 160),
    );
    expect(
      playheadDriftDuration(deltaMs: -20, speed: 0.1),
      const Duration(milliseconds: 800),
    );
    expect(
      playheadDriftDuration(deltaMs: 0, speed: 1),
      const Duration(milliseconds: 100),
    );
  });

  test('playheadDriftDuration falls back to unity for an unusable speed', () {
    for (final speed in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        playheadDriftDuration(deltaMs: 20, speed: speed),
        const Duration(milliseconds: 100),
        reason: 'speed $speed cannot scale a correction',
      );
    }
  });

  test('drift correction never outruns a quarter of source time', () {
    for (final speed in [1.0, 1.1857, 0.5, 0.1, 2.0]) {
      for (final delta in [1.0, 20.0, 60.0, -240.0]) {
        final wallMs =
            playheadDriftDuration(deltaMs: delta, speed: speed).inMicroseconds /
            1000;
        expect(
          delta.abs() / wallMs,
          lessThanOrEqualTo(0.25 * speed + 1e-9),
          reason: 'a $delta ms correction at speed $speed must stay linear',
        );
      }
    }
  });

  test('playhead snaps when paused or on a seek', () {
    expect(
      playheadShouldSnap(displayMs: 1000, engineMs: 1010, playing: false),
      isTrue,
    );
    expect(
      playheadShouldSnap(displayMs: 1000, engineMs: 1010, playing: true),
      isFalse,
    );
    expect(
      playheadShouldSnap(displayMs: 1000, engineMs: 1200, playing: true),
      isTrue,
    );
  });

  test('vinyl jog touch does not advance the interpolated playhead', () {
    expect(playheadAdvancing(playing: true, jogTouching: false), isTrue);
    expect(playheadAdvancing(playing: true, jogTouching: true), isFalse);
    expect(playheadAdvancing(playing: false, jogTouching: true), isFalse);
  });

  test('snapPx rounds to device pixels', () {
    expect(snapPx(1.4, 1), 1);
    expect(snapPx(1.4, 2), 1.5);
  });

  test(
    'beatGridSnapDelta snaps a horizontal lane grid to a physical pixel',
    () {
      final delta = beatGridSnapDelta(
        viewportOrigin: const Offset(100.25, 20),
        xAxis: const Offset(1, 0),
        gridLocalX: 10.2,
        dpr: 1,
      );
      expect(100.25 + (10.2 + delta) * 1, closeTo(110.0, 1e-9));
    },
  );

  test('beatGridSnapDelta follows the rotated vertical lane axis', () {
    final delta = beatGridSnapDelta(
      viewportOrigin: const Offset(500, 700.4),
      xAxis: const Offset(0, -1),
      gridLocalX: 10.2,
      dpr: 1,
    );
    expect(700.4 - (10.2 + delta), closeTo(690.0, 1e-9));
  });

  test('beatGridSnapDelta handles the opposite vertical axis and DPR 2', () {
    final vertical = beatGridSnapDelta(
      viewportOrigin: const Offset(0, 20),
      xAxis: const Offset(0, 1),
      gridLocalX: 10.3,
      dpr: 1,
    );
    expect(20 + (10.3 + vertical), closeTo(30.0, 1e-9));

    final horizontal = beatGridSnapDelta(
      viewportOrigin: Offset.zero,
      xAxis: const Offset(1, 0),
      gridLocalX: 10.3,
      dpr: 2,
    );
    expect((10.3 + horizontal) * 2, closeTo(21.0, 1e-9));
  });

  test(
    'beatGridSnapDelta tracks current scroll position, not a stale frame',
    () {
      double snap(double gridLocalX) => beatGridSnapDelta(
        viewportOrigin: const Offset(100.25, 20),
        xAxis: const Offset(1, 0),
        gridLocalX: gridLocalX,
        dpr: 1,
      );
      final atStart = snap(10.2);
      final atEnd = snap(10.7);
      expect(atStart, isNot(closeTo(atEnd, 1e-9)));
      expect(100.25 + (10.2 + atStart), closeTo(110.0, 1e-9));
      expect(100.25 + (10.7 + atEnd), closeTo(111.0, 1e-9));
    },
  );

  test('stripTranslateX keeps the playhead at the viewport center', () {
    const width = 1920.0;
    const pxPerMs = 0.08;
    const pos = 10_000.0;
    final dx = stripTranslateX(
      positionMs: pos,
      originMs: 0,
      viewportWidth: width,
      pxPerMs: pxPerMs,
    );
    expect(dx + pos * pxPerMs, closeTo(width / 2, 1e-6));
  });

  test('stripTranslateX is origin relative', () {
    const width = 1920.0;
    const pxPerMs = 0.08;
    final dx = stripTranslateX(
      positionMs: 10_000,
      originMs: 9_000,
      viewportWidth: width,
      pxPerMs: pxPerMs,
    );
    expect(dx, closeTo(width / 2 - 1_000 * pxPerMs, 1e-6));
  });

  test(
    'rebased origin at t=0 puts the visible slice one viewport to the left',
    () {
      const width = 1920.0;
      const visible = 24000.0;
      final dx = playheadDx(
        positionMs: 0,
        originMs: -visible * 1.5,
        width: width,
        pxPerMs: width / visible,
      );
      expect(dx, closeTo(-width, 1e-6));
    },
  );

  test('playheadWallDuration is track length scaled by speed', () {
    expect(
      playheadWallDuration(durationMs: 60_000, speed: 1),
      const Duration(milliseconds: 60_000),
    );
    expect(
      playheadWallDuration(durationMs: 60_000, speed: 2),
      const Duration(milliseconds: 30_000),
    );
    expect(
      playheadWallDuration(durationMs: 60_000, speed: 0.5),
      const Duration(milliseconds: 120_000),
    );
    expect(
      playheadWallDuration(durationMs: 0, speed: 1),
      const Duration(milliseconds: 1),
    );
  });
}
