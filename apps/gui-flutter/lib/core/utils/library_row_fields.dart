import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';

/// Whether [field] is in the saved, ordered selection.
bool libraryRowFieldShown(
  List<LibraryRowFieldSetting> fields,
  LibraryRowFieldSetting field,
) => fields.contains(field);

/// Localized display name for [field], shared by Settings and row tooltips.
String libraryRowFieldLabel(
  AppLocalizations l10n,
  LibraryRowFieldSetting field,
) => switch (field) {
  LibraryRowFieldSetting.album => l10n.settingsLibraryFieldAlbum,
  LibraryRowFieldSetting.genre => l10n.settingsLibraryFieldGenre,
  LibraryRowFieldSetting.year => l10n.settingsLibraryFieldYear,
  LibraryRowFieldSetting.trackNumber => l10n.settingsLibraryFieldTrackNumber,
  LibraryRowFieldSetting.discNumber => l10n.settingsLibraryFieldDiscNumber,
  LibraryRowFieldSetting.comment => l10n.settingsLibraryFieldComment,
  LibraryRowFieldSetting.isrc => l10n.settingsLibraryFieldIsrc,
  LibraryRowFieldSetting.duration => l10n.settingsLibraryFieldDuration,
  LibraryRowFieldSetting.rating => l10n.settingsLibraryFieldRating,
  LibraryRowFieldSetting.color => l10n.settingsLibraryFieldColor,
  LibraryRowFieldSetting.bpm => l10n.settingsLibraryFieldBpm,
  LibraryRowFieldSetting.key => l10n.settingsLibraryFieldKey,
};

/// The saved selection with [field] added or removed.
///
/// Enabling appends, so a newly shown field takes the lowest overflow
/// priority — the chip that disappears first in a narrow pane is the one just
/// turned on, not one the user already had.
List<LibraryRowFieldSetting> toggleLibraryRowField(
  List<LibraryRowFieldSetting> fields,
  LibraryRowFieldSetting field, {
  required bool shown,
}) {
  final next = [
    for (final existing in fields)
      if (existing != field) existing,
  ];
  if (shown) {
    next.add(field);
  }
  return next;
}
