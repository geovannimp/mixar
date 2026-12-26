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

  List<Widget> _visibleCards(BuildContext context, String foldedQuery) {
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

  @override
  Widget build(BuildContext context) {
    final before = this.before;
    final query = foldSettingsSearchText(
      SettingsSearchScope.queryOf(context).trim(),
    );
    final visibleCards = _visibleCards(context, query);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth < 640 ? 16.0 : 24.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (before != null) ...[before, const SizedBox(height: 12)],
                  for (var i = 0; i < visibleCards.length; i++) ...[
                    if (i > 0) const SizedBox(height: kSettingsPanelGap),
                    visibleCards[i],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
