import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/library_row_fields.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/track_artwork_thumb.dart';
import 'package:gui_flutter/widgets/library/track_row_fields.dart';
import 'package:gui_flutter/widgets/library/track_row_meta.dart';
import 'package:gui_flutter/widgets/library/track_status_pills.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Content inside one 64 px card: full-height cover, title + second line,
/// stacked tempo/key and the actions menu.
class TrackListCardRow extends StatelessWidget {
  const new({
    required this.track,
    required this.title,
    required this.keyDisplayMode,
    required this.keyColorMode,
    required this.actionsSlot,
    required this.fields,
    required this.showEnergy,
    super.key,
  });

  final LibraryTrackSummary track;
  final String title;
  final KeyDisplayMode keyDisplayMode;
  final KeyColorMode keyColorMode;
  final Widget actionsSlot;
  final List<LibraryRowFieldSetting> fields;
  final bool showEnergy;

  @override
  Widget build(BuildContext context) {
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
    final showRating = trackShowsRating(rating);
    final showColor = trackShowsColorLabel(colorLabel);
    final showBpm = bpm != null;
    final showKey = rawKey.isNotEmpty;
    final right = showBpm || showKey;
    final energy = showEnergy ? track.energy : null;
    final secondLineItems = <TrackPackedFieldItem>[
      if ((track.artist ?? '').trim().isNotEmpty)
        TrackPackedFieldItem(track.artist!.trim()),
      for (final field in visibleTrackFieldValues(track, fields))
        TrackPackedFieldItem(field.text),
      if (energy != null) energyPackedFieldItem(energy),
    ];
    final textStyle = theme.typography.body.sm;

    return LayoutBuilder(
      builder: (context, constraints) {
        final textWidth =
            constraints.maxWidth -
            64 -
            kArtworkGap -
            (right ? 56 + kRowGutter : 0) -
            kRowGutter -
            48;
        var statusMax = textWidth - 6 - 48;
        if (showRating) {
          statusMax -= 40 + 6;
        }
        if (showColor) {
          statusMax -= 10 + 6;
        }
        final showStatus = statusMax >= 24;

        return Row(
          children: [
            TrackArtworkThumb(trackId: track.id, size: 64),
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
                      const SizedBox(width: 6),
                      if (showStatus)
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: statusMax),
                          child: TrackStatusPills(trackId: track.id),
                        ),
                      if (showRating) ...[
                        const SizedBox(width: 6),
                        TrackRatingCell(rating: rating!),
                      ],
                      if (showColor) ...[
                        const SizedBox(width: 6),
                        TrackColorDot(colorLabel: colorLabel!),
                      ],
                    ],
                  ),
                  if (secondLineItems.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    TrackPackedFieldsLine(
                      items: secondLineItems,
                      style: textStyle.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (right) ...[
              const SizedBox(width: kRowGutter),
              SizedBox(
                width: 56,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (showBpm) TrackBpmText(bpm: bpm),
                    if (showBpm && showKey) const SizedBox(height: 6),
                    if (showKey)
                      TrackKeyText(
                        rawKey: rawKey,
                        keyDisplayMode: keyDisplayMode,
                        keyColorMode: keyColorMode,
                        style: textStyle,
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(width: kRowGutter),
            actionsSlot,
          ],
        );
      },
    );
  }
}
