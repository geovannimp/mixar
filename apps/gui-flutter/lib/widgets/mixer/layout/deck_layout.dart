import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';

/// Width class of one deck pane.
enum DeckWidthClass { narrow, wide }

/// Height class of one deck pane.
enum DeckHeightClass { short, tall }

/// The shared deck layout variant and its sizes, decided from the deck's own
/// constraints: wide from [MixerPaneMetrics.deckWideMinWidth], tall from
/// [MixerPaneMetrics.deckTallMinHeight].
@immutable
class DeckLayout {
  const new({required this.wide, required this.tall});

  // A named constructor would trip `unnecessary_type_name_in_constructor`,
  // so the constraints edge is a static factory function instead.
  // ignore: prefer_constructors_over_static_methods
  static DeckLayout of(BoxConstraints constraints) => DeckLayout(
    wide: constraints.maxWidth >= MixerPaneMetrics.deckWideMinWidth,
    tall: constraints.maxHeight >= MixerPaneMetrics.deckTallMinHeight,
  );

  // See [of] for the static-factory reason.
  // ignore: prefer_constructors_over_static_methods
  static DeckLayout fromSize(Size size) => DeckLayout(
    wide: size.width >= MixerPaneMetrics.deckWideMinWidth,
    tall: size.height >= MixerPaneMetrics.deckTallMinHeight,
  );

  final bool wide;
  final bool tall;

  DeckWidthClass get widthClass =>
      wide ? DeckWidthClass.wide : DeckWidthClass.narrow;
  DeckHeightClass get heightClass =>
      tall ? DeckHeightClass.tall : DeckHeightClass.short;

  double get titleRowHeight => switch ((wide, tall)) {
    (true, true) => MixerPaneMetrics.deckTitleRowWideTall,
    (true, false) => MixerPaneMetrics.deckTitleRowWideShort,
    (false, true) => MixerPaneMetrics.deckTitleRowNarrowTall,
    (false, false) => MixerPaneMetrics.deckTitleRowNarrowShort,
  };

  double get overviewHeight => switch ((wide, tall)) {
    (true, true) => MixerPaneMetrics.deckOverviewWideTall,
    (true, false) => MixerPaneMetrics.deckOverviewWideShort,
    (false, true) => MixerPaneMetrics.deckOverviewNarrowTall,
    (false, false) => MixerPaneMetrics.deckOverviewNarrowShort,
  };

  bool get usesTempoRail => wide;

  double get tempoRailWidth => tall
      ? MixerPaneMetrics.deckTempoRailWideTall
      : MixerPaneMetrics.deckTempoRailWideShort;

  double get tempoBarHeight => tall
      ? MixerPaneMetrics.deckTempoBarNarrowTall
      : MixerPaneMetrics.deckTempoBarNarrowShort;

  double get toolRailWidth => switch ((wide, tall)) {
    (true, true) => MixerPaneMetrics.deckToolRailWideTall,
    (true, false) => MixerPaneMetrics.deckToolRailWideShort,
    (false, true) => MixerPaneMetrics.deckToolRailNarrowTall,
    (false, false) => MixerPaneMetrics.deckToolRailNarrowShort,
  };

  double get toolIconSize => MixerPaneMetrics.deckToolIconSize;

  double get loopIconSize => MixerPaneMetrics.deckLoopIconSize;

  double get loopLabelSize => MixerPaneMetrics.deckLoopLabelSize;

  double get gridIconSize => MixerPaneMetrics.deckGridIconSize;

  double get toolButtonSize => switch ((wide, tall)) {
    (true, true) => MixerPaneMetrics.deckToolButtonWideTall,
    (true, false) => MixerPaneMetrics.deckToolButtonWideShort,
    (false, true) => MixerPaneMetrics.deckToolButtonNarrowTall,
    (false, false) => MixerPaneMetrics.deckToolButtonNarrowShort,
  };

  double get padSelectHeight => switch ((wide, tall)) {
    (true, true) => MixerPaneMetrics.deckPadSelectWideTall,
    (true, false) => MixerPaneMetrics.deckPadSelectWideShort,
    (false, true) => MixerPaneMetrics.deckPadSelectNarrowTall,
    (false, false) => MixerPaneMetrics.deckPadSelectNarrowShort,
  };

  double get padInset => wide
      ? MixerPaneMetrics.deckPadInsetWide
      : MixerPaneMetrics.deckPadInsetNarrow;

  double get loopRowHeight => wide
      ? MixerPaneMetrics.deckLoopRowHeightWide
      : MixerPaneMetrics.deckLoopRowHeightNarrow;

  double get loopGap => wide
      ? MixerPaneMetrics.deckLoopGapWide
      : MixerPaneMetrics.deckLoopGapNarrow;

  double get optionsPillWidth => tall
      ? MixerPaneMetrics.deckOptionsPillWidthTall
      : MixerPaneMetrics.deckOptionsPillWidthShort;

  double get transportRowHeight => wide
      ? MixerPaneMetrics.deckTransportButtonHeight
      : MixerPaneMetrics.deckTransportRowHeightNarrow;

  double get transportBlockHeight =>
      transportRowHeight + MixerPaneMetrics.deckTransportRowGap * 2;

  double get compactDiameter => wide
      ? MixerPaneMetrics.deckTransportCompactDiameterWide
      : MixerPaneMetrics.deckTransportCompactDiameterNarrow;

  double get compactGap => wide
      ? MixerPaneMetrics.deckTransportCompactGapWide
      : MixerPaneMetrics.deckTransportCompactGapNarrow;

  double get compactSideInset => wide
      ? MixerPaneMetrics.deckTransportCompactSideInsetWide
      : MixerPaneMetrics.deckTransportCompactSideInsetNarrow;

  double get overviewRemainingWidth => wide
      ? MixerPaneMetrics.deckOverviewRemainingWideWidth
      : MixerPaneMetrics.deckOverviewRemainingNarrowWidth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeckLayout && other.wide == wide && other.tall == tall;

  @override
  int get hashCode => Object.hash(wide, tall);
}

/// Supplies the deck's shared [DeckLayout] to its descendants.
class DeckLayoutScope extends InheritedWidget {
  const new({required this.layout, required super.child, super.key});

  final DeckLayout layout;

  static DeckLayout? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeckLayoutScope>()?.layout;

  static DeckLayout of(BuildContext context) {
    final layout = maybeOf(context);
    assert(layout != null, 'No DeckLayoutScope found in context');
    return layout!;
  }

  @override
  bool updateShouldNotify(DeckLayoutScope oldWidget) =>
      layout != oldWidget.layout;
}
