import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/utils/collection_actions.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/create_collection_dialog.dart';
import 'package:gui_flutter/widgets/library/history_comfortable_entry_row.dart';
import 'package:gui_flutter/widgets/library/history_deck_badge.dart';
import 'package:gui_flutter/widgets/library/history_index_badge.dart';
import 'package:gui_flutter/widgets/library/history_row_layout.dart';
import 'package:gui_flutter/widgets/library/history_session_actions_menu.dart';
import 'package:gui_flutter/widgets/library/library_content_header.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/library_list_message.dart';
import 'package:gui_flutter/widgets/library/library_row_density_button.dart';
import 'package:gui_flutter/widgets/library/library_row_layout_switch.dart';
import 'package:gui_flutter/widgets/library/track_list_view.dart';
import 'package:gui_flutter/widgets/library/track_row_meta.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Width of the leading `#` column.
/// Session detail: entry list + session actions.
class HistoryDetailPane extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final sessionId = ref.watch(activeHistorySessionIdProvider);
    final sessions =
        ref.watch(historySessionsProvider).asData?.value ?? const [];
    HistorySessionSummary? session;
    for (final row in sessions) {
      if (row.id == sessionId) {
        session = row;
        break;
      }
    }
    final entries = ref.watch(filteredHistoryEntriesProvider);
    final allEntries = ref.watch(historyEntriesProvider).asData?.value;
    final rawDensity = ref.watch(libraryRowDensityProvider);
    final density = effectiveLibraryRowDensity(rawDensity, cardsOffered: false);
    final (keyDisplayMode, keyColorMode) = ref.watch(
      appSettingsProvider.select((settings) {
        final value = settings.maybeWhen(
          data: (s) => s,
          orElse: defaultAppSettings,
        );
        return (
          keyModeFromSettings(value.keyDisplayMode),
          keyColorModeFromSettings(value.keyColorMode),
        );
      }),
    );

    if (sessionId == null) {
      return LibraryListMessage(
        'Select a history session',
        color: theme.colors.mutedForeground,
      );
    }

    final preview = ref
        .watch(historySessionPreviewProvider(sessionId))
        .when(
          skipLoadingOnReload: true,
          data: (value) => value,
          loading: () => HistoryPreviewData.empty,
          error: (_, _) => HistoryPreviewData.empty,
        );
    final summaryParts = <String>[
      if (session != null) historyDateTimeLabel(session.startedAt),
      if (session != null)
        session.entryCount == 1 ? '1 play' : '${session.entryCount} plays',
      if (formatHistoryBpmRange(preview.minBpm, preview.maxBpm) case final range
          when range.isNotEmpty)
        range,
    ];
    final title = session?.title ?? 'History';
    final subtitle = summaryParts.isEmpty ? null : summaryParts.join(' · ');
    final menu = HistorySessionActionsMenu(
      sessionId: sessionId,
      session: session,
    );
    final onFilterChanged = (String value) =>
        ref.read(historyEntryFilterProvider.notifier).set(value);

    final Widget header;
    if (narrow) {
      header = LibraryNarrowContentChrome(
        title: title,
        subtitle: subtitle,
        filterHint: 'Filter entries…',
        onFilterChanged: onFilterChanged,
        layoutButton: LibraryRowDensityButton(density: density),
        menu: menu,
      );
    } else {
      header = LibraryDockToolbar(
        title: title,
        subtitle: subtitle,
        filterHint: 'Filter entries…',
        onFilterChanged: onFilterChanged,
        layoutSwitch: LibraryRowLayoutSwitch(
          selected: density,
          offerCards: false,
          onSelected: (next) =>
              ref.read(libraryRowDensityOverrideProvider.notifier).set(next),
        ),
        layoutSwitchWidth: 88,
        menu: menu,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: TrackListView<HistoryEntryInfo>(
            items: entries,
            density: density,
            // Keep the previous entries on screen while the session reloads,
            // instead of flashing the loader (the history list's behaviour).
            skipLoadingOnReload: true,
            idOf: (entry) => entry.id,
            payloadOf: (ref, entry) => payloadFromHistoryEntry(entry),
            rowBuilder: (context, ref, index, entry, density, slot) =>
                density.isCompact
                ? _CompactEntryRow(
                    index: index,
                    entry: entry,
                    keyDisplayMode: keyDisplayMode,
                    keyColorMode: keyColorMode,
                    actionsSlot: slot,
                  )
                : HistoryComfortableEntryRow(
                    index: index,
                    entry: entry,
                    keyDisplayMode: keyDisplayMode,
                    keyColorMode: keyColorMode,
                    actionsSlot: slot,
                  ),
            emptyBuilder: (context) => LibraryListMessage(
              (allEntries != null && allEntries.isEmpty)
                  ? 'No plays logged in this session'
                  : 'No matching entries',
              color: theme.colors.mutedForeground,
            ),
            errorBuilder: (context, e) =>
                LibraryListMessage('$e', color: theme.colors.destructive),
          ),
        ),
      ],
    );
  }

  static Future<void> renameSession(
    BuildContext context,
    WidgetRef ref,
    HistorySessionSummary session,
  ) async {
    var title = session.title;
    final next = await showMixarDialog<String?>(
      context: context,
      builder: (context) {
        return MixarDialog(
          title: 'Rename session',
          actions: [
            AppButton(
              variant: .outline,
              onPress: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            AppButton(
              onPress: () => Navigator.of(context).pop(title.trim()),
              child: const Text('Save'),
            ),
          ],
          child: MixarInput(initialValue: title, onChanged: (v) => title = v),
        );
      },
    );
    if (next == null || next.isEmpty || !context.mounted) {
      return;
    }
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      await transport.renameHistorySession(sessionId: session.id, title: next);
      invalidateHistory(ref);
    } catch (e) {
      ref.read(appNoticeProvider.notifier).setError('$e');
    }
  }

  static Future<void> exportSession(
    BuildContext context,
    WidgetRef ref,
    String sessionId, {
    String? sessionTitle,
  }) async {
    try {
      // Read the transport before any await: `ref` may be gone once the
      // dialogs return, and a disposed widget must not be touched again.
      final transport = await ref.read(libraryTransportProvider.future);
      if (!context.mounted) return;
      final format = await showMixarDialog<HistoryExportFormatSetting?>(
        context: context,
        builder: (context) {
          return MixarDialog(
            title: 'Export history session',
            description: sessionTitle != null && sessionTitle.trim().isNotEmpty
                ? sessionTitle
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (label, value) in [
                  ('CSV', HistoryExportFormatSetting.csv),
                  ('M3U8', HistoryExportFormatSetting.m3U8),
                  ('Plain text', HistoryExportFormatSetting.txt),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AppButton(
                      variant: .outline,
                      onPress: () => Navigator.of(context).pop(value),
                      child: Text(label),
                    ),
                  ),
              ],
            ),
          );
        },
      );
      if (format == null || !context.mounted) {
        return;
      }
      final (ext, mimeType) = switch (format) {
        HistoryExportFormatSetting.csv => ('csv', 'text/csv'),
        HistoryExportFormatSetting.m3U8 => ('m3u8', 'audio/x-mpegurl'),
        HistoryExportFormatSetting.txt => ('txt', 'text/plain'),
      };
      final fileName = _historyExportFileName(sessionTitle, ext);
      // The Rust side writes the file. Web and Android are the exceptions: web
      // has no save-location dialog, and Android's Storage Access Framework
      // hands back a `content://` URI that Rust cannot open, so the platform
      // writes those bytes instead.
      if (kIsWeb || defaultTargetPlatform == TargetPlatform.android) {
        final body = await transport.renderHistorySession(
          sessionId: sessionId,
          format: format,
        );
        await FilePicker.saveFile(
          dialogTitle: 'Export history session',
          fileName: fileName,
          bytes: utf8.encode(body),
          mimeType: mimeType,
        );
        return;
      }
      final location = await getSaveLocation(
        suggestedName: fileName,
        confirmButtonText: 'Export',
        acceptedTypeGroups: [
          XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
        ],
      );
      if (location == null) {
        return;
      }
      await transport.exportHistorySession(
        sessionId: sessionId,
        format: format,
        destPath: location.path,
      );
    } catch (e) {
      ref.read(appNoticeProvider.notifier).setError('$e');
    }
  }

  static Future<void> createCollectionFromHistory(
    BuildContext context,
    WidgetRef ref,
    String sessionId,
    String? sessionTitle,
  ) async {
    final result = await showCreateCollectionDialog(
      context,
      input: CreateCollectionInput(
        initialName: sessionTitle ?? 'History session',
        initialType: CreateCollectionType.playlist,
        historySessionId: sessionId,
      ),
    );
    if (result == null || !context.mounted) {
      return;
    }
    final collection = await createCollection(
      ref,
      result,
      historySessionId: sessionId,
    );
    if (collection != null) {
      selectCreatedCollection(ref, collection);
    }
  }

  static Future<void> deleteSession(
    BuildContext context,
    WidgetRef ref,
    String sessionId,
  ) async {
    final confirmed = await showMixarConfirm<bool>(
      context: context,
      title: 'Delete this session?',
      body: 'Removes the XSPF file and index row.',
      actions: const [
        MixarDialogAction(
          label: 'Cancel',
          value: false,
          variant: MixarButtonVariant.outline,
        ),
        MixarDialogAction(
          label: 'Delete',
          value: true,
          variant: MixarButtonVariant.destructive,
        ),
      ],
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      await transport.deleteHistorySession(sessionId: sessionId);
      ref.read(selectedHistorySessionIdProvider.notifier).set(null);
      invalidateHistory(ref);
    } catch (e) {
      ref.read(appNoticeProvider.notifier).setError('$e');
    }
  }
}

