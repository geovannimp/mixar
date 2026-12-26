import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_highlighted_text.dart';
import 'package:gui_flutter/widgets/settings/settings_row_control.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsRow extends StatelessWidget {
  const new({
    required SettingsCatalogEntry this.entry,
    this.control,
    this.isTopic = true,
    this.leading,
    this.descriptionOverride,
    this.descriptionBuilder,
    this.highlightQuery,
    this.semanticsLabel,
    super.key,
  }) : titleOverride = null,
       _rawDescription = null;

  /// A row whose text is not a static catalog entry (e.g. a mapping instance).
  const new raw({
    required String this.titleOverride,
    String description = '',
    this.control,
    this.isTopic = true,
    this.leading,
    this.descriptionBuilder,
    this.highlightQuery,
    this.semanticsLabel,
    super.key,
  }) : entry = null,
       descriptionOverride = null,
       _rawDescription = description;

  final SettingsCatalogEntry? entry;
  final String? titleOverride;
  final String? _rawDescription;

  /// Overrides the catalog description for this build (e.g. custom preset).
  final String? descriptionOverride;

  /// Rich description; overrides [descriptionOverride] and the catalog text.
  final Widget Function(TextStyle style)? descriptionBuilder;

  final Widget? control;
  final Widget? leading;
  final bool isTopic;
  final String? highlightQuery;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final title = titleOverride ?? entry!.nameOf(l10n);
    final description =
        descriptionOverride ??
        _rawDescription ??
        entry?.descriptionOf(l10n) ??
        '';
    final titleStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.foreground,
      fontSize: isTopic ? 15 : 14,
      fontWeight: isTopic ? FontWeight.w600 : FontWeight.w500,
      height: 1.25,
    );
    final descriptionStyle = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
      fontSize: 13,
      height: 1.25,
    );
    final hasDescription = description.isNotEmpty || descriptionBuilder != null;
    final minHeight = isTopic ? (hasDescription ? 64.0 : 56.0) : 52.0;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        SettingsHighlightedText(
          text: title,
          query: highlightQuery,
          style: titleStyle,
        ),
        if (descriptionBuilder case final builder?)
          builder(descriptionStyle)
        else if (description.isNotEmpty)
          Text(description, style: descriptionStyle),
      ],
    );
    final leadingWidget = leading;
    final contentLeft = leadingWidget == null
        ? text
        : Row(
            children: [
              leadingWidget,
              const SizedBox(width: 10),
              Expanded(child: text),
            ],
          );

    Widget rowBody(BuildContext context, BoxConstraints constraints) {
      final controlWidget = control;
      if (controlWidget == null) {
        return Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: contentLeft,
        );
      }
      final rowControl = controlWidget is SettingsRowControl
          ? controlWidget as SettingsRowControl
          : null;
      final preferred = rowControl?.preferredWidth;
      final staysTrailing = rowControl?.staysTrailing ?? false;
      final fillsWidth = rowControl?.fillsWidth ?? true;
      final wrap =
          constraints.maxWidth < kSettingsRowWrapBreakpoint &&
          !staysTrailing &&
          preferred != null &&
          preferred > constraints.maxWidth / 2;
      if (wrap) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            contentLeft,
            const SizedBox(height: 10),
            if (fillsWidth)
              SizedBox(width: double.infinity, child: controlWidget)
            else
              Align(alignment: Alignment.centerLeft, child: controlWidget),
          ],
        );
      }
      final inlineControl = preferred == null
          ? controlWidget
          : ConstrainedBox(
              constraints: BoxConstraints(maxWidth: preferred),
              child: controlWidget,
            );
      return Row(
        children: [
          Expanded(child: contentLeft),
          const SizedBox(width: 12),
          inlineControl,
        ],
      );
    }

    return Semantics(
      label: semanticsLabel,
      container: semanticsLabel != null,
      child: LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kSettingsRowSideInset,
              vertical: 10,
            ),
            child: rowBody(context, constraints),
          ),
        ),
      ),
    );
  }
}

/// Text that highlights the matching part of a row name while searching.
