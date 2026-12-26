import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_row_control.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Settings row slider: a fixed 240px rail, 6px track, 20px thumb, and the
/// localized value at the right; the total width reserves that value's width.
class SettingsSlider extends StatelessWidget with SettingsRowControl {
  const new({
    required this.value,
    required this.onChanged,
    super.key,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.enabled = true,
    this.defaultValue,
    this.semanticFormatterCallback,
    this.readout,
    this.width,
  });

  static const double railWidth = 240;
  static const double readoutGap = 10;
  static const double minReadoutWidth = 50;

  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final int? divisions;
  final bool enabled;
  final double? defaultValue;
  final String Function(double value)? semanticFormatterCallback;
  final String? readout;

  /// Optional explicit total width override.
  final double? width;

  double _reservedReadoutWidth(BuildContext context) {
    final text = readout;
    if (text == null) {
      return 0;
    }
    final theme = context.theme;
    final style = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final measured = settingsTextWidth(context, text, style);
    // Round up with a pixel of slack: layout rounds constraint edges, and a
    // subpixel-short box makes the localized value ellipsize.
    return math.max(minReadoutWidth, measured.ceilToDouble() + 1);
  }

  /// Total width: fixed rail plus reserved readout width and gap.
  double totalWidth(BuildContext context) {
    final explicit = width;
    if (explicit != null) {
      return explicit;
    }
    if (readout == null) {
      return railWidth;
    }
    return railWidth + readoutGap + _reservedReadoutWidth(context);
  }

  @override
  double get preferredWidth => width ?? 300;

  @override
  double preferredWidthFor(BuildContext context) => totalWidth(context);

  @override
  Widget build(BuildContext context) {
    final reservedReadout = _reservedReadoutWidth(context);
    return SizedBox(
      width: totalWidth(context),
      height: settingsControlHeight(),
      child: Center(
        child: MixarSlider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          enabled: enabled,
          defaultValue: defaultValue,
          onChanged: onChanged,
          semanticFormatterCallback: semanticFormatterCallback,
          trackHeight: 6,
          thumbRadius: 10,
          readout: readout,
          readoutPill: false,
          readoutMinWidth: readout == null ? 0 : reservedReadout,
          readoutGap: readoutGap,
          railWidth: railWidth,
        ),
      ),
    );
  }
}
