import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_collapsible_body.dart';
import 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsCollapsiblePanel extends StatefulWidget
    implements SettingsSearchableCard {
  const new({
    required this.topic,
    required this.options,
    this.entries = const [],
    this.decorated = true,
    super.key,
  });

  final Widget topic;

  /// Option rows below the topic, or `null` when the topic's switch is off.
  final List<Widget>? options;
  final List<SettingsCatalogEntry> entries;
  final bool decorated;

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
    final options = widget.options;
    Widget? body;
    if (options != null && options.isNotEmpty) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: settingsPanelChildren(context, options, leadingRule: true),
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
}
