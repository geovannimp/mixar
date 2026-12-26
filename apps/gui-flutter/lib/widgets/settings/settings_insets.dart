import 'package:flutter/widgets.dart' show BoxConstraints;

/// Width below which Settings switches to its narrow single-column/list
/// layout.
const double kSettingsNarrowBreakpoint = 640;

/// Maximum width of the centred Settings content column.
const double kSettingsContentMaxWidth = 760;

/// Horizontal inset every settings band keeps from the pane edge.
///
/// Wider than the vertical rhythm because the bands run full-bleed: the sides
/// have no outer margin to breathe, so the content needs more room than the
/// top and bottom, which already sit next to another band.
///
/// Shared by the section header above the cards and each card's own content,
/// so titles across the page line up on one left edge.
const double settingsCardSideInset = 24.0;

/// Side inset of the centred content column on wide pages.
const double kSettingsSideInset = settingsCardSideInset;

/// Side inset of the centred content column on narrow pages (<640).
const double kSettingsNarrowSideInset = 16.0;

/// Side inset shared by the Settings content column for a pane [width].
double settingsSideInsetFor(double width) => width < kSettingsNarrowBreakpoint
    ? kSettingsNarrowSideInset
    : kSettingsSideInset;

/// Max-width constraint for the centred Settings content column.
const BoxConstraints kSettingsContentColumnConstraints = BoxConstraints(
  maxWidth: kSettingsContentMaxWidth,
);
