import 'package:gui_flutter/core/theme/mixar_style.dart';

/// Slots in the mixer page's main pane stack, top to bottom.
enum MixerMainSlot { top, content, bottom }

/// Slots in the content row, left to right.
enum MixerContentSlot { left, center, right }

/// Pane ids for the two stacks; the page's controllers key their entries by
/// these, the widget's builders switch on them.
abstract final class MixerPaneIds {
  static const top = 'mixer.top';
  static const content = 'mixer.content';
  static const bottom = 'mixer.bottom';
  static const left = 'mixer.left';
  static const center = 'mixer.center';
  static const right = 'mixer.right';
}

/// Spacing vocabulary shared by the rectangles, the solver and the plan.
///
/// There is no separate deck gutter: the mixer's own width reaches the deck
/// card borders, and its 1px dividers are painted on the deck edge. No other
/// module hardcodes these.
abstract final class MixerPaneMetrics {
  /// Hairline width used by a divider inside a slot group.
  static const double dividerLine = 1;

  /// Five-pixel divider strip between the waveform band, the deck row and the
  /// library (or between stacked deck pairs): 1px border, 3px secondary fill,
  /// 1px border.
  static const double dividerStrip = 5;

  /// Width of the four-deck mixer on a content row narrower than
  /// [narrowFourDeckBreakpoint].
  static const double narrowFourDeckBreakpoint = 1280;

  // Mixer widths, without any external gutter.
  static const double mixerWidthTwoNoMeters = 276;
  static const double mixerWidthTwo = 300;
  static const double mixerWidthTwoStereo = 310;
  static const double mixerWidthFour = 500;
  static const double mixerWidthFourNarrow = 424;

  // Mixer column widths.
  static const double eqColumnWidthTwo = 60;
  static const double eqColumnWidthFour = 58;
  static const double eqColumnWidthFourNarrow = 48;
  static const double volumeColumnWidthTwo = 56;
  static const double volumeColumnWidthFour = 48;
  static const double volumeColumnWidthFourNarrow = 40;

  /// Gap either side of the meter bank (16px when the bank is hidden).
  static const double meterSideGap = 8;
  static const double noMeterGap = 16;

  static const MixarSizes _controlSizes = MixarSizes();

  /// Two-deck Cue/Play area: a [MixarSize.lg] row with 7px above and below,
  /// the 1px divider overlay sitting inside the top gap. The 2-deck crossfader
  /// is structurally the same height so both start at the same line.
  static double get deckTransportButtonHeight =>
      _controlSizes.height(MixarSize.lg);
  static double get deckTransportRowHeightNarrow =>
      _controlSizes.height(MixarSize.md);
  static const double deckTransportRowGap = 7;
  static const double deckTransportRowSideInset = 10;
  static const double deckTransportRowSpacing = 8;
  static double get deckTransportAreaTwo =>
      deckTransportButtonHeight + deckTransportRowGap * 2;
  static double get deckTransportAreaNarrow =>
      deckTransportRowHeightNarrow + deckTransportRowGap * 2;

  /// Row-mode breakpoint budget keeps the approved frame layout boundaries:
  /// shrinking the row buttons must not flip short wide decks from round tiles
  /// to a row.
  static const double deckTransportRowBreakHeightWide = 64;
  static const double deckTransportRowBreakHeightNarrow = 54;

  /// Round Cue/Play buttons beside the tools when the row does not fit.
  static const double deckTransportCompactDiameterWide = 64;
  static const double deckTransportCompactDiameterNarrow = 68;
  static const double deckTransportCompactGapWide = 6;
  static const double deckTransportCompactGapNarrow = 8;
  static const double deckTransportCompactSideInsetWide = 8;
  static const double deckTransportCompactSideInsetNarrow = 4;

  /// Panel space worth keeping before the transport goes to its bottom row.
  static const double deckMinStackedPanelHeight = 150;
  static const double deckMinCompactPanelWidth = 120;
  static const double deckMinCompactButtonDiameter = 48;

  // Deck layout breakpoints and sizes.
  static const double deckWideMinWidth = 480;
  static const double deckTallMinHeight = 340;

  static const double deckTitleRowWideTall = 64;
  static const double deckTitleRowWideShort = 44;
  static const double deckTitleRowNarrowTall = 48;
  static const double deckTitleRowNarrowShort = 44;

  static const double deckOverviewWideTall = 36;
  static const double deckOverviewWideShort = 28;
  static const double deckOverviewNarrowTall = 24;
  static const double deckOverviewNarrowShort = 24;

  static const double deckTempoRailWideTall = 88;
  static const double deckTempoRailWideShort = 80;
  static const double deckTempoBarNarrowTall = 40;
  static const double deckTempoBarNarrowShort = 36;

