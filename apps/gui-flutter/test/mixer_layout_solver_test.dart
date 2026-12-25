import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_layout_config.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_layout_solver.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';

const double _band = MixerPaneMetrics.bandDefault;

MixerLayoutConfig _config({
  MixerLayoutKind kind = MixerLayoutKind.waveformTop,
  int numDecks = 2,
  bool showWaveform = true,
  bool showMixer = true,
  bool showCrossfader = true,
  bool preferDockedLibrary = true,
}) => MixerLayoutConfig(
  kind: kind,
  numDecks: numDecks,
  showWaveform: showWaveform,
  showMixer: showMixer,
  showCrossfader: showCrossfader,
  preferDockedLibrary: preferDockedLibrary,
  mixerColumnWidth: 196,
  laneColumnWidth: numDecks == 4
      ? MixerPaneMetrics.laneWidthFour
      : MixerPaneMetrics.laneWidthTwo,
);

/// Solves for a body of [height] where the top band asks for its default 160.
MixerLayoutSolution _solve(double height, MixerLayoutConfig config) {
  final bandFraction = height > 0 ? _band / height : 0.0;
  return solveMixerLayout(
    height: height,
    config: config,
    bandFraction: bandFraction,
  );
}

double? _topPx(MixerLayoutSolution s, double avail) =>
    s.topFraction == null ? null : s.topFraction! * avail;

double? _bottomPx(MixerLayoutSolution s, double avail) =>
    s.bottomFraction == null ? null : s.bottomFraction! * avail;

void _expectSumsToOne(MixerLayoutSolution s) {
  final sum =
      (s.topFraction ?? 0) + s.contentFraction + (s.bottomFraction ?? 0);
  expect(sum, lessThanOrEqualTo(1 + 1e-9));
  expect(sum, greaterThan(0));
  expect(s.contentFraction, greaterThan(0));
}

