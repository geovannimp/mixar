import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/library_row_fields.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/track_artwork_thumb.dart';
import 'package:gui_flutter/widgets/library/track_energy_cell.dart';
import 'package:gui_flutter/widgets/library/track_row_meta.dart';
import 'package:gui_flutter/widgets/library/track_status_pills.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One-line compact row: 48 high, 32 px cover, fixed trailing columns.
class TrackListCompactRow extends StatelessWidget {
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
    final theme = context.theme;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final textStyle = theme.typography.body.sm;
    final durationEnabled = libraryRowFieldShown(
      fields,
      LibraryRowFieldSetting.duration,
    );
    final bpmEnabled = libraryRowFieldShown(fields, LibraryRowFieldSetting.bpm);
    final keyEnabled = libraryRowFieldShown(fields, LibraryRowFieldSetting.key);
    final ratingEnabled = libraryRowFieldShown(
      fields,
      LibraryRowFieldSetting.rating,
    );
    final colorEnabled = libraryRowFieldShown(
      fields,
      LibraryRowFieldSetting.color,
    );
    final durationMs = durationEnabled ? track.durationMs : null;
    final bpm = bpmEnabled ? track.bpm : null;
    final rawKey = keyEnabled ? track.key ?? '' : '';
    final rating = ratingEnabled ? track.rating : null;
    final colorLabel = colorEnabled ? track.colorLabel : null;
    final duration = formatTrackDuration(durationMs);
    final hasDuration = duration.isNotEmpty;
    final hasColor = trackShowsColorLabel(colorLabel);
    final hasRating = trackShowsRating(rating);
    final hasBpm = bpm != null;
    final hasKey = rawKey.isNotEmpty;

    final candidates = <({Widget widget, double width})>[];
    if (durationEnabled) {
      candidates.add((
        width: kDurationColumnWidth,
        widget: SizedBox(
          width: kDurationColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasDuration
                ? Text(
                    duration,
                    maxLines: 1,
                    style: theme.typography.mono.sm.copyWith(
                      color: theme.colors.mutedForeground,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                : null,
          ),
        ),
      ));
    }
    if (showEnergy) {
      candidates.add((
        width: kTrackEnergyColumnWidth,
        widget: TrackEnergyCell(energy: track.energy),
      ));
    }
    if (colorEnabled) {
      candidates.add((
        width: kColorColumnWidth,
        widget: SizedBox(
          width: kColorColumnWidth,
          child: Center(
            child: hasColor ? TrackColorDot(colorLabel: colorLabel!) : null,
          ),
        ),
      ));
    }
    if (ratingEnabled) {
      candidates.add((
        width: kRatingColumnWidth,
        widget: SizedBox(
          width: kRatingColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasRating
                ? TrackRatingCell(rating: rating!, alignEnd: true)
                : null,
          ),
        ),
      ));
    }
    if (bpmEnabled) {
      candidates.add((
        width: kBpmColumnWidth,
        widget: SizedBox(
          width: kBpmColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasBpm
                ? TrackBpmText(bpm: bpm, style: theme.typography.mono.sm)
                : null,
          ),
        ),
      ));
    }
    if (keyEnabled) {
      candidates.add((
        width: kKeyColumnWidth,
        widget: SizedBox(
          width: kKeyColumnWidth,
          child: Align(
            alignment: Alignment.centerRight,
            child: hasKey
                ? TrackKeyText(
                    rawKey: rawKey,
                    keyDisplayMode: keyDisplayMode,
                    keyColorMode: keyColorMode,
                    style: textStyle,
                  )
                : null,
          ),
        ),
      ));
    }
    final actionsWidth = trackActionsColumnWidth(narrow);

    return LayoutBuilder(
      builder: (context, constraints) {
        final kept = [...candidates];
        double usedWith(List<({Widget widget, double width})> items) {
          final gaps = (2 + items.length) * kRowGutter;
          return artSize +
              actionsWidth +
              gaps +
              items.fold<double>(0, (sum, item) => sum + item.width);
        }

        while (kept.isNotEmpty &&
            constraints.maxWidth - usedWith(kept) < kMinTitleWidth) {
          kept.removeAt(0);
        }

        final children = <Widget>[
          TrackArtworkThumb(trackId: track.id, size: artSize),
          const SizedBox(width: kRowGutter),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyle.copyWith(
                      color: theme.colors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if ((track.artist ?? '').trim().isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      track.artist!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textStyle.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                ],
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: TrackStatusPills(trackId: track.id),
                ),
              ],
            ),
          ),
        ];
        for (final item in kept) {
          children.add(const SizedBox(width: kRowGutter));
          children.add(item.widget);
        }
        children.add(const SizedBox(width: kRowGutter));
        children.add(actionsSlot);
        return Row(children: children);
      },
    );
  }
}
