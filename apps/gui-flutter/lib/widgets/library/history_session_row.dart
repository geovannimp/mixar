import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/library/artwork_cache.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/history_cover_mosaic.dart';
import 'package:gui_flutter/widgets/library/history_live_marker.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:gui_flutter/widgets/library/library_nav_row.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

export 'history_cover_mosaic.dart' show HistoryCoverMosaic;
export 'history_live_marker.dart' show HistoryLiveMarker;

/// One session row in the source list: cover mosaic, title, metadata line,
/// live/resume marker. Requests its preview per mounted (visible) row.
class HistorySessionRow extends ConsumerWidget {
  const new({
    required this.session,
    required this.selected,
    required this.focused,
    required this.narrow,
    required this.compactNarrow,
    required this.resumable,
    required this.onPress,
    required this.onResume,
    super.key,
  });

  final HistorySessionSummary session;
  final bool selected;
  final bool focused;
  final bool narrow;

  /// Narrow pages under 360 px beside the rail shrink covers to 44 and turn the
  /// live pill into a dot.
  final bool compactNarrow;
  final bool resumable;
  final VoidCallback onPress;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref
        .watch(historySessionPreviewProvider(session.id))
        .when(
          skipLoadingOnReload: true,
          data: (value) => value,
          loading: () => HistoryPreviewData.empty,
          error: (_, _) => HistoryPreviewData.empty,
        );
    final artwork = ref.watch(artworkCacheProvider);
    final mosaicSize = narrow ? (compactNarrow ? 44.0 : 56.0) : 40.0;
    final plays = session.entryCount == 1
        ? '1 play'
        : '${session.entryCount} plays';
    final bpmRange = formatHistoryBpmRange(preview.minBpm, preview.maxBpm);
    final dateOrTime = narrow
        ? historyClockLabel(session.startedAt)
        : historyRowDateLabel(session.startedAt);
    final metadata = [
      dateOrTime,
      plays,
      if (bpmRange.isNotEmpty) bpmRange,
    ].join(' · ');

    final trailing = resumable
        ? LibraryIconButton(
            icon: LucideIcons.iterationCw,
            semanticsLabel: 'Resume ${session.title}',
            tip: 'Resume ${session.title}',
            visualSize: 40,
            iconSize: 20,
            pressWidth: 48,
            outlined: true,
            onPress: onResume,
          )
        : session.closed
        ? null
        : HistoryLiveMarker(compact: narrow ? compactNarrow : true);

    return LibraryNavRow(
      title: session.title,
      height: narrow ? 80 : 68,
      selected: selected,
      focused: focused,
      leading: HistoryCoverMosaic(
        tracks: preview.tracks,
        artwork: artwork,
        size: mosaicSize,
      ),
      trailing: trailing,
      onPress: onPress,
      // LibraryNavRow renders subtitle with the compact 12px token; the session
      // metadata line is long, so it uses its own row via subtitle text pass.
      subtitle: metadata,
    );
  }
}
