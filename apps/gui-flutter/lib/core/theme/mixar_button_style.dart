import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

enum MixarButtonVariant {
  primary,
  secondary,

  /// Soft primary tint + primary border/text — the active-toggle look
  /// (mirrors the transport play button).
  tonal,

  outline,
  ghost,
  destructive,
}

enum MixarButtonSize { xs, sm, md }

enum MixarButtonDensity {
  /// Deck / mixer chrome — slightly tighter type.
  mixer,

  /// Settings, library, shell, dialogs.
  app,
}

/// Content insets the regular `sm` app button uses around its label. Callers
/// that keep an existing button's box while switching it to the icon
/// construction pass this explicitly, so the two stay in step.
const mixarAppSmContentPadding = EdgeInsets.symmetric(
  horizontal: 10,
  vertical: 9,
);

/// Content insets the regular mixer `xs` button uses around its label.
const mixarMixerXsContentPadding = EdgeInsets.symmetric(
  horizontal: 7,
  vertical: 6,
);

@immutable
class MixarButtonLook {
  const new({
    required this.decoration,
    required this.foreground,
    required this.textStyle,
    required this.iconSize,
    required this.contentConstraints,
    required this.contentPadding,
    required this.iconPadding,
    required this.contentSpacing,
    required this.showFocusOutline,
    required this.focusColor,
  });

  final BoxDecoration decoration;
  final Color foreground;
  final TextStyle textStyle;
  final double iconSize;
  final BoxConstraints contentConstraints;
  final EdgeInsetsGeometry contentPadding;
  final EdgeInsetsGeometry iconPadding;
  final double contentSpacing;
  final bool showFocusOutline;
  final Color focusColor;
}

/// Desktop-parity button look from [MixarThemeData].
MixarButtonLook resolveMixarButtonLook({
  required MixarThemeData theme,
  required MixarButtonVariant variant,
  required MixarButtonSize size,
  required MixarButtonDensity density,
  required MTappableState state,
  required bool icon,
  EdgeInsetsGeometry? padding,
  Color? backgroundColor,
  BorderRadius? borderRadius,
}) {
  final colors = theme.colors;
  final style = theme.style;
  final light = colors.brightness == Brightness.light;
  // Every labelled button wears the full pill; `size` only changes its
  // height. Icon buttons paint a circle instead and ignore this.
  final radius = borderRadius ?? style.borderRadius.pill;
  // Tonal active/hover is carried by the accent ring and text, so both (and
  // the disabled text, which lands on the same colour) share one value.
  final tonalAccent = state.disabled
      ? colors.disable(colors.primary)
      : colors.primary;

  final (
    Color fill,
    Color? border,
    Color fg,
    Color disabledFg,
  ) = switch (variant) {
    MixarButtonVariant.primary => (
      // Hover reads `primaryHover`, not `colors.hover(primary)`: lightening a
      // dark light-theme fill washes the white label down to 2.95:1.
      _fill(
        colors.primary,
        colors.primaryHover,
        colors.disable(colors.primary),
        state,
      ),
      null,
      state.disabled
          ? colors.disable(colors.primaryForeground)
          : colors.primaryForeground,
      colors.disable(colors.primaryForeground),
    ),
    MixarButtonVariant.secondary => (
      _fill(
        colors.secondary,
        colors.hover(colors.secondary),
        colors.disable(colors.secondary),
        state,
      ),
      null,
      state.disabled
          ? colors.disable(colors.secondaryForeground)
          : colors.secondaryForeground,
      colors.disable(colors.secondaryForeground),
    ),
    MixarButtonVariant.tonal => (
      // The fill stays constant across idle/hover/press/selected: `hover()`
      // lightens the dark-theme tint until primary text falls to 3.26:1, so
      // the accent ring and text carry the active/hover state instead.
      _fill(
        colors.primaryTint,
        colors.primaryTint,
        colors.disable(colors.primaryTint),
        state,
      ),
      tonalAccent,
      tonalAccent,
      tonalAccent,
    ),
    MixarButtonVariant.destructive => (
      _fill(
        colors.destructive.withValues(alpha: light ? 0.1 : 0.2),
        colors.destructive.withValues(alpha: light ? 0.2 : 0.3),
        colors.destructive.withValues(alpha: light ? 0.05 : 0.1),
        state,
      ),
      null,
      state.disabled
          ? colors.destructive.withValues(alpha: 0.5)
          : colors.destructive,
      colors.destructive.withValues(alpha: 0.5),
    ),
    MixarButtonVariant.outline => (
      _fill(colors.card, colors.secondary, colors.disable(colors.card), state),
      colors.border,
      state.disabled
          ? colors.disable(colors.secondaryForeground)
          : colors.secondaryForeground,
      colors.disable(colors.secondaryForeground),
    ),
    MixarButtonVariant.ghost => (
      // Transparent at rest; the shared translucent hover wash reads on card,
      // secondary, and background surfaces (a solid `muted` fill disappears
      // into the library's `secondary` chrome).
      _fill(
        const Color(0x00000000),
        theme.hoverWash,
        const Color(0x00000000),
        state,
      ),
      null,
      state.disabled
          ? colors.disable(colors.secondaryForeground)
          : colors.secondaryForeground,
      colors.disable(colors.secondaryForeground),
    ),
  };

  final resolvedFill = backgroundColor ?? fill;
  final metrics = _metrics(theme: theme, size: size, density: density);
  final weight = density == MixarButtonDensity.mixer
      ? FontWeight.w600
      : FontWeight.w500;
  final letterSpacing = density == MixarButtonDensity.mixer ? 0.2 : 0.0;

  return MixarButtonLook(
    decoration: BoxDecoration(
      color: resolvedFill,
      border: border == null
          ? null
          : Border.all(color: border, width: style.borderWidth),
      // Single-icon buttons paint a circle; labeled buttons wear the pill
      // radius.
      shape: icon ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: icon ? null : radius,
    ),
    foreground: state.disabled ? disabledFg : fg,
    textStyle: metrics.textStyle.copyWith(
      color: state.disabled ? disabledFg : fg,
      fontWeight: weight,
      height: 1,
      letterSpacing: letterSpacing,
    ),
    iconSize: metrics.iconSize,
    contentConstraints: metrics.contentConstraints,
    contentPadding: padding ?? metrics.contentPadding,
    iconPadding: padding ?? metrics.iconPadding,
    contentSpacing: metrics.contentSpacing,
    showFocusOutline: state.focused && !state.disabled,
    focusColor: colors.primary,
  );
}

