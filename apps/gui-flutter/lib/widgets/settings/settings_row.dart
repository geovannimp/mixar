import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_highlighted_text.dart';
import 'package:gui_flutter/widgets/settings/settings_row_control.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsRow extends StatelessWidget implements SettingsSearchEntryGroup {
  const new({
    required SettingsCatalogEntry this.entry,
    this.control,
    this.trailing,
    this.isTopic = true,
    this.leading,
    this.descriptionOverride,
    this.descriptionBuilder,
    this.highlightQuery,
    this.semanticsLabel,
    this.paddingOverride,
    this.minHeightOverride,
    this.titleStyleOverride,
    this.descriptionStyleOverride,
    this.textSpacingOverride,
    this.crossAxisAlignmentOverride,
    super.key,
  }) : titleOverride = null,
       _rawDescription = null;

  /// A row whose text is not a static catalog entry (e.g. a mapping instance).
  const new raw({
    required String this.titleOverride,
    String description = '',
    this.control,
    this.trailing,
    this.isTopic = true,
    this.leading,
    this.descriptionBuilder,
    this.highlightQuery,
    this.semanticsLabel,
    this.paddingOverride,
    this.minHeightOverride,
    this.titleStyleOverride,
    this.descriptionStyleOverride,
    this.textSpacingOverride,
    this.crossAxisAlignmentOverride,
    super.key,
  }) : entry = null,
       descriptionOverride = null,
       _rawDescription = description;

  final SettingsCatalogEntry? entry;
  final String? titleOverride;
  final String? _rawDescription;

  @override
  List<String> get searchEntryIds {
    final catalogEntry = entry;
    return catalogEntry == null ? const [] : [catalogEntry.id];
  }

  /// Overrides the catalog description for this build (e.g. custom preset).
  final String? descriptionOverride;

  /// Rich description; overrides [descriptionOverride] and the catalog text.
  final Widget Function(TextStyle style)? descriptionBuilder;

  /// Control at the right of the row. It wraps below the text under 560 when it
  /// is wider than half the row; switches set `staysTrailing`.
  final Widget? control;

  /// Optional fixed trailing control (e.g. a switch beside a movable badge).
  ///
  /// It always stays on the right; [control] moves below the text under 560.
  final Widget? trailing;

  final Widget? leading;
  final bool isTopic;
  final String? highlightQuery;
  final String? semanticsLabel;

  /// Style/sizing overrides used by onboarding rows.
  final EdgeInsetsGeometry? paddingOverride;
  final double? minHeightOverride;
  final TextStyle? titleStyleOverride;
  final TextStyle? descriptionStyleOverride;
  final double? textSpacingOverride;
  final CrossAxisAlignment? crossAxisAlignmentOverride;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final filter = SettingsSearchScope.filterOf(context);
    final catalogEntry = entry;
    // Raw rows are non-catalog instances (mapping/port/status rows); search
    // results count only catalog rows, so they stay on the section pages.
    if (filter != null &&
        (catalogEntry == null || !filter.shows(catalogEntry.id))) {
      return const SizedBox.shrink();
    }
    final effectiveHighlight =
        highlightQuery ?? SettingsSearchScope.highlightQueryOf(context);
    final title = titleOverride ?? entry!.nameOf(l10n);
    final description =
        descriptionOverride ??
        _rawDescription ??
        entry?.descriptionOf(l10n) ??
        '';
    final titleStyle =
        titleStyleOverride ??
        theme.typography.body.sm.copyWith(
          color: theme.colors.foreground,
          fontSize: isTopic ? 15 : 14,
          fontWeight: isTopic ? FontWeight.w600 : FontWeight.w500,
          height: 1.25,
        );
    final descriptionStyle =
        descriptionStyleOverride ??
        theme.typography.body.xs.copyWith(
          color: theme.colors.mutedForeground,
          fontSize: 13,
          height: 1.25,
        );
    final hasDescription = description.isNotEmpty || descriptionBuilder != null;
    final minHeight =
        minHeightOverride ?? (isTopic ? (hasDescription ? 64.0 : 56.0) : 52.0);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: textSpacingOverride ?? 2,
      children: [
        SettingsHighlightedText(
          text: title,
          query: effectiveHighlight,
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

    Widget fullWidthControl(Widget controlWidget, bool fillsWidth) {
      if (fillsWidth) {
        return SizedBox(width: double.infinity, child: controlWidget);
      }
      return Align(alignment: Alignment.centerLeft, child: controlWidget);
    }

    Widget rowBody(
      BuildContext context,
      BoxConstraints constraints,
      Widget? controlWidget,
      Widget? trailingWidget,
    ) {
      if (controlWidget == null && trailingWidget == null) {
        return Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: contentLeft,
        );
      }
      final controlChild = controlWidget;
      SettingsRowControl? rowControl;
      if (controlChild is SettingsRowControl) {
        rowControl = controlChild as SettingsRowControl;
      }
      final preferred = rowControl?.preferredWidthFor(context);
      final staysTrailing = rowControl?.staysTrailing ?? false;
      final fillsWidth = rowControl?.fillsWidth ?? true;
      final crossAxisAlignment =
          crossAxisAlignmentOverride ?? CrossAxisAlignment.center;
      final narrow = constraints.maxWidth < kSettingsRowWrapBreakpoint;
      final wrapControl =
          controlWidget != null &&
          !staysTrailing &&
          preferred != null &&
          narrow &&
          preferred > constraints.maxWidth / 2;
      final wrappedBecauseOfTrailing =
          controlWidget != null && trailingWidget != null && narrow;

      if (controlWidget != null && (wrapControl || wrappedBecauseOfTrailing)) {
        final tail = trailingWidget;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tail == null)
              contentLeft
            else
              Row(
                crossAxisAlignment: crossAxisAlignment,
                children: [
                  Expanded(child: contentLeft),
                  const SizedBox(width: 12),
                  tail,
                ],
              ),
            const SizedBox(height: 10),
            fullWidthControl(controlWidget, fillsWidth),
          ],
        );
      }

      final inlineControl = controlWidget == null
          ? null
          : preferred == null
          ? controlWidget
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.min(
                  preferred,
                  math.max(
                    0,
                    constraints.maxWidth -
                        12 -
                        math.min(120, constraints.maxWidth * 0.25),
                  ),
                ),
              ),
              child: controlWidget,
            );
      if (trailingWidget == null) {
        final inline = inlineControl!;
        return Row(
          crossAxisAlignment: crossAxisAlignment,
          children: [
            Expanded(child: contentLeft),
            const SizedBox(width: 12),
            inline,
          ],
        );
      }
      return Row(
        crossAxisAlignment: crossAxisAlignment,
        children: [
          Expanded(child: contentLeft),
          if (inlineControl != null) ...[
            const SizedBox(width: 12),
            inlineControl,
          ],
          const SizedBox(width: 12),
          trailingWidget,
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
            padding:
                paddingOverride ??
                const EdgeInsets.symmetric(
                  horizontal: kSettingsRowSideInset,
                  vertical: 10,
                ),
            child: rowBody(context, constraints, control, trailing),
          ),
        ),
      ),
    );
  }
}
