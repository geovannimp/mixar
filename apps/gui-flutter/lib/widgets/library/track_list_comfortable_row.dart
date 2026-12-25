import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/library_row_fields.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/track_artwork_thumb.dart';
import 'package:gui_flutter/widgets/library/track_row_fields.dart';
import 'package:gui_flutter/widgets/library/track_row_meta.dart';
import 'package:gui_flutter/widgets/library/track_status_pills.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Two-line comfortable row. The dock layout shows the artist and enabled
/// metadata fields on the details line, with rating/length/BPM/key in fixed
/// slots on the right. Narrow layouts use 48 px artwork, stack tempo over key,
/// and pack the second line with the artist plus the fields that fit.
class TrackListComfortableRow extends StatelessWidget {
  const new({
    required this.track,
    required this.title,
    required this.keyDisplayMode,
    required this.keyColorMode,
    required this.artSize,
    required this.actionsSlot,
    required this.fields,
    required this.showEnergy,
    super.key,
  });

  final LibraryTrackSummary track;
  final String title;
  final KeyDisplayMode keyDisplayMode;
  final KeyColorMode keyColorMode;
  final double artSize;
  final Widget actionsSlot;
  final List<LibraryRowFieldSetting> fields;
  final bool showEnergy;

  @override
  Widget build(BuildContext context) {
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final theme = context.theme;
    final bpm = libraryRowFieldShown(fields, LibraryRowFieldSetting.bpm)
        ? track.bpm
        : null;
    final rawKey = libraryRowFieldShown(fields, LibraryRowFieldSetting.key)
        ? track.key ?? ''
        : '';
    final rating = libraryRowFieldShown(fields, LibraryRowFieldSetting.rating)
        ? track.rating
        : null;
    final colorLabel =
        libraryRowFieldShown(fields, LibraryRowFieldSetting.color)
        ? track.colorLabel
        : null;
    final duration =
        libraryRowFieldShown(fields, LibraryRowFieldSetting.duration)
        ? formatTrackDuration(track.durationMs)
        : '';
    final ratingEnabled = libraryRowFieldShown(
      fields,
      LibraryRowFieldSetting.rating,
    );
    final durationEnabled = libraryRowFieldShown(
      fields,
      LibraryRowFieldSetting.duration,
    );
    final bpmEnabled = libraryRowFieldShown(fields, LibraryRowFieldSetting.bpm);
    final keyEnabled = libraryRowFieldShown(fields, LibraryRowFieldSetting.key);
    final hasRating = trackShowsRating(rating);
    final hasColor = trackShowsColorLabel(colorLabel);
    final hasDuration = duration.isNotEmpty;
    final hasBpm = bpm != null;
    final hasKey = rawKey.isNotEmpty;
    final energy = showEnergy ? track.energy : null;

    if (narrow) {
      final status = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 110),
        child: TrackStatusPills(trackId: track.id),
      );
      final secondLineItems = <TrackPackedFieldItem>[
        if ((track.artist ?? '').trim().isNotEmpty)
          TrackPackedFieldItem(track.artist!.trim()),
        for (final field in visibleTrackFieldValues(track, fields))
          TrackPackedFieldItem(field.text),
        if (energy != null) energyPackedFieldItem(energy),
      ];
      final rightColumn = hasBpm || hasKey
          ? SizedBox(
              width: 56,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (hasBpm)
                    TrackBpmText(bpm: bpm, style: theme.typography.mono.sm),
                  if (hasBpm && hasKey) const SizedBox(height: 6),
                  if (hasKey)
                    TrackKeyText(
                      rawKey: rawKey,
                      keyDisplayMode: keyDisplayMode,
                      keyColorMode: keyColorMode,
                      style: theme.typography.body.sm,
                    ),
                ],
              ),
            )
          : null;
      return Row(
        children: [
          TrackArtworkThumb(trackId: track.id, size: artSize),
          const SizedBox(width: kArtworkGap),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.md.copyWith(
                          color: theme.colors.foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    status,
                    if (hasRating) ...[
                      const SizedBox(width: 8),
                      TrackRatingCell(rating: rating!),
                    ],
                    if (hasColor) ...[
                      const SizedBox(width: 8),
                      TrackColorDot(colorLabel: colorLabel!),
                    ],
                  ],
                ),
                if (secondLineItems.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  TrackPackedFieldsLine(
                    items: secondLineItems,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (rightColumn != null) ...[
            const SizedBox(width: kRowGutter),
            rightColumn,
          ],
          const SizedBox(width: kRowGutter),
          actionsSlot,
        ],
      );
    }

    final artist = (track.artist ?? '').trim();
    final detailFields = visibleTrackDockDetailValues(track, fields);
    final fixed = <Widget>[];
    if (ratingEnabled) {
      fixed.add(
        SizedBox(
          width: kRatingColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasRating
                ? TrackRatingCell(rating: rating!, alignEnd: true)
                : null,
          ),
        ),
      );
    }
    if (durationEnabled) {
      fixed.add(
        SizedBox(
          width: kDurationColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasDuration
                ? Text(
                    duration,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.mono.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  )
                : null,
          ),
        ),
      );
    }
    if (bpmEnabled) {
      fixed.add(
        SizedBox(
          width: kBpmColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasBpm
                ? TrackBpmText(bpm: bpm, style: theme.typography.mono.md)
                : null,
          ),
        ),
      );
    }
    if (keyEnabled) {
      fixed.add(
        SizedBox(
          width: kKeyColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasKey
                ? TrackKeyText(
                    rawKey: rawKey,
                    keyDisplayMode: keyDisplayMode,
                    keyColorMode: keyColorMode,
                    style: theme.typography.body.md,
                  )
                : null,
          ),
        ),
      );
    }

    final children = <Widget>[
      TrackArtworkThumb(trackId: track.id, size: artSize),
      const SizedBox(width: kRowGutter),
      Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.md.copyWith(
                            color: theme.colors.foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (hasColor) ...[
                        const SizedBox(width: 8),
                        TrackColorDot(colorLabel: colorLabel!),
                      ],
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: TrackStatusPills(trackId: track.id),
                ),
              ],
            ),
            if (artist.isNotEmpty ||
                detailFields.isNotEmpty ||
                energy != null) ...[
              const SizedBox(height: 4),
              TrackDockDetailsLine(
                artist: artist,
                fields: detailFields,
                energy: energy,
              ),
            ],
          ],
        ),
      ),
    ];
    for (final widget in fixed) {
      children
        ..add(const SizedBox(width: kRowGutter))
        ..add(widget);
    }
    children
      ..add(const SizedBox(width: kRowGutter))
      ..add(actionsSlot);
    return Row(children: children);
  }
}
