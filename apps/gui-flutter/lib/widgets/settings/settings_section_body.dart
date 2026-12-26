import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';

/// Settings section content: one centred column (at most 760 wide, at least
/// 24 from the sides, 16 under 640) with 12 between panels.
class SettingsSectionBody extends StatelessWidget {
  const new({required this.cards, this.before, super.key});

  /// Placed above the first panel (e.g. a load error).
  final Widget? before;

  final List<Widget> cards;

  List<Widget> _visibleCards(
    BuildContext context,
    String foldedQuery,
    SettingsSearchFilter? filter,
  ) {
    if (filter != null) {
      final matching = <Widget>[
        for (final card in cards)
          if (card is SettingsCatalogCard &&
              (card as SettingsCatalogCard).searchEntryIds.any(filter.shows))
            card,
      ];
      return matching;
    }
    if (foldedQuery.isEmpty) {
      return cards;
    }
    final matching = <Widget>[
      for (final card in cards)
        if (card is SettingsSearchableCard &&
            (card as SettingsSearchableCard).matchesSettingsSearch(
              context,
              foldedQuery,
            ))
          card,
    ];
    // The section itself matched the query; when no panel advertises the term,
    // keep the whole section visible instead of showing an empty pane.
    return matching.isEmpty ? cards : matching;
  }

  Widget _column(
    BuildContext context,
    List<Widget> visibleCards, {
    required double? topInset,
  }) {
    final before = this.before;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (before != null) ...[
          if (topInset != null) SizedBox(height: topInset),
          before,
          const SizedBox(height: 12),
        ],
        for (var i = 0; i < visibleCards.length; i++) ...[
          if (i > 0) const SizedBox(height: kSettingsPanelGap),
          visibleCards[i],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<SettingsSearchScope>();
    final filter = scope?.filter;
    final embedded = scope?.embedded ?? false;
    final query = foldSettingsSearchText((scope?.query ?? '').trim());
    final visibleCards = _visibleCards(context, query, filter);
    if (embedded) {
      return _column(context, visibleCards, topInset: null);
    }
    final topInset = before == null ? null : 16.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth < 640 ? 16.0 : 24.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(side, topInset ?? 16, side, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: _column(context, visibleCards, topInset: null),
            ),
          ),
        );
      },
    );
  }
}
