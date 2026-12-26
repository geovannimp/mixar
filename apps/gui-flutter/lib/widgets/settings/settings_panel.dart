import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

export 'package:gui_flutter/widgets/settings/settings_button_control.dart';
export 'package:gui_flutter/widgets/settings/settings_collapsible_panel.dart';
export 'package:gui_flutter/widgets/settings/settings_highlighted_text.dart';
export 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
export 'package:gui_flutter/widgets/settings/settings_row.dart';
export 'package:gui_flutter/widgets/settings/settings_row_control.dart';
export 'package:gui_flutter/widgets/settings/settings_text_control.dart';

class SettingsPanel extends StatelessWidget implements SettingsCatalogCard {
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
  List<String> get searchEntryIds => [for (final entry in entries) entry.id];

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final filter = SettingsSearchScope.filterOf(context);
    final visibleChildren = _visibleChildren(filter);
    if (filter != null && visibleChildren.isEmpty) {
      return const SizedBox.shrink();
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: showDividers
          ? settingsPanelChildren(context, visibleChildren)
          : visibleChildren,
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

  /// Keeps catalog rows in the filter, plus non-row controls belonging to a
  /// matched topic (a checkbox grid, usage bar) and hides raw/non-catalog rows.
  List<Widget> _visibleChildren(SettingsSearchFilter? filter) {
    if (filter == null) {
      return children;
    }
    final topicMatched =
        entries.isNotEmpty && entries.every((entry) => filter.shows(entry.id));
    return [
      for (final child in children)
        if (child is SettingsSearchEntryGroup
            ? (child as SettingsSearchEntryGroup).searchEntryIds.any(
                filter.shows,
              )
            : topicMatched)
          child,
    ];
  }
}

/// A [SettingsPanel] whose first row is a topic and whose option rows can
/// collapse with the same animation and scroll-into-view behavior as the old
/// settings card body.
