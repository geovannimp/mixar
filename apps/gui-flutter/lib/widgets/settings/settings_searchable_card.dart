import 'package:flutter/widgets.dart';

/// A settings card that can decide whether it matches the sidebar search.
abstract interface class SettingsSearchableCard {
  /// [foldedQuery] is already lowercased and accent-folded by
  /// `foldSettingsSearchText`.
  bool matchesSettingsSearch(BuildContext context, String foldedQuery);
}

/// A widget whose catalog rows can be narrowed by search results.
abstract interface class SettingsSearchEntryGroup {
  List<String> get searchEntryIds;
}

/// A card whose catalog entries let the results page decide if it survives.
abstract interface class SettingsCatalogCard
    implements SettingsSearchEntryGroup;
