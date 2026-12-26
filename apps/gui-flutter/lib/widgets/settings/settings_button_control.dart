import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/settings/settings_row_control.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';

class SettingsButtonControl extends StatelessWidget with SettingsRowControl {
  const new({
    required this.label,
    required this.onPress,
    super.key,
    this.variant = MixarButtonVariant.primary,
    this.size = MixarSize.md,
    this.backgroundColor,
    this.buttonKey,
  });

  final String label;
  final VoidCallback? onPress;
  final MixarButtonVariant variant;
  final MixarSize size;
  final Color? backgroundColor;

  /// Optional key placed on the inner [AppButton].
  final Key? buttonKey;

  @override
  double preferredWidthFor(BuildContext context) =>
      settingsButtonWidth(context, label: label, size: size);

  @override
  Widget build(BuildContext context) {
    return AppButton(
      key: buttonKey,
      variant: variant,
      size: size,
      mainAxisSize: MainAxisSize.min,
      shrinkContent: true,
      backgroundColor: backgroundColor,
      onPress: onPress,
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
