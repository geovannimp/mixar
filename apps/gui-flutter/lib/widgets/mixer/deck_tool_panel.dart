import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Smallest touch target every deck tool control keeps.
const double kDeckToolTouchTarget = 48;

/// Below this width the tool's icon buttons move onto their own line so the
/// labelled control above them keeps its text.
const double kDeckToolStackWidth = 200;

/// Two 48 dp buttons plus their gap. Below this a pair stacks vertically, one
/// per line, so a four-deck pane's 49 px control area still fits them.
const double kDeckToolUltraNarrowWidth = 104;

/// Short performance panes tighten the wide form's spacing so its last row
/// stays in the first viewport (and the scroll view only handles the rest).
const double kDeckToolShortHeight = 260;

enum DeckToolLayout { wide, stacked, ultra }

/// Picks the deck tool form from the width available to its content.
///
/// `wide` keeps icon buttons beside the labelled control, `stacked` puts them
/// on a row underneath it, and `ultra` stacks each icon on its own line.
DeckToolLayout deckToolLayoutFor(double groupWidth) {
  if (groupWidth < kDeckToolUltraNarrowWidth) {
    return DeckToolLayout.ultra;
  }
  if (groupWidth < kDeckToolStackWidth) {
    return DeckToolLayout.stacked;
  }
  return DeckToolLayout.wide;
}

/// Sizing rules shared by every deck tool panel.
///
/// The forms and gaps are derived once so the Grid and Loop tabs cannot drift
/// apart, and a short wide pane tightens its spacing to keep its last row in
/// the first viewport.
class DeckToolMetrics {
  const new({
    required this.layout,
    required this.wide,
    required this.ultra,
    required this.short,
    required this.labelGap,
    required this.sectionGap,
    required this.groupGap,
    required this.padding,
  });

  final DeckToolLayout layout;
  final bool wide;
  final bool ultra;
  final bool short;

  /// Gap between a group's caption and its controls.
  final double labelGap;

  /// Gap between the tool's tab caption and its first group.
  final double sectionGap;

  /// Gap between the tool's groups.
  final double groupGap;

  /// Outer padding, tight enough for a four-deck pane's control area.
  final EdgeInsets padding;
}

/// Resolves the shared sizing rules from the panel's own constraints.
///
/// [railOnRight] flips the horizontal padding toward the performance tab rail
/// while keeping the same total width.
DeckToolMetrics deckToolMetricsOf(
  BoxConstraints constraints, {
  bool railOnRight = false,
}) {
  final layout = deckToolLayoutFor(constraints.maxWidth - 32);
  final wide = layout == DeckToolLayout.wide;
  final ultra = layout == DeckToolLayout.ultra;
  final short =
      wide &&
      constraints.hasBoundedHeight &&
      constraints.maxHeight < kDeckToolShortHeight;
  final vertical = wide ? (short ? 4.0 : 16.0) : 8.0;
  // Ultra-narrow keeps 4 px on both sides so a single 48 dp target fits the
  // four-deck pane's 49 px control area. Otherwise the rail side takes 8 px
  // and the outer side 24 px, preserving the 32 px total.
  final leading = ultra ? 4.0 : (railOnRight ? 24.0 : 8.0);
  final trailing = ultra ? 4.0 : (railOnRight ? 8.0 : 24.0);
  return DeckToolMetrics(
    layout: layout,
    wide: wide,
    ultra: ultra,
    short: short,
    labelGap: short ? 0 : (wide ? 6 : 2),
    sectionGap: short ? 2 : (wide ? 12 : 8),
    groupGap: short ? 2 : (wide ? 12 : 8),
    padding: EdgeInsets.fromLTRB(leading, vertical, trailing, vertical),
  );
}

/// Neutral bordered surface both deck tool tabs sit on.
BoxDecoration deckToolSurfaceDecoration(BuildContext context) {
  final theme = context.theme;
  return BoxDecoration(
    border: Border.all(color: theme.colors.border),
    borderRadius: theme.style.borderRadius.md,
    color: theme.colors.background.withValues(alpha: 0.8),
  );
}

/// Pads, width-limits and scroll-wraps a tool panel's [child].
///
/// The width cap keeps the wide form readable in a tall pane, and the scroll
/// area is the fallback that stops a short pane from clipping the last row.
Widget deckToolFrame({
  required DeckToolMetrics metrics,
  required Key scrollKey,
  required Widget child,
}) {
  return Padding(
    padding: metrics.padding,
    child: DeckToolScrollArea(
      center: metrics.wide,
      scrollKey: scrollKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: child,
      ),
    ),
  );
}

/// Picks the arrangement matching [layout]'s three forms.
Widget deckToolArrangement({
  required DeckToolLayout layout,
  required Widget wide,
  required Widget stacked,
  required Widget ultra,
}) {
  return switch (layout) {
    DeckToolLayout.wide => wide,
    DeckToolLayout.stacked => stacked,
    DeckToolLayout.ultra => ultra,
  };
}

