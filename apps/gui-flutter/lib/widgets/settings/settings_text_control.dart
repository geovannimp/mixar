import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_row_control.dart';

/// A text value that behaves as a responsive row control (ellipsis capped at
/// [maxWidth], wraps below the row text under 560 when wider than half).
class SettingsTextControl extends StatelessWidget with SettingsRowControl {
  const new({
    required this.text,
    required this.style,
    super.key,
    this.maxWidth,
    this.textAlign = TextAlign.right,
    this.maxLines = 1,
  });

  final String text;
  final TextStyle style;
  final double? maxWidth;
  final TextAlign textAlign;
  final int maxLines;

  @override
  double preferredWidthFor(BuildContext context) {
    final measured = settingsTextWidth(context, text, style);
    final cap = maxWidth;
    return cap == null ? measured : math.min(measured, cap);
  }

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: style,
    );
    final cap = maxWidth;
    if (cap == null) {
      return label;
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: cap),
      child: label,
    );
  }
}
