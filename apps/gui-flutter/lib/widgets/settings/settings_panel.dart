import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

export 'package:gui_flutter/widgets/settings/settings_button_control.dart';
export 'package:gui_flutter/widgets/settings/settings_collapsible_panel.dart';
export 'package:gui_flutter/widgets/settings/settings_highlighted_text.dart';
export 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
export 'package:gui_flutter/widgets/settings/settings_row.dart';
export 'package:gui_flutter/widgets/settings/settings_row_control.dart';
export 'package:gui_flutter/widgets/settings/settings_text_control.dart';

class SettingsPanel extends StatelessWidget implements SettingsSearchableCard {
  const new({
    required this.children,
    this.entries = const [],
    this.decorated = true,
    this.showDividers = true,
    super.key,
  });

  final List<Widget> children;
  final List<SettingsCatalogEntry> entries;
  final bool decorated;

  /// Setup wizard panels hide the hairline separators as well as card chrome.
  final bool showDividers;

  @override
  bool matchesSettingsSearch(BuildContext context, String foldedQuery) {
    final l10n = AppLocalizations.of(context)!;
    return entries.any((entry) => entry.matches(foldedQuery, l10n));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: showDividers
          ? settingsPanelChildren(context, children)
          : children,
    );
    if (!decorated) {
      return content;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.card,
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        ),
      ),
      child: content,
    );
  }
}

/// A [SettingsPanel] whose first row is a topic and whose option rows can
/// collapse with the same animation and scroll-into-view behavior as the old
/// settings card body.
