import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_menu_row.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// The narrow (<640) Settings list page: grouped menu rows, 48 high, with no
/// section marked selected. Shares the menu's groups, order, icons and
/// semantics; the page scrolls it under the search field.
class SettingsNarrowMenu extends StatelessWidget {
  const new({required this.onSelect, super.key});

  final ValueChanged<SettingsSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < SettingsSectionGroup.values.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _NarrowGroupLabel(
              label: SettingsSectionGroup.values[i].label(l10n),
            ),
            const SizedBox(height: 4),
            for (final section in SettingsSectionGroup.values[i].sections)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: SettingsMenuRow(
                  section: section,
                  selected: false,
                  height: kSettingsNarrowMenuRowHeight,
                  onPress: () => onSelect(section),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _NarrowGroupLabel extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox(
      height: 26,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 20, right: 12),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
