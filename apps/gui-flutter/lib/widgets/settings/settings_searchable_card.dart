/// A widget whose catalog rows can be narrowed by search results.
abstract interface class SettingsSearchEntryGroup {
  List<String> get searchEntryIds;
}

/// A card whose catalog entries let the results page decide if it survives.
abstract interface class SettingsCatalogCard
    implements SettingsSearchEntryGroup;
