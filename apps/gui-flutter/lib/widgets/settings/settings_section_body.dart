import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_insets.dart';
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

  List<Widget> _visibleCards(SettingsSearchFilter? filter) {
    if (filter == null) {
      return cards;
    }
    return [
      for (final card in cards)
        if (card is SettingsCatalogCard &&
            (card as SettingsCatalogCard).searchEntryIds.any(filter.shows))
          card,
    ];
  }

  Widget _column(List<Widget> visibleCards) {
    final before = this.before;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (before != null) ...[before, const SizedBox(height: 12)],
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
    final visibleCards = _visibleCards(filter);
    if (embedded) {
      return _column(visibleCards);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = settingsSideInsetFor(constraints.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: kSettingsContentColumnConstraints,
              child: _column(visibleCards),
            ),
          ),
        );
      },
    );
  }
}
