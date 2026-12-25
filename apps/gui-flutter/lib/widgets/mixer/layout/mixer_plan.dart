import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Axis;
import 'package:gui_flutter/widgets/mixer/layout/mixer_content.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_layout_config.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_layout_solver.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';

/// One slot's content, with the floor the solver handed it.
@immutable
class MixerSlotSpec {
  const new({required this.content, required this.minPx});

  final MixerContent content;

  /// Fewest pixels the slot is worth; the page puts it on the pane's minimum.
  final double minPx;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MixerSlotSpec &&
          other.content == content &&
          other.minPx == minPx;

  @override
  int get hashCode => Object.hash(content, minPx);
}

/// The content row: the decks either side of a centre column, or the decks
/// meeting on a seam where no centre column is shown.
@immutable
class MixerContentRowPlan {
  const new({
    required this.left,
    required this.center,
    required this.right,
    required this.centerWidth,
    required this.seam,
  });

  final MixerSlotSpec? left;
  final MixerSlotSpec? center;
  final MixerSlotSpec? right;

  /// Centre column thickness; the pane is pinned to it.
  final double centerWidth;

  /// Centre hidden: draw a rule between left and right.
  final bool seam;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MixerContentRowPlan &&
          other.left == left &&
          other.center == center &&
          other.right == right &&
          other.centerWidth == centerWidth &&
          other.seam == seam;

  @override
  int get hashCode => Object.hash(left, center, right, centerWidth, seam);
}

/// What each slot holds, for one solved layout.
@immutable
class MixerPlan {
  const new({required this.top, required this.content, required this.bottom});

  final MixerSlotSpec? top;
  final MixerContentRowPlan? content;
  final MixerSlotSpec? bottom;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MixerPlan &&
          other.top == top &&
          other.content == content &&
          other.bottom == bottom;

  @override
  int get hashCode => Object.hash(top, content, bottom);
}

/// Turns settings plus a solved split into the two stacks' contents.
MixerPlan mixerPlanFor(MixerLayoutConfig config, MixerLayoutSolution solution) {
  final docked = config.preferDockedLibrary && solution.libraryDocked;
  final lanes =
      config.showWaveform &&
      (config.kind == MixerLayoutKind.centreHorizontal ||
          config.kind == MixerLayoutKind.centreVertical);
  final mixerCentre = !lanes && config.showMixer;

  final top = config.kind == MixerLayoutKind.waveformTop && config.showWaveform
      ? const MixerSlotSpec(
          content: WaveformContent(),
          minPx: MixerPaneMetrics.bandMin,
        )
      : null;

  // Deck cards run edge to edge: the window edge on the outside, the centre
  // column on the inside.
  MixerSlotSpec deckColumn(int topId, int bottomId) => config.fourDecks
      ? MixerSlotSpec(content: DeckPairContent(topId, bottomId), minPx: 0)
      : MixerSlotSpec(content: DeckContent(topId), minPx: 0);
  final left = deckColumn(0, 2);
  final right = deckColumn(1, 3);

  final MixerSlotSpec? center;
  final double centerWidth;
  if (mixerCentre) {
    centerWidth = config.mixerColumnWidth;
    center = MixerSlotSpec(
      content: MixerStripContent(
        centerWidth,
        narrowFourDecks: config.narrowFourDecks,
        crossfaderHeight: config.crossfaderHeight,
      ),
      minPx: 0,
    );
  } else if (lanes) {
    center = MixerSlotSpec(
      content: GroupContent(Axis.vertical, [
        MixerGroupChild(
          config.kind == MixerLayoutKind.centreVertical
              ? const VerticalLanesContent()
              : const WaveformContent(),
        ),
        if (config.showCrossfader)
          MixerGroupChild(
            CrossfaderContent(config.crossfaderHeight),
            fill: false,
          ),
      ]),
      minPx: 0,
    );
    centerWidth = config.laneColumnWidth;
  } else {
    center = null;
    centerWidth = 0;
  }

  final MixerSlotSpec? bottom;
  if (config.kind == MixerLayoutKind.waveformBottom && config.showWaveform) {
    bottom = MixerSlotSpec(
      content: GroupContent(Axis.vertical, [
        const MixerGroupChild(
          WaveformContent(),
          fill: false,
          extent: MixerPaneMetrics.bandDefault,
        ),
        if (docked)
          const MixerGroupChild(
            LibraryContent(),
            min: MixerPaneMetrics.libraryMin,
            dividerBefore: true,
          ),
      ]),
      // Fixed waveform + the inner divider (when a library docks below it) +
      // the library floor: 160, ~161 or ~261.
      minPx:
          MixerPaneMetrics.bandDefault +
          (docked
              ? MixerPaneMetrics.dividerLine + MixerPaneMetrics.libraryMin
              : 0),
    );
  } else if (docked) {
    bottom = const MixerSlotSpec(
      content: LibraryContent(),
      minPx: MixerPaneMetrics.libraryMin,
    );
  } else {
    bottom = null;
  }

  final contentRow = MixerContentRowPlan(
    left: left,
    center: center,
    right: right,
    centerWidth: centerWidth,
    seam: center == null,
  );
  return MixerPlan(top: top, content: contentRow, bottom: bottom);
}
