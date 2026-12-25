import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_layout_config.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';

/// The split the panes are asked to hold: fractions of the body height, plus
/// the decisions that came with them.
@immutable
class MixerLayoutSolution {
  const new({
    required this.topFraction,
    required this.contentFraction,
    required this.bottomFraction,
    required this.libraryDocked,
  });

  /// Waveform band; null hides the slot.
  final double? topFraction;

  /// Deck row. Always positive: the band and the library yield to it.
  final double contentFraction;

  /// Library, and the bottom waveform band when one is placed there; null
  /// hides the slot.
  final double? bottomFraction;

  /// Whether the library is docked in the bottom slot rather than the drawer.
  final bool libraryDocked;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MixerLayoutSolution &&
          other.topFraction == topFraction &&
          other.contentFraction == contentFraction &&
          other.bottomFraction == bottomFraction &&
          other.libraryDocked == libraryDocked;

  @override
  int get hashCode =>
      Object.hash(topFraction, contentFraction, bottomFraction, libraryDocked);
}

/// Splits the body height into the band, the content row, and the bottom slot.
///
/// The body never scrolls, so whatever the window, the three slots must add up
/// to the full body height. The content row is the part that must survive: the
/// band yields down to its floor and then hides, the bottom band gives up its
/// place entirely, and the library only docks when at least
/// [MixerPaneMetrics.libraryMin] would be left for it — otherwise it moves to
/// the drawer and the content row takes the remainder.
MixerLayoutSolution solveMixerLayout({
  required double height,
  required MixerLayoutConfig config,
  required double bandFraction,
}) {
  final avail = height > 0 ? height : 0.0;
  if (avail == 0) {
    return const MixerLayoutSolution(
      topFraction: null,
      contentFraction: 1,
      bottomFraction: null,
      libraryDocked: false,
    );
  }

  final pref = config.fourDecks
      ? MixerPaneMetrics.contentPreferredFour
      : MixerPaneMetrics.contentPreferredTwo;
  final floor = config.fourDecks
      ? MixerPaneMetrics.contentFloorFour
      : MixerPaneMetrics.contentFloorTwo;
  const strip = MixerPaneMetrics.dividerStrip;

  var topActive =
      config.kind == MixerLayoutKind.waveformTop && config.showWaveform;
  var bottomWaveActive =
      config.kind == MixerLayoutKind.waveformBottom && config.showWaveform;
  var bottomVisible = bottomWaveActive;

  var bandPx = 0.0;
  var contentPx = 0.0;
  var bottomPx = 0.0;
  var dockedOut = false;

  // The 5px strips between the outer slots consume layout space and are only
  // there when the slot they lead into is shown; converge the visibility and
  // strip count together.
  for (var pass = 0; pass < 8; pass++) {
    final strips = (topActive ? strip : 0.0) + (bottomVisible ? strip : 0.0);
    final usable = math.max(0.0, avail - strips);

    var band = topActive
        ? math.max(MixerPaneMetrics.bandMin, bandFraction * avail)
        : 0.0;
    final bottomFixed = bottomWaveActive ? MixerPaneMetrics.bandDefault : 0.0;
    final space = math.max(0.0, usable - band - bottomFixed);
    final docked =
        config.preferDockedLibrary &&
        space - pref >= MixerPaneMetrics.libraryMin;
    var content = docked ? pref : space;
    final library = docked ? space - pref : 0.0;

    var nextTopActive = topActive;
    var nextBottomWaveActive = bottomWaveActive;

    if (!docked && content < floor) {
      // The band yields down to its floor, then hides.
      if (band > 0) {
        band = math.max(0.0, band - (floor - content));
        if (band < MixerPaneMetrics.bandMin) {
          band = 0.0;
        }
        nextTopActive = band > 0;
        content = math.max(0.0, usable - band - bottomFixed);
      }
    }
    if (!docked && content < floor && bottomFixed > 0) {
      // The bottom band yields entirely before the content row would clip.
      nextBottomWaveActive = false;
      content = math.max(0.0, usable - band);
    }

    final nextBottomVisible = docked || nextBottomWaveActive;
    bandPx = band;
    contentPx = content;
    bottomPx = (nextBottomWaveActive ? bottomFixed : 0.0) + library;
    dockedOut = docked;

    if (nextTopActive == topActive &&
        nextBottomWaveActive == bottomWaveActive &&
        nextBottomVisible == bottomVisible) {
      break;
    }
    topActive = nextTopActive;
    bottomWaveActive = nextBottomWaveActive;
    bottomVisible = nextBottomVisible;
  }

  return MixerLayoutSolution(
    topFraction: bandPx > 0 ? bandPx / avail : null,
    contentFraction: contentPx / avail,
    bottomFraction: bottomPx > 0 ? bottomPx / avail : null,
    libraryDocked: dockedOut,
  );
}