  static const double deckToolRailWideTall = 48;
  static const double deckToolRailWideShort = 40;
  static const double deckToolRailNarrowTall = 40;
  static const double deckToolRailNarrowShort = 34;

  static const double deckToolButtonWideTall = 40;
  static const double deckToolButtonWideShort = 40;
  static const double deckToolButtonNarrowTall = 40;
  static const double deckToolButtonNarrowShort = 34;

  static const double deckPadSelectWideTall = 36;
  static const double deckPadSelectWideShort = 32;
  static const double deckPadSelectNarrowTall = 32;
  static const double deckPadSelectNarrowShort = 28;

  /// Tool rail and pad header/tool sizes shared by the performance panels.
  static const double deckToolIconSize = 18;
  static const double deckPadInsetWide = 8;
  static const double deckPadInsetNarrow = 6;
  static const double deckPadSettingsGap = 6;
  static const double deckPadSettingsIconSize = 18;
  static const double deckPadSelectHorizontalInset = 14;

  /// Loop panel rows and buttons.
  static const double deckLoopRowHeightWide = 52;
  static const double deckLoopRowHeightNarrow = 48;
  static const double deckLoopGapWide = 8;
  static const double deckLoopGapNarrow = 6;
  static const double deckLoopIconSize = 16;
  static const double deckLoopLabelSize = 16;

  /// Beat-grid panel rows and captions.
  static const double deckGridRowHeight = 48;
  static const double deckGridEndButtonWidth = 56;
  static const double deckGridMaxWidth = 420;
  static const double deckGridHorizontalInset = 6;
  static const double deckGridCaptionHeight = 16;
  static const double deckGridCaptionGap = 4;
  static const double deckGridGroupGap = 16;
  static const double deckGridRowGap = 8;
  static const double deckGridMinRowHeight = 24;
  static const double deckGridIconSize = 20;
  static const double deckGridValueSize = 16;

  static const double deckOptionsPillWidthTall = 200;
  static const double deckOptionsPillWidthShort = 164;
  static const double deckOptionsPillHeight = 32;
  static const double deckOptionsPillPadding = 2;
  static const double deckOptionsPillSegmentHeight = 28;
  static const double deckOptionsNarrowButtonHeight = 28;
  static const double deckOptionsNarrowPressHeight = 48;
  static const double deckOptionsNarrowButtonPadding = 9;
  static const double deckOptionsSummaryGap = 6;
  static const double deckOptionsSummaryChevronSize = 12;
  static const double deckOptionsSummaryIconSize = 14;
  static const double deckOptionsMenuWidth = 290;
  static const int deckOptionsMenuRowCount = 6;
  static const double deckOptionsMenuRowHeight = 48;
  static const double deckOptionsMenuVerticalPadding = 2;
  static const double deckOptionsMenuHeight =
      deckOptionsMenuRowHeight * deckOptionsMenuRowCount +
      deckOptionsMenuVerticalPadding * 2;
  static const double deckOptionsMenuRowHorizontalPadding = 16;
  static const double deckOptionsMenuCheckSize = 18;
  static const double deckOptionsMenuEdgeInset = 8;
  static const double deckOptionsMenuAnchorGap = 4;
  static const double deckKeyLockWidth = 64;
  static const double deckKeyLockHeight = 32;
  static const double deckKeyLockGap = 6;
  static const double deckKeyLockIconSize = 14;
  static const double deckOptionsGap = 8;
  static const double deckOptionsEdgeInset = 10;
  static const double deckTitleMinWidth = 56;
  static const double deckTitleHorizontalInset = 10;
  static const double deckTitleControlGap = 8;
  static const double deckTitleLineGap = 1;
  static const double deckNarrowSubtitleGap = 5;
  static const double deckCoverEjectSize = 18;
  static const double deckCoverEjectHitSize = 32;
  static const double deckCoverEjectInset = 2;
  static const double deckCoverEjectIconSize = 10;
  static const double deckOverviewRemainingWideWidth = 84;
  static const double deckOverviewRemainingNarrowWidth = 64;
  static const double deckOverviewTotalWidth = 48;
  static const double deckOverviewTrailingInset = 8;
  static const double deckSyncButtonHeight = 32;
  static const double deckSyncBarWidth = 56;
  static const double deckRangeBarWidth = 44;
  static const double deckRangeRailWidth = 56;
  static const double deckRangeRailHeight = 30;
  static const double deckTempoRailSideInset = 8;
  static const double deckTempoRailTopInset = 8;
  static const double deckTempoReadoutHeight = 24;
  static const double deckTempoLineGap = 1;
  static const double deckTempoPitchHeight = 16;
  static const double deckTempoPitchSyncGap = 5;
  static const double deckTempoSyncFaderGap = 8;
  static const double deckTempoFaderWidth = 60;
  static const double deckTempoFaderRangeGap = 4;
  static const double deckTempoRangeBottomGap = 8;
  static const double deckTempoBarFaderHeight = 30;
  static const double deckTempoBarOuterPadding = 8;
  static const double deckTempoBarMixerPadding = 10;
  static const double deckTempoBarSyncGap = 2;
  static const double deckTempoBarGap = 8;

