import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

const double kSettingsRowWrapBreakpoint = 560;

/// Side padding shared by every settings row and full-bleed panel content.
const double kSettingsRowSideInset = 16;

/// Optional contract implemented by controls that sit at the right of a
/// [SettingsRow].
///
/// [preferredWidthFor] reports the actual control width the row compares with
/// half the row under [kSettingsRowWrapBreakpoint]. Controls that keep their
/// place on the right (switches) set [staysTrailing].
mixin SettingsRowControl {
  double? get preferredWidth => null;

  /// Actual width of this control in [context], or `preferredWidth` fallback.
  double? preferredWidthFor(BuildContext context) => preferredWidth;

  bool get staysTrailing => false;

  /// Whether the control spans the row when wrapped below its text.
  bool get fillsWidth => true;
}

/// Measure a single line of styled settings text.
///
/// Mirrors what a [Text] widget actually lays out by merging the inherited
/// [DefaultTextStyle] (which can add letter spacing) under [style].
double settingsTextWidth(BuildContext context, String text, TextStyle style) {
  final inherited = DefaultTextStyle.of(context).style;
  final effective = inherited.merge(style);
  final painter = TextPainter(
    text: TextSpan(text: text, style: effective),
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
    textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Horizontal inset the app button look reserves for its label.
double _buttonHorizontalInset(MixarSize size) => switch (size) {
  MixarSize.xs => 8,
  MixarSize.sm || MixarSize.md => 10,
  MixarSize.lg => 14,
  MixarSize.xl => 16,
};

/// Width a labelled app button actually takes for [label].
double settingsButtonWidth(
  BuildContext context, {
  required String label,
  MixarSize size = MixarSize.md,
}) {
  final theme = context.theme;
  final base = size == MixarSize.xs
      ? theme.typography.body.xs
      : theme.typography.body.sm;
  final style = base.copyWith(
    fontWeight: FontWeight.w500,
    height: 1,
    letterSpacing: 0,
  );
  final painted = settingsTextWidth(context, label, style);
  return math.max(
    theme.style.sizes.height(size),
    painted + _buttonHorizontalInset(size) * 2,
  );
}

/// A horizontal group of controls that behaves as one row control.
class SettingsControlGroup extends StatelessWidget with SettingsRowControl {
  const new({
    required this.children,
    this.preferredWidth,
    this.preferredWidthBuilder,
    this.staysTrailing = false,
    this.fillsWidth = true,
    this.expandChildren = false,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.spacing = 8,
    super.key,
  });

  final List<Widget> children;
  final bool expandChildren;
  final MainAxisAlignment mainAxisAlignment;
  final double spacing;

  /// Optional callback computing the actual group width for a context.
  final double Function(BuildContext context)? preferredWidthBuilder;

  @override
  final double? preferredWidth;

  @override
  double? preferredWidthFor(BuildContext context) =>
      preferredWidthBuilder?.call(context) ?? preferredWidth;

  @override
  final bool staysTrailing;

  @override
  final bool fillsWidth;

  @override
  Widget build(BuildContext context) {
    final measured = preferredWidth != null || preferredWidthBuilder != null;
    final children = [
      for (var i = 0; i < this.children.length; i++) ...[
        if (i > 0) SizedBox(width: spacing),
        if (expandChildren)
          Expanded(child: this.children[i])
        else if (measured)
          Flexible(child: this.children[i])
        else
          this.children[i],
      ],
    ];
    return Row(
      mainAxisSize: expandChildren ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: mainAxisAlignment,
      children: children,
    );
  }
}

/// Pill button size sized to the settings control height (36 desktop, 44 touch).
MixarSize settingsButtonSize() => isDesktopWindow ? MixarSize.md : MixarSize.lg;

/// Whether controls should take the 44-high touch size.
bool get isTouchSettingsHost => !isDesktopWindow;

/// Height of settings controls: 36 on desktop windows, 44 on touch hosts.
double settingsControlHeight() => isDesktopWindow ? 36 : 44;
