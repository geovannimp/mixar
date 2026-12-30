import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/accent_palette_target.dart';
import 'package:gui_flutter/widgets/settings/settings_labels.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';

/// Accent palette chooser for Settings: 26-colour circles in touch-aware
/// targets.
class SettingsAccentPicker extends StatelessWidget with SettingsRowControl {
  const new({required this.value, required this.onChanged, super.key});

  final AccentPaletteSetting value;
  final ValueChanged<AccentPaletteSetting> onChanged;

  @override
  double get preferredWidth =>
      isTouchSettingsHost ? accentPaletteOptions.length * 44 + 16 : 220;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final target = isTouchSettingsHost ? 44.0 : 36.0;
    final gap = isTouchSettingsHost ? 4.0 : 10.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [
        for (final palette in accentPaletteOptions)
          AccentPaletteTarget(
            palette: palette,
            label: accentPaletteLabel(l10n, palette),
            size: target,
            dotSize: 26,
            selected: palette == value,
            onPress: () => onChanged(palette),
          ),
      ],
    );
  }
}
