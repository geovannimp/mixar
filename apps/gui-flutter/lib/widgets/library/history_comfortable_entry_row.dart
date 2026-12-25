import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/history_deck_badge.dart';
import 'package:gui_flutter/widgets/library/history_detail_pane.dart';
import 'package:gui_flutter/widgets/library/history_index_badge.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/track_row_meta.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// A history play: play number, deck badge, title over artist/play span/
/// duration, tempo and key columns (stacked when narrow), and the menu.
class HistoryComfortableEntryRow extends StatelessWidget {
  const new({
    required this.index,
    required this.entry,
    required this.keyDisplayMode,
    required this.keyColorMode,
    required this.actionsSlot,
    super.key,
  });

  final int index;
  final HistoryEntryInfo entry;
  final KeyDisplayMode keyDisplayMode;
  final KeyColorMode keyColorMode;
  final Widget actionsSlot;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final title = historyEntryDisplayTitle(entry);
    final artist = entry.artist?.trim() ?? '';
    final span = formatHistoryPlaySpan(entry.startedAt, entry.endedAt);
    final played = formatPlayedDurationMs(entry.playedDurationMs);
    final parts = <String>[
      if (artist.isNotEmpty) artist,
      span,
      if (played != '—') played,
    ];
    final bpm = entry.bpm;
    final rawKey = entry.key?.trim() ?? '';
    final showBpm = bpm != null;
    final showKey = rawKey.isNotEmpty;
    final mutedStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
    );

    final Widget trailingMeta;
    if (narrow) {
      trailingMeta = showBpm || showKey
          ? SizedBox(
              width: 56,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (showBpm)
                    TrackBpmText(bpm: bpm, style: theme.typography.mono.sm),
                  if (showBpm && showKey) const SizedBox(height: 6),
                  if (showKey)
                    TrackKeyText(
                      rawKey: rawKey,
                      keyDisplayMode: keyDisplayMode,
                      keyColorMode: keyColorMode,
                      style: theme.typography.body.sm,
                    ),
                ],
              ),
            )
          : const SizedBox.shrink();
    } else {
      trailingMeta = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showBpm)
            SizedBox(
              width: kBpmColumnWidth,
              child: Align(
                alignment: Alignment.centerRight,
                child: TrackBpmText(bpm: bpm),
              ),
            ),
          if (showBpm && showKey) const SizedBox(width: kRowGutter),
          if (showKey)
            SizedBox(
              width: kKeyColumnWidth,
              child: Align(
                alignment: Alignment.centerRight,
                child: TrackKeyText(
                  rawKey: rawKey,
                  keyDisplayMode: keyDisplayMode,
                  keyColorMode: keyColorMode,
                  style: theme.typography.body.md,
                ),
              ),
            ),
        ],
      );
    }

    return Row(
      children: [
        IndexBadge(index: index),
        const SizedBox(width: kRowGutter),
        DeckBadge(deck: entry.deck),
        const SizedBox(width: kRowGutter),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.md.copyWith(
                  color: theme.colors.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              TrackPackedFieldsLine(
                items: [for (final part in parts) TrackPackedFieldItem(part)],
                style: mutedStyle,
              ),
            ],
          ),
        ),
        if (narrow) ...[
          if (showBpm || showKey) ...[
            const SizedBox(width: kRowGutter),
            trailingMeta,
          ],
        ] else ...[
          if (showBpm || showKey) ...[
            const SizedBox(width: kRowGutter),
            trailingMeta,
          ],
        ],
        const SizedBox(width: kRowGutter),
        actionsSlot,
      ],
    );
  }
}
