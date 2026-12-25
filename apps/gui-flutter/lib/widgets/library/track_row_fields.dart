import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Rating, colour, BPM and key have fixed slots instead of flowing fields.
bool libraryRowFieldIsFixed(LibraryRowFieldSetting field) => switch (field) {
  LibraryRowFieldSetting.rating ||
  LibraryRowFieldSetting.color ||
  LibraryRowFieldSetting.bpm ||
  LibraryRowFieldSetting.key => true,
  _ => false,
};

/// Leading Lucide icon for a dock Comfortable details field.
///
/// Duration has no icon in the narrow/Cards line because it already reads as a
/// time; in the dock it has its own fixed column on the right.
IconData? libraryRowFieldIcon(LibraryRowFieldSetting field) => switch (field) {
  LibraryRowFieldSetting.album => LucideIcons.discAlbum,
  LibraryRowFieldSetting.genre => LucideIcons.tag,
  LibraryRowFieldSetting.year => LucideIcons.calendar,
  LibraryRowFieldSetting.trackNumber => LucideIcons.hash,
  LibraryRowFieldSetting.discNumber => LucideIcons.disc3,
  LibraryRowFieldSetting.comment => LucideIcons.messageSquareText,
  LibraryRowFieldSetting.isrc => LucideIcons.barcode,
  LibraryRowFieldSetting.duration ||
  LibraryRowFieldSetting.rating ||
  LibraryRowFieldSetting.color ||
  LibraryRowFieldSetting.bpm ||
  LibraryRowFieldSetting.key => null,
};

/// Text for a metadata field, or empty when the track has no value.
String libraryRowFieldText(
  LibraryTrackSummary track,
  LibraryRowFieldSetting field,
) {
  final text = switch (field) {
    LibraryRowFieldSetting.album => track.album ?? '',
    LibraryRowFieldSetting.genre => track.genre ?? '',
    LibraryRowFieldSetting.year => track.year?.toString() ?? '',
    LibraryRowFieldSetting.trackNumber => track.trackNumber?.toString() ?? '',
    LibraryRowFieldSetting.discNumber => track.discNumber?.toString() ?? '',
    LibraryRowFieldSetting.comment => track.comment ?? '',
    LibraryRowFieldSetting.isrc => track.isrc ?? '',
    LibraryRowFieldSetting.duration => formatTrackDuration(track.durationMs),
    LibraryRowFieldSetting.rating ||
    LibraryRowFieldSetting.color ||
    LibraryRowFieldSetting.bpm ||
    LibraryRowFieldSetting.key => '',
  };
  return text.trim();
}

typedef TrackFieldValue = ({LibraryRowFieldSetting field, String text});

/// Enabled non-fixed fields with values for [track], in the user's saved order.
///
/// Used by the narrow Comfortable and Cards second line, where length belongs
/// on that line without an icon.
List<TrackFieldValue> visibleTrackFieldValues(
  LibraryTrackSummary track,
  List<LibraryRowFieldSetting> fields,
) {
  return [
    for (final field in fields)
      if (!libraryRowFieldIsFixed(field))
        if (libraryRowFieldText(track, field) case final text
            when text.isNotEmpty)
          (field: field, text: text),
  ];
}

/// Enabled dock details fields with values for [track], in the saved order.
///
/// Length is excluded because it lives in its own fixed right-hand slot in
/// dock Comfortable rows.
List<TrackFieldValue> visibleTrackDockDetailValues(
  LibraryTrackSummary track,
  List<LibraryRowFieldSetting> fields,
) {
  return [
    for (final field in fields)
      if (!libraryRowFieldIsFixed(field) &&
          field != LibraryRowFieldSetting.duration)
        if (libraryRowFieldText(track, field) case final text
            when text.isNotEmpty)
          (field: field, text: text),
  ];
}