/// Single dense line: `#` deck title … length BPM key.
class _CompactEntryRow extends StatelessWidget {
  const new({
    required this.index,
    required this.entry,
    required this.keyDisplayMode,
    required this.keyColorMode,
    required this.actionsSlot,
  });

  final KeyDisplayMode keyDisplayMode;
  final KeyColorMode keyColorMode;
  final Widget actionsSlot;
  final int index;
  final HistoryEntryInfo entry;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final title = historyEntryDisplayTitle(entry);
    final played = formatPlayedDurationMs(entry.playedDurationMs);
    final bpm = entry.bpm;
    final rawKey = entry.key?.trim() ?? '';
    final candidates = <({Widget widget, double width})>[
      if (played != '—')
        (
          width: kDurationColumnWidth,
          widget: SizedBox(
            width: kDurationColumnWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                played,
                maxLines: 1,
                style: theme.typography.mono.sm.copyWith(
                  color: theme.colors.mutedForeground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      if (bpm != null)
        (
          width: kBpmColumnWidth,
          widget: SizedBox(
            width: kBpmColumnWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: TrackBpmText(bpm: bpm, style: theme.typography.mono.sm),
            ),
          ),
        ),
      if (rawKey.isNotEmpty)
        (
          width: kKeyColumnWidth,
          widget: SizedBox(
            width: kKeyColumnWidth,
            child: Align(
              alignment: Alignment.centerRight,
              child: TrackKeyText(
                rawKey: rawKey,
                keyDisplayMode: keyDisplayMode,
                keyColorMode: keyColorMode,
                style: theme.typography.body.sm,
              ),
            ),
          ),
        ),
    ];
    final actionsWidth = trackActionsColumnWidth(narrow);
    return LayoutBuilder(
      builder: (context, constraints) {
        final kept = [...candidates];
        double usedWith(List<({Widget widget, double width})> items) {
          return kHistoryLeadingWidth +
              actionsWidth +
              (items.length + 1) * kRowGutter +
              items.fold<double>(0, (sum, item) => sum + item.width);
        }

        while (kept.isNotEmpty &&
            constraints.maxWidth - usedWith(kept) < kMinTitleWidth) {
          kept.removeAt(0);
        }
        return Row(
          children: [
            IndexBadge(index: index),
            const SizedBox(width: kRowGutter),
            DeckBadge(deck: entry.deck),
            const SizedBox(width: kRowGutter),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final item in kept) ...[
              const SizedBox(width: kRowGutter),
              item.widget,
            ],
            const SizedBox(width: kRowGutter),
            actionsSlot,
          ],
        );
      },
    );
  }
}

String _historyExportFileName(String? sessionTitle, String ext) {
  final raw = sessionTitle?.trim();
  final base = (raw != null && raw.isNotEmpty) ? raw : 'history-session';
  final safe = base.replaceAll(RegExp(r'[<>:"/\\|?*]'), '-');
  return '$safe.$ext';
}

/// `start → end` for a play, dropping the duplicated date when the play stayed
/// on one local day. Entries crossing midnight keep both full timestamps, and
/// an open entry ends at `live`.
String formatHistoryPlaySpan(String startedAt, String? endedAt) {
  final start = DateTime.tryParse(startedAt)?.toLocal();
  final end = endedAt == null ? null : DateTime.tryParse(endedAt)?.toLocal();
  final sameDay =
      start != null &&
      end != null &&
      start.year == end.year &&
      start.month == end.month &&
      start.day == end.day;
  final startText = sameDay
      ? _clockLabel(start)
      : formatHistoryTimestamp(startedAt);
  final endText = endedAt == null
      ? 'live'
      : sameDay
      ? _clockLabel(end)
      : formatHistoryTimestamp(endedAt);
  return '$startText → $endText';
}

String _clockLabel(DateTime time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}
