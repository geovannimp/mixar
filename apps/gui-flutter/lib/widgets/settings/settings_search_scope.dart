import 'package:flutter/widgets.dart';

/// Which catalog entries are visible in a search-results section.
class SettingsSearchFilter {
  const new({required this.visibleEntryIds});

  final Set<String> visibleEntryIds;

  bool shows(String entryId) => visibleEntryIds.contains(entryId);
}

/// Carries the Settings search query (and, in results mode, the catalog entry
/// filter) into the active panel or results section.
///
/// Empty [query] with no [filter] means "show everything".
class SettingsSearchScope extends InheritedWidget {
  const new({
    required super.child,
    this.query = '',
    this.filter,
    this.embedded = false,
    super.key,
  });

  final String query;

  /// Non-null while rendering search results: rows outside the set are hidden
  /// and collapsible panels show matching options even when their switch is off.
  final SettingsSearchFilter? filter;

  /// True when an outer results column already supplies the 760px frame.
  final bool embedded;

  static String queryOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SettingsSearchScope>()
          ?.query ??
      '';

  static SettingsSearchFilter? filterOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsSearchScope>()?.filter;

  static bool embeddedOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SettingsSearchScope>()
          ?.embedded ??
      false;

  static bool showsEntryOf(BuildContext context, String entryId) {
    final filter = filterOf(context);
    return filter == null || filter.shows(entryId);
  }

  /// Query used to highlight row-name matches in results mode.
  static String? highlightQueryOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<SettingsSearchScope>();
    if (scope == null || scope.filter == null) {
      return null;
    }
    return scope.query;
  }

  @override
  bool updateShouldNotify(SettingsSearchScope oldWidget) =>
      query != oldWidget.query ||
      filter != oldWidget.filter ||
      embedded != oldWidget.embedded;
}
