import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart' show MixerButton;
import 'package:gui_flutter/widgets/shell/app_button.dart' show AppButton;
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Shared paint/layout for [MixerButton] / [AppButton].
class MixarButtonBody extends StatelessWidget {
  const new({
    required this.density,
    required this.variant,
    required this.size,
    required this.selected,
    required this.mainAxisSize,
    required this.onPress,
    required this.icon,
    required this.child,
    this.shrinkContent = false,
    this.onSecondaryPress,
    this.semanticsLabel,
    this.padding,
    this.backgroundColor,
    this.borderRadius,
    this.pressHeight,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  final MixarButtonDensity density;
  final MixarButtonVariant variant;
  final MixarSize size;
  final bool selected;
  final MainAxisSize mainAxisSize;
  final VoidCallback? onPress;
  final VoidCallback? onSecondaryPress;
  final bool icon;
  final Widget child;

  /// Allow a labelled button's content to shrink inside a constrained row.
  final bool shrinkContent;
  final String? semanticsLabel;
  final EdgeInsetsGeometry? padding;
  final Color? backgroundColor;

  /// Optional press-area height; the visible button stays [size]-sized.
  final double? pressHeight;

  /// Optional corner override; `null` keeps the size-derived radius.
  final BorderRadius? borderRadius;

  /// Optional focus node for initial focus management.
  final FocusNode? focusNode;

  /// Whether this button asks for focus when first built.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MTappable(
      onPress: onPress,
      onSecondaryPress: onSecondaryPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      focusNode: focusNode,
      autofocus: autofocus,
      builder: (context, state) {
        final look = resolveMixarButtonLook(
          theme: theme,
          variant: variant,
          size: size,
          density: density,
          state: state,
          icon: icon,
          padding: padding,
          backgroundColor: backgroundColor,
          borderRadius: borderRadius,
        );
        var content = IconTheme.merge(
          data: IconThemeData(color: look.foreground, size: look.iconSize),
          child: DefaultTextStyle.merge(style: look.textStyle, child: child),
        );
        if (!icon) {
          content = Padding(
            padding: look.contentPadding,
            child: Row(
              mainAxisSize: mainAxisSize,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (shrinkContent) Flexible(child: content) else content,
              ],
            ),
          );
        } else {
          content = Padding(padding: look.iconPadding, child: content);
        }

        Widget box = DecoratedBox(
          decoration: look.decoration,
          child: ConstrainedBox(
            constraints: look.contentConstraints,
            child: Center(widthFactor: 1, heightFactor: 1, child: content),
          ),
        );

        if (look.showFocusOutline) {
          box = DecoratedBox(
            decoration: BoxDecoration(
              shape: look.decoration.shape,
              borderRadius: look.decoration.borderRadius,
              border: Border.all(color: look.focusColor, width: 2),
            ),
            child: box,
          );
        }
        final height = pressHeight;
        if (height != null) {
          box = SizedBox(
            height: height,
            child: Center(child: box),
          );
        }
        return box;
      },
    );
  }
}
