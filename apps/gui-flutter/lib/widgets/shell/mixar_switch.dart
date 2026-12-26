import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Mixar switch over [ShadSwitch].
class MixarSwitch extends StatelessWidget {
  const new({
    required this.value,
    super.key,
    this.onChanged,
    this.enabled = true,
    this.label,
    this.semanticsLabel,
    this.width,
    this.height,
    this.margin,
    this.thumbColor,
    this.uncheckedTrackColor,
    this.checkedTrackColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final Widget? label;
  final String? semanticsLabel;
  final double? width;
  final double? height;
  final double? margin;
  final Color? thumbColor;
  final Color? uncheckedTrackColor;
  final Color? checkedTrackColor;

  @override
  Widget build(BuildContext context) {
    final switcher = ShadSwitch(
      value: value,
      enabled: enabled && onChanged != null,
      onChanged: onChanged,
      label: label,
      width: width,
      height: height,
      margin: margin,
      thumbColor: thumbColor,
      uncheckedTrackColor: uncheckedTrackColor,
      checkedTrackColor: checkedTrackColor,
    );
    if (semanticsLabel == null) {
      return switcher;
    }
    return Semantics(label: semanticsLabel, toggled: value, child: switcher);
  }
}