/// Arrangement shared by every two-icon group.
///
/// The wide form flanks [center] with its icons; stacked puts the pair on a row
/// underneath it; ultra stacks each icon on its own line.
Widget deckToolIconPair({
  required DeckToolLayout layout,
  required Widget leading,
  required Widget center,
  required Widget trailing,
}) {
  return deckToolArrangement(
    layout: layout,
    wide: Row(
      children: [
        leading,
        const SizedBox(width: 8),
        Expanded(child: center),
        const SizedBox(width: 8),
        trailing,
      ],
    ),
    stacked: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        center,
        const SizedBox(height: 8),
        Row(children: [leading, const Spacer(), trailing]),
      ],
    ),
    ultra: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        center,
        const SizedBox(height: 8),
        Center(child: leading),
        const SizedBox(height: 8),
        Center(child: trailing),
      ],
    ),
  );
}

/// Small, wide-tracked caption above the tool's groups (for example "Grid").
TextStyle deckToolSectionStyle(BuildContext context) {
  final theme = context.theme;
  return theme.typography.body.xs.copyWith(
    color: theme.colors.mutedForeground,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.4,
  );
}

/// Label style for one group of controls (for example "Tempo").
TextStyle deckToolGroupStyle(BuildContext context) {
  final theme = context.theme;
  return theme.typography.body.xs.copyWith(
    color: theme.colors.mutedForeground,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
  );
}

/// Label style for a labelled action button.
TextStyle deckToolActionStyle(BuildContext context) {
  return context.theme.typography.body.sm.copyWith(fontWeight: FontWeight.w700);
}

/// Group caption with the tool's spacing beneath it.
Widget deckToolGroupLabel(
  BuildContext context,
  String label, {
  double bottom = 6,
}) => Padding(
  padding: EdgeInsets.only(bottom: bottom),
  child: Text(label, style: deckToolGroupStyle(context)),
);

/// 48 dp icon action with a tooltip and semantics label.
///
/// [onPress] is nullable so callers gate disabled controls themselves.
Widget deckToolIconAction({
  required String tip,
  required IconData icon,
  required VoidCallback? onPress,
}) {
  return SizedBox.square(
    dimension: kDeckToolTouchTarget,
    child: AppTooltip(
      tip: tip,
      child: MixerButton.icon(
        variant: .outline,
        size: .sm,
        semanticsLabel: tip,
        onPress: onPress,
        child: Icon(icon, size: 18),
      ),
    ),
  );
}

/// 48 dp labelled action that wraps its label instead of overflowing.
///
/// MixerButton lays its label out in a Row, which gives children an unbounded
/// width. A fixed text width lets the label wrap, and narrow actions drop
/// their horizontal insets so whole words stay readable. [onPress] is nullable
/// so callers gate disabled controls themselves.
Widget deckToolLabelledAction({
  required String label,
  required VoidCallback? onPress,
  String? semanticsLabel,
  MixarButtonVariant variant = MixarButtonVariant.outline,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final padding = EdgeInsets.symmetric(
        horizontal: constraints.maxWidth < 140 ? 2 : 10,
        vertical: 12,
      );
      final textWidth = constraints.hasBoundedWidth
          ? (constraints.maxWidth - padding.horizontal).clamp(
              0.0,
              double.infinity,
            )
          : null;
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kDeckToolTouchTarget),
        child: MixerButton(
          variant: variant,
          size: .sm,
          padding: padding,
          semanticsLabel: semanticsLabel,
          onPress: onPress,
          child: SizedBox(
            width: textWidth,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: deckToolActionStyle(context),
            ),
          ),
        ),
      );
    },
  );
}

/// Scroll fallback shared by the deck tool tabs.
///
/// A short pane's height is not guaranteed to fit every form, so the content
/// always gets a scroll path; the thumb stays hidden when there is nothing to
/// scroll. [center] centres short content (the wide form) instead of pinning it
/// to the top, and [scrollKey] lets callers keep an existing test/scroll key.
class DeckToolScrollArea extends StatefulWidget {
  const new({
    required this.center,
    required this.child,
    this.scrollKey,
    super.key,
  });

  /// Centres short content instead of pinning it to the top.
  final bool center;
  final Widget child;
  final Key? scrollKey;

  @override
  State<DeckToolScrollArea> createState() => _DeckToolScrollAreaState();
}

class _DeckToolScrollAreaState extends State<DeckToolScrollArea> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // The panel height is not guaranteed: wide forms are taller than a
        // short four-deck pane too. Always leave a scroll path and show the
        // thumb (it stays hidden when there is nothing to scroll).
        final minHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 0.0;
        return RawScrollbar(
          controller: _controller,
          thumbVisibility: true,
          interactive: true,
          child: SingleChildScrollView(
            key: widget.scrollKey ?? const ValueKey('deck-tool-scroll'),
            controller: _controller,
            physics: mixarScrollPhysics(context),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: widget.center ? Center(child: widget.child) : widget.child,
            ),
          ),
        );
      },
    );
  }
}
