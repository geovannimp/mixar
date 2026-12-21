import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Border radius scale — square chrome, a soft [dialog] corner, and [pill] for
/// buttons, status chips, and deck toggles.
@immutable
class MixarBorderRadius {
  const new({
    this.xs2 = BorderRadius.zero,
    this.xs = BorderRadius.zero,
    this.sm = BorderRadius.zero,
    this.md = BorderRadius.zero,
    this.lg = BorderRadius.zero,
    this.xl = BorderRadius.zero,
    this.xl2 = BorderRadius.zero,
    this.xl3 = BorderRadius.zero,
    this.dialog = const BorderRadius.all(Radius.circular(12)),
    this.pill = const BorderRadius.all(Radius.circular(100)),
  });

  final BorderRadius xs2;
  final BorderRadius xs;
  final BorderRadius sm;
  final BorderRadius md;
  final BorderRadius lg;
  final BorderRadius xl;
  final BorderRadius xl2;
  final BorderRadius xl3;

  /// Shared by the dialog shell and its clipped content.
  final BorderRadius dialog;

  final BorderRadius pill;
}

/// Shared control-size palette used by buttons, fields, selects and other
/// touch-sized controls.
enum MixarSize { xs, sm, md, lg, xl }

/// Minimum heights for the [MixarSize] steps.
@immutable
class MixarSizes {
  const new({
    this.xs = 24,
    this.sm = 32,
    this.md = 36,
    this.lg = 44,
    this.xl = 48,
  });

  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;

  /// Minimum height for [size].
  double height(MixarSize size) => switch (size) {
    MixarSize.xs => xs,
    MixarSize.sm => sm,
    MixarSize.md => md,
    MixarSize.lg => lg,
    MixarSize.xl => xl,
  };
}

/// Vertical inset that centres one line of [style] inside a control whose
/// minimum height is [height], with a [borderWidth] stroke on each side.
///
/// The text layout rounds a fractional line height up to whole pixels; that
/// rounding difference is trimmed from both sides so the outer box lands on
/// its palette height. Clamped at zero so a tall or scaled line never pulls
/// the inset negative; the outer control grows instead of clipping.
double mixarTextControlVerticalPadding(
  double height,
  TextStyle style, {
  double borderWidth = 0,
}) {
  final fontSize = style.fontSize ?? 14;
  final lineHeight = fontSize * (style.height ?? 1.2);
  final renderedLineHeight = lineHeight.ceilToDouble();
  final inset =
      (height - 2 * borderWidth - lineHeight) / 2 -
      (renderedLineHeight - lineHeight) / 2;
  return inset > 0 ? inset : 0;
}

/// Horizontal inset shared by text fields and selects at each [MixarSize].
double mixarFieldHorizontalInset(MixarSize size) => switch (size) {
  MixarSize.xs => 8,
  MixarSize.sm => 10,
  MixarSize.md => 12,
  MixarSize.lg => 14,
  MixarSize.xl => 16,
};

/// Chrome tokens that aren't colors or type.
@immutable
class MixarStyle {
  const new({
    this.borderRadius = const MixarBorderRadius(),
    this.borderWidth = 1,
    this.sizes = const MixarSizes(),
  });

  final MixarBorderRadius borderRadius;
  final double borderWidth;
  final MixarSizes sizes;
}
