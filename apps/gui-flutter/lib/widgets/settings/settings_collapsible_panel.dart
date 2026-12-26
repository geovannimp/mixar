import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_collapsible_body.dart';
import 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsCollapsiblePanel extends StatefulWidget
    implements SettingsSearchableCard, SettingsCatalogCard {
  const new({
    required this.topic,
    required this.options,
    required this.expanded,
    this.entries = const [],
    this.decorated = true,
    super.key,
  });

  final Widget topic;

  /// Option rows below the topic. They are always built so search results can
  /// surface an option whose topic's switch is off.
  final List<Widget> options;

  /// Whether the options are open in the normal section view.
  final bool expanded;
  final List<SettingsCatalogEntry> entries;
  final bool decorated;

  @override
  List<String> get searchEntryIds => [for (final entry in entries) entry.id];

  @override
  bool matchesSettingsSearch(BuildContext context, String foldedQuery) {
    final l10n = AppLocalizations.of(context)!;
    return entries.any((entry) => entry.matches(foldedQuery, l10n));
  }

  @override
  State<SettingsCollapsiblePanel> createState() =>
      _SettingsCollapsiblePanelState();
}

class _SettingsCollapsiblePanelState extends State<SettingsCollapsiblePanel> {
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final filter = SettingsSearchScope.filterOf(context);
    final visibleOptions = _visibleOptions(filter);
    Widget? body;
    if (visibleOptions.isNotEmpty) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: settingsPanelChildren(
          context,
          visibleOptions,
          leadingRule: true,
        ),
      );
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        widget.topic,
        SettingsCollapsibleBody(child: body),
      ],
    );
    if (!widget.decorated) {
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

  List<Widget> _visibleOptions(SettingsSearchFilter? filter) {
    if (filter == null) {
      return widget.expanded ? widget.options : const [];
    }
    final topicMatched =
        widget.entries.isNotEmpty &&
        widget.entries.every((entry) => filter.shows(entry.id));
    if (topicMatched) {
      return widget.options;
    }
    return [
      for (final option in widget.options)
        if (option is SettingsSearchEntryGroup &&
            (option as SettingsSearchEntryGroup).searchEntryIds.any(
              filter.shows,
            ))
          option,
    ];
  }
}