void main() {
  test('top band, two decks at 760: band 160, content 410, library 180', () {
    final s = _solve(760, _config());

    expect(_topPx(s, 760), closeTo(160, 1e-9));
    expect(s.contentFraction * 760, closeTo(410, 1e-9));
    expect(_bottomPx(s, 760), closeTo(180, 1e-9));
    expect(s.libraryDocked, isTrue);
    _expectSumsToOne(s);
  });

  test('top band, four decks at 760: no room for the library, drawer', () {
    final s = _solve(760, _config(numDecks: 4));

    expect(_topPx(s, 760), closeTo(160, 1e-9));
    expect(s.contentFraction * 760, closeTo(595, 1e-9));
    expect(s.bottomFraction, isNull);
    expect(s.libraryDocked, isFalse);
    _expectSumsToOne(s);
  });

  test('top band, four decks at 728: content 563', () {
    final s = _solve(728, _config(numDecks: 4));

    expect(s.contentFraction * 728, closeTo(563, 1e-9));
    expect(_topPx(s, 728), closeTo(160, 1e-9));
    expect(s.bottomFraction, isNull);
    expect(s.libraryDocked, isFalse);
    _expectSumsToOne(s);
  });

  test('top band, four decks at 400: the band hides, content takes over', () {
    final s = _solve(400, _config(numDecks: 4));

    expect(s.topFraction, isNull);
    expect(s.contentFraction * 400, closeTo(400, 1e-9));
    expect(s.bottomFraction, isNull);
    expect(s.libraryDocked, isFalse);
    _expectSumsToOne(s);
  });

  test(
    'top band, two decks at 600: band holds, library goes to the drawer',
    () {
      final s = _solve(600, _config());

      expect(_topPx(s, 600), closeTo(160, 1e-9));
      expect(s.contentFraction * 600, closeTo(435, 1e-9));
      expect(s.bottomFraction, isNull);
      expect(s.libraryDocked, isFalse);
      _expectSumsToOne(s);
    },
  );

  test('bottom band, two decks at 760: library docks under the band', () {
    final s = _solve(760, _config(kind: MixerLayoutKind.waveformBottom));

    expect(s.topFraction, isNull);
    expect(s.contentFraction * 760, closeTo(410, 1e-9));
    expect(_bottomPx(s, 760), closeTo(345, 1e-9));
    expect(s.libraryDocked, isTrue);
    _expectSumsToOne(s);
  });

  test('bottom band, four decks at 760: the library does not fit', () {
    final s = _solve(
      760,
      _config(kind: MixerLayoutKind.waveformBottom, numDecks: 4),
    );

    expect(s.contentFraction * 760, closeTo(595, 1e-9));
    expect(_bottomPx(s, 760), closeTo(160, 1e-9));
    expect(s.libraryDocked, isFalse);
    _expectSumsToOne(s);
  });

  test('bottom band, two decks at 400: the band yields before the content', () {
    final s = _solve(400, _config(kind: MixerLayoutKind.waveformBottom));

    expect(s.bottomFraction, isNull);
    expect(s.contentFraction * 400, closeTo(400, 1e-9));
    expect(s.libraryDocked, isFalse);
    _expectSumsToOne(s);
  });

  test('a drawer-only library never docks; the content takes the rest', () {
    final s = _solve(760, _config(preferDockedLibrary: false));

    expect(s.libraryDocked, isFalse);
    expect(_topPx(s, 760), closeTo(160, 1e-9));
    expect(s.contentFraction * 760, closeTo(595, 1e-9));
    expect(s.bottomFraction, isNull);
    _expectSumsToOne(s);
  });

  test('the hidden waveform frees the band for the docked library', () {
    final s = _solve(760, _config(showWaveform: false));

    expect(s.topFraction, isNull);
    expect(s.contentFraction * 760, closeTo(410, 1e-9));
    expect(_bottomPx(s, 760), closeTo(345, 1e-9));
    expect(s.libraryDocked, isTrue);
    _expectSumsToOne(s);
  });

  test('docking boundary pays for the bottom strip and stays consistent', () {
    final below = _solve(679, _config());
    expect(below.libraryDocked, isFalse);
    expect(below.bottomFraction, isNull);
    expect(below.topFraction! * 679, closeTo(160, 1e-9));
    expect(below.contentFraction * 679, closeTo(514, 1e-9));
    final belowSum = (below.topFraction ?? 0) + below.contentFraction;
    expect(belowSum * 679, closeTo(679 - MixerPaneMetrics.dividerStrip, 1e-9));

    final docked = _solve(680, _config());
    expect(docked.libraryDocked, isTrue);
    expect(docked.topFraction! * 680, closeTo(160, 1e-9));
    expect(docked.contentFraction * 680, closeTo(410, 1e-9));
    expect(docked.bottomFraction! * 680, closeTo(100, 1e-9));
    final dockedSum =
        (docked.topFraction ?? 0) +
        docked.contentFraction +
        (docked.bottomFraction ?? 0);
    expect(
      dockedSum * 680,
      closeTo(680 - 2 * MixerPaneMetrics.dividerStrip, 1e-9),
    );
  });

  test('each shown outer slot reserves its 5px divider strip', () {
    final both = _solve(760, _config());
    final bothSum =
        (both.topFraction ?? 0) +
        both.contentFraction +
        (both.bottomFraction ?? 0);
    expect(
      bothSum * 760,
      closeTo(760 - 2 * MixerPaneMetrics.dividerStrip, 1e-9),
    );

    final topOnly = _solve(760, _config(numDecks: 4));
    final topSum =
        (topOnly.topFraction ?? 0) +
        topOnly.contentFraction +
        (topOnly.bottomFraction ?? 0);
    expect(topSum * 760, closeTo(760 - MixerPaneMetrics.dividerStrip, 1e-9));

    final idle = _solve(400, _config(numDecks: 4));
    expect(idle.topFraction, isNull);
    expect(idle.contentFraction, closeTo(1, 1e-9));
  });

  test('a body with no space left hides every slot but the content row', () {
    final s = solveMixerLayout(
      height: 0,
      config: _config(),
      bandFraction: 0.22,
    );

    expect(s.topFraction, isNull);
    expect(s.bottomFraction, isNull);
    expect(s.contentFraction, 1);
    _expectSumsToOne(s);
  });

  test('a body one pixel high still gives the content row its fraction', () {
    final s = solveMixerLayout(
      height: 1,
      config: _config(),
      bandFraction: 0.22,
    );

    expect(s.contentFraction, closeTo(1, 1e-9));
    expect(s.topFraction, isNull);
    expect(s.bottomFraction, isNull);
  });
}