  /// Crossfader area height, matching the 2-deck Cue/Play area. Narrow decks
  /// use the [MixarSize.md] narrow transport row; wide decks use [MixarSize.lg].
  static double get crossfaderHeightTwo => deckTransportAreaTwo;
  static double get crossfaderHeightTwoNarrow => deckTransportAreaNarrow;
  static const double crossfaderHeightFour = 56;
  static const double crossfaderAssignButton = 44;
  static const double crossfaderEdgeInset = 8;
  static const double crossfaderGap = 6;
  static const double crossfaderFaderHeight = 34;
  static const double crossfaderGripWidth = 16;
  static const double crossfaderGripHeight = 30;
  static const double crossfaderAssignTextSize = 16;
  static const double crossfaderAssignIconSize = 14;

  /// Mixer control sizes.
  static const double knobDialSize = 44;
  static const double knobLabelHeight = 14;
  static const double knobLabelGap = 3;
  static const double knobLabelFontSize = 12;
  static const double knobHeight = 62;
  static const double knobPitch = 78;
  static const double columnFooterHeight = 36;
  static const double gainToFaderGap = 10;
  static const double faderToFooterGap = 6;
  static const double faderLaneWidth = 6;
  static const double faderGripWidth = 34;
  static const double faderGripHeight = 16;

  /// Level meter geometry: twelve 5px segments with a 1px gap.
  static const int meterSegments = 12;
  static const double meterSegmentHeight = 5;
  static const double meterSegmentGap = 1;
  static const double meterHeight =
      meterSegments * meterSegmentHeight +
      (meterSegments - 1) * meterSegmentGap;
  static const double meterMonoWidth = 8;
  static const double meterStereoWidthTwo = 5;
  static const double meterStereoWidthFour = 4;
  static const double meterDeckGap = 3;

  /// Waveform band's starting height.
  static const double bandDefault = 160;

  /// Waveform band's floor; below it the band hides.
  static const double bandMin = 110;

  /// Fewest pixels a docked library is worth; under it the library moves to
  /// the drawer.
  static const double libraryMin = 100;

  /// Content row height the layout aims for, two and four decks.
  static const double contentPreferredTwo = 410;
  static const double contentPreferredFour = 560;

  /// Content row height the layout accepts before the band yields.
  static const double contentFloorTwo = 300;
  static const double contentFloorFour = 380;

  /// Centre column thickness for the middle waveform positions.
  static const double laneWidthTwo = 320;
  static const double laneWidthFour = 388;

  /// Whether four decks use the narrow mixer on a content row of [rowWidth].
  static bool usesNarrowFourDeckMixer({
    required bool fourDecks,
    required double rowWidth,
  }) => fourDecks && rowWidth < narrowFourDeckBreakpoint;

  /// Mixer strip width for one layout, including its own background.
  static double mixerWidth({
    required bool fourDecks,
    required bool meters,
    bool mono = true,
    bool narrow = false,
  }) {
    if (fourDecks) {
      return narrow ? mixerWidthFourNarrow : mixerWidthFour;
    }
    if (!meters) {
      return mixerWidthTwoNoMeters;
    }
    return mono ? mixerWidthTwo : mixerWidthTwoStereo;
  }

  static double eqColumnWidth({required bool fourDecks, bool narrow = false}) =>
      !fourDecks
      ? eqColumnWidthTwo
      : narrow
      ? eqColumnWidthFourNarrow
      : eqColumnWidthFour;

  static double volumeColumnWidth({
    required bool fourDecks,
    bool narrow = false,
  }) => !fourDecks
      ? volumeColumnWidthTwo
      : narrow
      ? volumeColumnWidthFourNarrow
      : volumeColumnWidthFour;

  static double crossfaderHeight({
    required bool fourDecks,
    bool narrow = false,
  }) => fourDecks
      ? crossfaderHeightFour
      : narrow
      ? crossfaderHeightTwoNarrow
      : crossfaderHeightTwo;

  static double meterWidth({required bool fourDecks, required bool mono}) =>
      mono
      ? meterMonoWidth
      : fourDecks
      ? meterStereoWidthFour
      : meterStereoWidthTwo;
}
