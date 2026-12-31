import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart' show MTappable;
import 'package:gui_flutter/widgets/shell/mixar_button_body.dart';

/// Settings / library / shell / dialog button (Forui visual parity, [MTappable]).
class AppButton extends StatelessWidget {
  const new({
    required this.child,
    this.onPress,
    this.onSecondaryPress,
    this.variant = MixarButtonVariant.primary,
    this.size = MixarSize.md,
    this.selected = false,
    this.mainAxisSize = MainAxisSize.max,
    this.semanticsLabel,
    this.padding,
    this.backgroundColor,
    this.borderRadius,
    this.pressHeight,
    this.shrinkContent = false,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _icon = false;

  const new icon({
    required this.child,
    this.onPress,
    this.onSecondaryPress,
    this.variant = MixarButtonVariant.primary,
    this.size = MixarSize.md,
    this.selected = false,
    this.semanticsLabel,
    this.padding,
    this.backgroundColor,
    this.pressHeight,
    this.shrinkContent = false,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _icon = true,
       borderRadius = null,
       mainAxisSize = MainAxisSize.min;

  final Widget child;
  final VoidCallback? onPress;
  final VoidCallback? onSecondaryPress;
  final MixarButtonVariant variant;
  final MixarSize size;
  final bool selected;
  final MainAxisSize mainAxisSize;
  final String? semanticsLabel;
  final EdgeInsetsGeometry? padding;
  final Color? backgroundColor;

  /// Optional taller press area around the visual pill (library controls use
  /// 48 while looking 36). The visual decoration stays [size]-sized and
  /// centred.
  final double? pressHeight;

  /// Allow the label to shrink inside a constrained row (settings buttons).
  final bool shrinkContent;

  /// Optional focus node for initial focus management.
  final FocusNode? focusNode;

  /// Whether this button asks for focus when first built.
  final bool autofocus;

  /// Overrides the shared pill radius. The shell titlebar passes the theme's
  /// square step so its chrome stays flat. Icon buttons are always circular
  /// and do not expose this parameter.
  final BorderRadius? borderRadius;

  final bool _icon;

  @override
  Widget build(BuildContext context) {
    return MixarButtonBody(
      density: MixarButtonDensity.app,
      variant: variant,
      size: size,
      selected: selected,
      mainAxisSize: mainAxisSize,
      semanticsLabel: semanticsLabel,
      onPress: onPress,
      onSecondaryPress: onSecondaryPress,
      padding: padding,
      backgroundColor: backgroundColor,
      borderRadius: borderRadius,
      pressHeight: pressHeight,
      shrinkContent: shrinkContent,
      focusNode: focusNode,
      autofocus: autofocus,
      icon: _icon,
      child: child,
    );
  }
}
