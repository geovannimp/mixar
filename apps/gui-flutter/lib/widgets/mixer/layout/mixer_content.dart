import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_panel.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_dividers.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/library_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_strip.dart';
import 'package:gui_flutter/widgets/mixer/waveform/vertical_lane.dart';
import 'package:gui_flutter/widgets/mixer/waveform_section.dart';
import 'package:gui_flutter/widgets/shell/m_divider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// What a slot holds. A slot is a rectangle; the content is whatever the plan
/// puts in it, so one pane stack serves every waveform placement.
sealed class MixerContent {
  const new();
}

/// The scrolling waveform band: one lane per deck, stacked.
final class WaveformContent extends MixerContent {
  const new();
}

/// The middle-vertical placement: one lane per deck, side by side.
final class VerticalLanesContent extends MixerContent {
  const new();
}

/// One deck card.
final class DeckContent extends MixerContent {
  const new(this.deckId);

  final int deckId;
}

/// Two deck cards stacked in one column, split by a hairline that spans the
/// panes edge to edge.
final class DeckPairContent extends MixerContent {
  const new(this.topId, this.bottomId);

  final int topId;
  final int bottomId;
}

/// The channel strip between the decks.
///
/// Carries its own width: the strip's columns are fixed-width, so the slot has
/// to be at least that wide or the row would overflow. The pane is pinned to
/// the same width; if the two ever disagree for a frame — the settings the
/// width comes from resolve after the first build, and a deck-count switch
/// moves the pane a frame later — the strip keeps its own width, centred in the
/// pane, and the pane's viewport clips it instead of the layout failing.
final class MixerStripContent extends MixerContent {
  const new(this.width, {this.narrowFourDecks = false, this.crossfaderHeight});

  final double width;
  final bool narrowFourDecks;
  final double? crossfaderHeight;
}

/// The crossfader, under a waveform centre column in place of the strip.
final class CrossfaderContent extends MixerContent {
  const new(this.height);

  final double height;
}

/// The docked library.
final class LibraryContent extends MixerContent {
  const new();
}

/// Several contents sharing one slot along [axis].
final class GroupContent extends MixerContent {
  const new(this.axis, this.children);

  final Axis axis;
  final List<MixerGroupChild> children;
}

/// One member of a [GroupContent]: filling the leftover space, or holding a
/// budgeted extent of its own.
final class MixerGroupChild {
  const new(
    this.content, {
    this.fill = true,
    this.extent,
    this.min,
    this.dividerBefore = false,
  });

  final MixerContent content;

  /// Takes the group's leftover space.
  final bool fill;

  /// Budgeted px for a non-fill child (the waveform band's 160).
  final double? extent;

  /// Solver-only floor for a fill child; the widget ignores it.
  final double? min;

  /// Draw a rule before this child.
  final bool dividerBefore;
}

/// Builds the widget for [content]; `null` content is an empty slot.
Widget buildMixerContent(BuildContext context, MixerContent? content) =>
    switch (content) {
      null => const SizedBox.shrink(),
      WaveformContent() => const WaveformSection(),
      VerticalLanesContent() => _lanes(context),
      DeckContent(:final deckId) => _deck(context, deckId),
      DeckPairContent(:final topId, :final bottomId) => _split(
        context,
        topId,
        bottomId,
      ),
      MixerStripContent(
        :final width,
        :final narrowFourDecks,
        :final crossfaderHeight,
      ) =>
        OverflowBox(
          minWidth: width,
          maxWidth: double.infinity,
          child: RepaintBoundary(
            child: MixerStrip(
              narrowFourDecks: narrowFourDecks,
              crossfaderHeight: crossfaderHeight,
            ),
          ),
        ),
      CrossfaderContent(:final height) => CrossfaderPanel(height: height),
      LibraryContent() => const LibraryPanel(),
      GroupContent(:final axis, :final children) => _group(
        context,
        axis,
        children,
      ),
    };

