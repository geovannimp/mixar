import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/history_session_row.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/library_source_header.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:silky_scroll/silky_scroll.dart';

/// Sidebar list of performance history sessions.
class HistoryPane extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HistoryPane> createState() => _HistoryPaneState();
}

class _HistoryPaneState extends ConsumerState<HistoryPane> {
  var _creating = false;

  /// Lets a thumb or row press stop an in-flight wheel glide.
  final _listScrollKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final sessions = ref.watch(historySessionsProvider);
    final selectedId = ref.watch(activeHistorySessionIdProvider);
    final canResume = ref.watch(historyCanResumeProvider);
    // The selected row doubles as the cursor while the sidebar owns focus.
    final sidebarFocused =
        ref.watch(libraryFocusZoneProvider) == LibraryFocusZone.sidebar;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactNarrow = narrow && constraints.maxWidth < 360;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LibrarySourceHeader(
              title: 'History',
              count: sessions.asData?.value.length,
              onAdd: _creating ? null : () => unawaited(_newSession()),
              addLabel: 'New session',
              adding: _creating,
            ),
            Expanded(
              child: sessions.when(
                skipLoadingOnReload: true,
                loading: () => const Center(child: MLoader()),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '$e',
                      style: theme.typography.body.sm.copyWith(
                        color: colors.destructive,
                      ),
                    ),
                  ),
                ),
                data: (rows) {
                  if (rows.isEmpty) {
                    return Center(
                      child: Text(
                        'No sessions yet',
                        style: theme.typography.body.sm.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                    );
                  }
                  final resumeSessionId = canResume.maybeWhen(
                    data: (value) => value ? _resumableSessionId(rows) : null,
                    orElse: () => null,
                  );
                  final items = _historyListItems(
                    rows,
                    includeHeadings: narrow,
                  );
                  return SilkyGlideHandoff(
                    scrollKey: _listScrollKey,
                    child: SilkyListView.builder(
                      key: _listScrollKey,
                      physics: mixarScrollPhysics(context),
                      decayLogFactor: kMixarSilkyDecayLogFactor,
                      blockWebOverscrollBehaviorX:
                          kMixarSilkyBlockWebOverscrollBehaviorX,
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        if (item.heading != null) {
                          return SizedBox(
                            height: 36,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: Text(
                                  item.heading!,
                                  style: theme.typography.body.sm.copyWith(
                                    color: colors.mutedForeground,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                        final row = item.session!;
                        return HistorySessionRow(
                          key: ValueKey(row.id),
                          session: row,
                          narrow: narrow,
                          compactNarrow: compactNarrow,
                          selected: row.id == selectedId,
                          focused: sidebarFocused && row.id == selectedId,
                          resumable: row.id == resumeSessionId,
                          onPress: () {
                            ref
                                .read(selectedHistorySessionIdProvider.notifier)
                                .set(row.id);
                            // Focus follows the pointer, the way a row press in
                            // the track list does. On a narrow surface the press
                            // is a page change, so focus goes to the track list
                            // page instead of parking on the sidebar.
                            if (LibraryLayoutScope.maybeOf(context)?.narrow ??
                                false) {
                              ref
                                  .read(libraryFocusZoneProvider.notifier)
                                  .set(LibraryFocusZone.trackList);
                              ref
                                  .read(libraryNarrowPageProvider.notifier)
                                  .set(LibraryNarrowPage.content);
                            } else {
                              ref
                                  .read(libraryFocusZoneProvider.notifier)
                                  .set(LibraryFocusZone.sidebar);
                            }
                          },
                          onResume: () => unawaited(_resumeSession()),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  static List<_HistoryListItem> _historyListItems(
    List<HistorySessionSummary> rows, {
    required bool includeHeadings,
  }) {
    if (!includeHeadings) {
      return [for (final row in rows) _HistoryListItem(session: row)];
    }
    final items = <_HistoryListItem>[];
    String? lastDay;
    for (final row in rows) {
      final day = historyDayKey(row.startedAt);
      if (day != lastDay) {
        items.add(_HistoryListItem(heading: historyDayHeading(row.startedAt)));
        lastDay = day;
      }
      items.add(_HistoryListItem(session: row));
    }
    return items;
  }

  static String? _resumableSessionId(List<HistorySessionSummary> rows) {
    for (final row in rows) {
      if (row.closed) {
        return row.id;
      }
    }
    return null;
  }

  Future<void> _newSession() async {
    setState(() => _creating = true);
    ref.read(appNoticeProvider.notifier).clear();
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      await transport.historyNewSession();
      invalidateHistory(ref);
    } catch (e) {
      if (mounted) {
        ref.read(appNoticeProvider.notifier).setError('$e');
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  Future<void> _resumeSession() async {
    ref.read(appNoticeProvider.notifier).clear();
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      await transport.historyResumeSession();
      invalidateHistory(ref);
    } catch (e) {
      if (mounted) {
        ref.read(appNoticeProvider.notifier).setError('$e');
      }
    }
  }
}

class _HistoryListItem {
  const new({this.heading, this.session});

  final String? heading;
  final HistorySessionSummary? session;
}
