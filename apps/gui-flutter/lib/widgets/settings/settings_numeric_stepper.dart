import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsNumericStepper extends StatelessWidget with SettingsRowControl {
  const new({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.format,
    this.fieldLabel,
    this.caption,
    this.width = 160,
    this.enabled = true,
    super.key,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final String Function(double value)? format;

  /// Localized name of the field, used for the step-button semantics labels so
  /// screen readers announce "Decrease Stop time" instead of a bare "minus".
  final String? fieldLabel;

  /// Optional muted caption inside the pill, e.g. "Left" / "Right" channels.
  final String? caption;
  final double width;
  final bool enabled;

  @override
  double get preferredWidth => width;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final locale = AppLocalizations.of(context);
    final field = fieldLabel;
    final decreaseLabel = field == null || locale == null
        ? null
        : locale.settingsStepperDecrease(field);
    final increaseLabel = field == null || locale == null
        ? null
        : locale.settingsStepperIncrease(field);
    final label = format?.call(value) ?? value.toString();
    final atMin = value <= min + step / 2;
    final atMax = value >= max - step / 2;
    final height = settingsControlHeight();
    final buttonSide = isTouchSettingsHost ? 36.0 : 28.0;
    final radius = theme.style.borderRadius.pill;
    Widget stepButton({
      required String glyph,
      required String? semanticsLabel,
      required VoidCallback? onPress,
    }) => SizedBox(
      width: buttonSide,
      height: buttonSide,
      child: AppButton.icon(
        variant: .ghost,
        size: MixarSize.xs,
        semanticsLabel: semanticsLabel,
        onPress: enabled ? onPress : null,
        child: Text(glyph),
      ),
    );
    final valueText = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (caption case final caption?)
          Flexible(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                  height: 1,
                ),
              ),
            ),
          ),
        Flexible(
          flex: 3,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.body.sm.copyWith(
              color: enabled
                  ? theme.colors.foreground
                  : theme.colors.mutedForeground,
              fontWeight: FontWeight.w600,
              height: 1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colors.secondary,
          border: Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
          borderRadius: radius,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              stepButton(
                glyph: '−',
                semanticsLabel: decreaseLabel,
                onPress: atMin
                    ? null
                    : () => onChanged((value - step).clamp(min, max)),
              ),
              Expanded(child: Center(child: valueText)),
              stepButton(
                glyph: '+',
                semanticsLabel: increaseLabel,
                onPress: atMax
                    ? null
                    : () => onChanged((value + step).clamp(min, max)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
