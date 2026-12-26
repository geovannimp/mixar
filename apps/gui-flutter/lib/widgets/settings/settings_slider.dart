import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';

/// Settings row slider: 240 wide rail, 6 track, 20 thumb, value at the right.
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

  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final int? divisions;
  final bool enabled;
  final double? defaultValue;
  final String Function(double value)? semanticFormatterCallback;
  final String? readout;

  /// Total width including the readout; defaults to 240 without a readout and
  /// 300 with one.
  final double? width;

  @override
  double get preferredWidth => width ?? (readout == null ? 240 : 300);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: preferredWidth,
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
          readoutMinWidth: 50,
          readoutGap: 10,
        ),
      ),
    );
  }
}
