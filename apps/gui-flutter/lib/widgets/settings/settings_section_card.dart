import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/widgets/settings/settings_collapsible_body.dart';
import 'package:gui_flutter/widgets/settings/settings_insets.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/settings/settings_section_header.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Vertical rhythm inside a card: outer padding, the header-to-body gap and the
/// breathing room kept below a revealed body.
const _cardInset = 16.0;

/// Key for the hairline a decorated card paints between its header and fields.
///
/// Tests use it to check the rule spans the band and disappears with the body.
const Key settingsCardRuleKey = ValueKey('settings-card-rule');

/// Inset shared by a card's header block and its fields.
///
/// The rule between the two runs full-bleed, so each block carries the inset
/// itself instead of one padded column wrapping both.
const _cardBlockPadding = EdgeInsets.symmetric(
  horizontal: settingsCardSideInset,
  vertical: _cardInset,
);

/// Settings card body: required title + subtitle above optional [child].
///
/// Full-bleed band: no side chrome, only a top and bottom hairline, so cards
/// stack as a striped list rather than separate boxes. It already owns its
/// edges — do not wrap it in `MCard`, which would double the hairlines.
class SettingsSectionCard extends StatelessWidget
    implements SettingsSearchableCard {
  const new({
    required this.title,
    this.subtitle = '',
    super.key,
    this.trailing,
    this.child,
    this.subtitleBuilder,
    this.titleBadge,
    this.decorated = true,
    this.searchTerms = const [],
  });

  /// Paint the band chrome (card fill + top/bottom hairlines).
  ///
  /// Setup steps show the same rows on the wizard's own stage, where a nested
  /// band would read as a card inside a card.
  final bool decorated;

  final String title;

  /// Muted description under the title. Empty leaves the card title-only.
  final String subtitle;

  /// Optional rich subtitle; see [SettingsSectionHeader.descriptionBuilder].
  final Widget Function(TextStyle style)? subtitleBuilder;
  final Widget? titleBadge;
  final Widget? trailing;
  final Widget? child;

  /// Field labels the card owns that are not in [title] or [subtitle].
  final List<String> searchTerms;

  @override
  bool matchesSettingsSearch(BuildContext context, String foldedQuery) =>
      settingsSearchMatches(
        '$title $subtitle ${searchTerms.join(' ')}',
        foldedQuery,
      );

  Widget _collapsibleBody(
    BuildContext context, {
    required bool showRule,
    required EdgeInsets? contentPadding,
  }) {
    final theme = context.theme;
    final child = this.child;
    if (child == null) {
      return const SettingsCollapsibleBody();
    }
    return SettingsCollapsibleBody(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showRule)
            SizedBox(
              key: settingsCardRuleKey,
              width: double.infinity,
              height: theme.style.borderWidth,
              child: ColoredBox(color: theme.colors.border),
            ),
          Padding(
            padding: contentPadding ?? const EdgeInsets.only(top: _cardInset),
            child: child,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final header = SettingsSectionHeader(
      title: title,
      description: subtitle,
      descriptionBuilder: subtitleBuilder,
      badge: titleBadge,
    );
    final border = BorderSide(
      color: theme.colors.border,
      width: theme.style.borderWidth,
    );
    Widget headerRow() => trailing == null
        ? header
        : Row(
            crossAxisAlignment: .start,
            spacing: 12,
            children: [
              Expanded(child: header),
              trailing!,
            ],
          );

    if (!decorated) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: _cardInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            headerRow(),
            _collapsibleBody(context, showRule: false, contentPadding: null),
          ],
        ),
      );
    }
    // Foreground border: the card fill would otherwise paint over the stroke,
    // and it costs no layout space between stacked cards.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(top: border, bottom: border),
      ),
      child: ColoredBox(
        color: theme.colors.card,
        // The header keeps its own inset so the rule under it can run the full
        // band width, matching the card's own hairlines.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: _cardBlockPadding, child: headerRow()),
            _collapsibleBody(
              context,
              showRule: true,
              // The rule spans the band, so the fields carry the band's side
              // and bottom inset themselves instead of the card padding them.
              contentPadding: _cardBlockPadding,
            ),
          ],
        ),
      ),
    );
  }
}
