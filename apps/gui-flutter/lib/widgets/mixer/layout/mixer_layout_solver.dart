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

  var bandPx = 0.0;
  var contentPx = 0.0;
  var bottomPx = 0.0;
  var dockedOut = false;
  var converged = false;

  // The 5px strips between outer slots consume layout space and exist only
  // when the slot they lead into is shown. The docking check pays for the
  // bottom slot's own strip, then this loop converges the top/bottom yield
  // decisions to a fixed point.
  for (var pass = 0; pass < 8; pass++) {
    final topStrip = topActive ? strip : 0.0;
    final band = topActive
        ? math.max(MixerPaneMetrics.bandMin, bandFraction * avail)
        : 0.0;
    final bottomFixed = bottomWaveActive ? MixerPaneMetrics.bandDefault : 0.0;
    final bottomDivider = bottomWaveActive ? MixerPaneMetrics.dividerLine : 0.0;
    final usableWithBottom = math.max(0.0, avail - topStrip - strip);
    final usableWithoutBottom = math.max(0.0, avail - topStrip);
    final docked =
        config.preferDockedLibrary &&
        usableWithBottom - band - bottomFixed - bottomDivider - pref >=
            MixerPaneMetrics.libraryMin;
    final bottomVisible = bottomWaveActive || docked;
    final usable = bottomVisible ? usableWithBottom : usableWithoutBottom;
    final consumedBottomFixed =
        bottomFixed + (docked && bottomWaveActive ? bottomDivider : 0.0);
    final space = math.max(0.0, usable - band - consumedBottomFixed);
    var content = docked ? pref : space;
    final library = docked ? space - pref : 0.0;

    var bandAfter = band;
    var nextTopActive = topActive;
    var nextBottomWaveActive = bottomWaveActive;

    if (!docked && content < floor) {
      // The band yields down to its floor, then hides.
      if (bandAfter > 0) {
        bandAfter = math.max(0.0, bandAfter - (floor - content));
        if (bandAfter < MixerPaneMetrics.bandMin) {
          bandAfter = 0.0;
        }
        nextTopActive = bandAfter > 0;
        content = math.max(0.0, usable - bandAfter - bottomFixed);
      }
    }
    if (!docked && content < floor && bottomWaveActive) {
      // The bottom band yields entirely before the content row would clip.
      nextBottomWaveActive = false;
      content = math.max(0.0, usable - bandAfter);
    }

    final nextBottomVisible = nextBottomWaveActive || docked;
    bandPx = bandAfter;
    contentPx = content;
    bottomPx =
        (nextBottomWaveActive
            ? bottomFixed + (docked ? bottomDivider : 0.0)
            : 0.0) +
        library;
    dockedOut = docked;

    if (nextTopActive == topActive &&
        nextBottomWaveActive == bottomWaveActive &&
        nextBottomVisible == bottomVisible) {
      converged = true;
      break;
    }
    topActive = nextTopActive;
    bottomWaveActive = nextBottomWaveActive;
  }
  assert(converged, 'mixer layout solver did not converge');

  return MixerLayoutSolution(
    topFraction: bandPx > 0 ? bandPx / avail : null,
    contentFraction: contentPx / avail,
    bottomFraction: bottomPx > 0 ? bottomPx / avail : null,
    libraryDocked: dockedOut,
  );
}
