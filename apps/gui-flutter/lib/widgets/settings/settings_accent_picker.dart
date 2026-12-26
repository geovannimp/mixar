import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_labels.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart' show HintTrigger;

/// Presentation of [SettingsAccentPicker].
enum SettingsAccentPickerLayout {
  /// 26-colour circles in 36/44 targets, selected ring in the foreground tone.
  circles,

  /// Outlined labelled pill used by the setup wizard.
  labelled,
}

/// Accent palette chooser. Settings uses 26-colour circles in 36 targets; the
/// first-run wizard keeps its labelled segmented pill via [layout].
class SettingsAccentPicker extends StatelessWidget with SettingsRowControl {
  const new({
    required this.value,
    required this.onChanged,
    this.layout = SettingsAccentPickerLayout.circles,
    super.key,
  });

  final AccentPaletteSetting value;
  final ValueChanged<AccentPaletteSetting> onChanged;
  final SettingsAccentPickerLayout layout;

  static const _options = <AccentPaletteSetting>[
    AccentPaletteSetting.teal,
    AccentPaletteSetting.blue,
    AccentPaletteSetting.violet,
    AccentPaletteSetting.orange,
    AccentPaletteSetting.pink,
  ];

  @override
  double get preferredWidth =>
      isTouchSettingsHost ? _options.length * 44 + 16 : 220;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (layout == SettingsAccentPickerLayout.labelled) {
      final brightness = context.theme.colors.brightness;
      Color ink(AccentPaletteSetting palette) =>
          textColorStep(accentPaletteFromSettings(palette).scale, brightness);
      return SettingsSegmentedChoice<AccentPaletteSetting>(
        appearance: SettingsSegmentedChoiceAppearance.outlined,
        value: value,
        options: [
          for (final palette in _options)
            SettingsSegmentedOption<AccentPaletteSetting>(
              value: palette,
              label: accentPaletteLabel(l10n, palette),
              labelColor: ink(palette),
              selectedBorder: ink(palette),
              leading: _AccentDot(palette: palette),
            ),
        ],
        onChanged: onChanged,
      );
    }
    final target = isTouchSettingsHost ? 44.0 : 36.0;
    final gap = isTouchSettingsHost ? 4.0 : 10.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [
        for (final palette in _options)
          _AccentTarget(
            size: target,
            label: accentPaletteLabel(l10n, palette),
            color: accentPaletteFromSettings(palette).scale.s500,
            selected: palette == value,
            onPress: () => onChanged(palette),
          ),
      ],
    );
  }
}

class _AccentTarget extends StatelessWidget {
  const new({
    required this.size,
    required this.label,
    required this.color,
    required this.selected,
    required this.onPress,
  });

  final double size;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    const circle = 26.0;
    return SizedBox(
      width: size,
      height: size,
      child: AppTooltip(
        tip: label,
        excludeFromSemantics: true,
        triggers: const {HintTrigger.hover, HintTrigger.focus},
        child: MTappable(
          onPress: onPress,
          selected: selected,
          semanticsLabel: label,
          builder: (context, state) {
            final ringColor = selected
                ? theme.colors.foreground
                : state.focused
                ? theme.colors.primary
                : null;
            return DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state.hovered || state.pressed
                    ? theme.hoverWash
                    : const Color(0x00000000),
                border: ringColor == null
                    ? null
                    : Border.all(color: ringColor, width: 2),
              ),
              child: Center(
                child: SizedBox.square(
                  dimension: circle,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The palette's own mid tone, matching the accent marks elsewhere.
class _AccentDot extends StatelessWidget {
  const new({required this.palette});

  final AccentPaletteSetting palette;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox.square(
      dimension: 10,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: accentPaletteFromSettings(palette).scale.s500,
          border: Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
        ),
      ),
    );
  }
}