Color _fill(Color idle, Color active, Color disabled, MTappableState state) {
  if (state.disabled) {
    return disabled;
  }
  if (state.active) {
    return active;
  }
  return idle;
}

({
  TextStyle textStyle,
  double iconSize,
  BoxConstraints contentConstraints,
  EdgeInsetsGeometry contentPadding,
  EdgeInsetsGeometry iconPadding,
  double contentSpacing,
})
_metrics({
  required MixarThemeData theme,
  required MixarButtonSize size,
  required MixarButtonDensity density,
}) {
  // Forui non-touch desktop metrics.
  final base = switch (size) {
    MixarButtonSize.xs => (
      textStyle: theme.typography.body.xs,
      iconSize: theme.typography.body.sm.fontSize ?? 14,
      contentConstraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      iconPadding: const EdgeInsets.all(5),
      contentSpacing: 4.0,
    ),
    MixarButtonSize.sm => (
      textStyle: theme.typography.body.sm,
      iconSize: theme.typography.body.md.fontSize ?? 16,
      contentConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      contentPadding: mixarAppSmContentPadding,
      iconPadding: const EdgeInsets.all(8),
      contentSpacing: 4.0,
    ),
    MixarButtonSize.md => (
      textStyle: theme.typography.body.sm,
      iconSize: theme.typography.body.md.fontSize ?? 16,
      contentConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      iconPadding: const EdgeInsets.all(10),
      contentSpacing: 6.0,
    ),
  };
  if (density != MixarButtonDensity.mixer || size != MixarButtonSize.xs) {
    return base;
  }
  // Mixer xs: keep height, shave a hair of horizontal padding.
  return (
    textStyle: base.textStyle,
    iconSize: base.iconSize,
    contentConstraints: base.contentConstraints,
    contentPadding: mixarMixerXsContentPadding,
    iconPadding: base.iconPadding,
    contentSpacing: base.contentSpacing,
  );
}
