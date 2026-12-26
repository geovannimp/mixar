import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_colors.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// One open Settings menu row: icon, label, optional result count.
///
/// Shared by the desktop menu and the narrow list page.
class SettingsMenuRow extends StatelessWidget {
  const new({
    required this.section,
    required this.selected,
    required this.height,
    required this.onPress,
    this.count,
    super.key,
  });

  final SettingsSection section;
  final bool selected;
  final double height;
  final VoidCallback onPress;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final label = section.label(AppLocalizations.of(context)!);
    return SizedBox(
      height: height,
      child: MTappable(
        selected: selected,
        semanticsLabel: label,
        onPress: onPress,
        builder: (context, state) {
          final focused = state.focused;
          final fill = settingsMenuRowFill(colors, state, selected: selected);
          return DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: theme.style.borderRadius.pill,
              border: focused
                  ? Border.all(color: colors.primary, width: 2)
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    settingsSectionMenuIcon(section),
                    size: 16,
                    color: settingsMenuIconColor(colors, selected: selected),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(
                        color: selected ? colors.primary : colors.foreground,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$count',
                      maxLines: 1,
                      style: theme.typography.body.xs.copyWith(
                        color: colors.mutedForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

Color? settingsMenuRowFill(
  MixarColors colors,
  MTappableState state, {
  required bool selected,
}) {
  if (selected) {
    return colors.primaryTint;
  }
  if (state.hovered || state.pressed) {
    return colors.card;
  }
  return null;
}

Color settingsMenuIconColor(MixarColors colors, {required bool selected}) =>
    selected ? colors.primary : colors.mutedForeground;

IconData settingsSectionMenuIcon(SettingsSection section) {
  return switch (section) {
    SettingsSection.audio => LucideIcons.volume2,
    SettingsSection.mixer => LucideIcons.slidersHorizontal,
    SettingsSection.curves => LucideIcons.spline,
    SettingsSection.waveform => LucideIcons.audioWaveform,
    SettingsSection.deck => LucideIcons.disc3,
    SettingsSection.ui => LucideIcons.panelTop,
    SettingsSection.layout => LucideIcons.layoutDashboard,
    SettingsSection.library => LucideIcons.library,
    SettingsSection.analysis => LucideIcons.radar,
    SettingsSection.integrations => LucideIcons.plug,
    SettingsSection.storage => LucideIcons.hardDrive,
    SettingsSection.session => LucideIcons.history,
    SettingsSection.privacy => LucideIcons.shield,
    SettingsSection.controllers => LucideIcons.gamepad2,
  };
}