/// Whether the deck cards in this column paint the 1px border against the
/// mixer / waveform column next to them. Off for the outer window edge.
class DeckBorderScope extends InheritedWidget {
  const new({
    required this.borderLeft,
    required this.borderRight,
    required super.child,
    super.key,
  });

  final bool borderLeft;
  final bool borderRight;

  static DeckBorderScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeckBorderScope>();

  @override
  bool updateShouldNotify(DeckBorderScope oldWidget) =>
      borderLeft != oldWidget.borderLeft ||
      borderRight != oldWidget.borderRight;
}

Widget _deck(BuildContext context, int deckId) {
  final theme = context.theme;
  final border = DeckBorderScope.maybeOf(context);
  Widget child = RepaintBoundary(
    key: ValueKey('deck-$deckId'),
    child: DeckPanel(
      deckId: deckId,
      label: deckDisplayLabel(deckId),
      accent: deckAccentFor(deckId)!,
    ),
  );
  if (border == null || (!border.borderLeft && !border.borderRight)) {
    return child;
  }
  final side = BorderSide(
    color: theme.colors.border,
    width: theme.style.borderWidth,
  );
  return DecoratedBox(
    key: ValueKey('deck-border-$deckId'),
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border(
        left: border.borderLeft ? side : BorderSide.none,
        right: border.borderRight ? side : BorderSide.none,
      ),
    ),
    child: child,
  );
}

/// One vertical lane per deck, side by side, split by hairlines.
Widget _lanes(BuildContext context) {
  final theme = context.theme;
  final settings = ProviderScope.containerOf(context)
      .read(appSettingsProvider)
      .value;
  final numDecks = settings?.numDecks ?? 2;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var deckId = 0; deckId < numDecks; deckId++) ...[
        if (deckId > 0)
          MDivider(
            axis: Axis.vertical,
            padding: EdgeInsets.zero,
            color: theme.colors.border,
          ),
        Expanded(
          child: RepaintBoundary(
            key: ValueKey('wave-lane-$deckId'),
            child: VerticalWaveformLane(deckId: deckId),
          ),
        ),
      ],
    ],
  );
}

/// Two decks stacked in one column, split by the 5px divider strip. At the
/// preferred 560px row the upper deck is 278, the strip 5 and the lower 277;
/// the top pane rounds up to a whole device pixel so the split never
/// antialiases across two rows.
Widget _split(BuildContext context, int topId, int bottomId) {
  final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1;
  return LayoutBuilder(
    builder: (_, constraints) {
      final remaining = math.max(
        0.0,
        constraints.maxHeight - MixerPaneMetrics.dividerStrip,
      );
      final half = remaining / 2;
      final snapped = (half * dpr).ceilToDouble() / dpr;
      final topHeight = snapped.clamp(0.0, remaining);
      return Column(
        children: [
          SizedBox(height: topHeight, child: _deck(context, topId)),
          MixerDividerStrip(
            key: ValueKey('deck-split-$topId'),
            keyPrefix: 'deck-split-$topId',
          ),
          Expanded(child: _deck(context, bottomId)),
        ],
      );
    },
  );
}

Widget _group(BuildContext context, Axis axis, List<MixerGroupChild> children) {
  final horizontal = axis == Axis.horizontal;
  return Flex(
    direction: axis,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final child in children) ...[
        if (child.dividerBefore)
          MDivider(
            axis: horizontal ? Axis.vertical : Axis.horizontal,
            padding: EdgeInsets.zero,
            color: context.theme.colors.border,
          ),
        if (child.fill)
          Expanded(child: buildMixerContent(context, child.content))
        else if (child.extent case final extent?)
          SizedBox(
            height: horizontal ? null : extent,
            width: horizontal ? extent : null,
            child: buildMixerContent(context, child.content),
          )
        else
          buildMixerContent(context, child.content),
      ],
    ],
  );
}
