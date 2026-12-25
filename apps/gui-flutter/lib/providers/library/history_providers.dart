import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/artwork_cache.dart';
import 'package:gui_flutter/providers/library/history_refresh.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';

final historySessionsProvider = FutureProvider<List<HistorySessionSummary>>((
  ref,
) async {
  ref.watch(historyRefreshTickProvider);
  final transport = await ref.watch(libraryTransportProvider.future);
  return transport.listHistorySessions();
});

class HistoryPreviewTrackData {
  const new({required this.trackId, required this.location});

  final String? trackId;
  final String location;
}

class HistoryPreviewData {
  const new({required this.tracks, this.minBpm, this.maxBpm});

  static const empty = HistoryPreviewData(tracks: []);

  final List<HistoryPreviewTrackData> tracks;
  final double? minBpm;
  final double? maxBpm;
}

class _HistoryPreviewFetch {
  const new({
    required this.sessionId,
    required this.tracks,
    this.minBpm,
    this.maxBpm,
  });

  final String sessionId;
  final List<HistoryPreviewTrackData> tracks;
  final double? minBpm;
  final double? maxBpm;
}

Future<_HistoryPreviewFetch> _fetchHistoryPreview(
  LibraryTransport transport,
  String sessionId,
) async {
  try {
    final preview = await transport.historySessionPreview(sessionId: sessionId);
    return _HistoryPreviewFetch(
      sessionId: sessionId,
      tracks: [
        for (final track in preview.tracks.take(4))
          HistoryPreviewTrackData(
            trackId: track.trackId,
            location: track.location,
          ),
      ],
      minBpm: preview.minBpm,
      maxBpm: preview.maxBpm,
    );
  } on Object {
    return _HistoryPreviewFetch(sessionId: sessionId, tracks: const []);
  }
}

/// Cached summaries for every history session in one provider, refreshed with
/// [historyRefreshTickProvider], so a refresh tick resolves unresolved cover
/// paths once for the whole list instead of once per mounted row.
///
/// Missing/unreadable files and transport failures render as empty previews,
/// so rows still work with plain tiles.
final historySessionPreviewsProvider =
    FutureProvider<Map<String, HistoryPreviewData>>((ref) async {
      ref.watch(historyRefreshTickProvider);
      final sessions = await ref.watch(historySessionsProvider.future);
      final transport = await ref.watch(libraryTransportProvider.future);
      final fetched = await Future.wait([
        for (final session in sessions)
          _fetchHistoryPreview(transport, session.id),
      ]);

      final unresolved = <String>{
        for (final preview in fetched)
          for (final track in preview.tracks)
            if (track.trackId == null || track.trackId!.isEmpty)
              normalizeHistoryLocation(track.location),
      }..remove('');
      final resolvedPreviews = [...fetched];
      if (unresolved.isNotEmpty) {
        try {
          final resolved = await transport.resolveTracksForPaths(
            paths: unresolved.toList(),
          );
          final byPath = {
            for (final hit in resolved)
              normalizeHistoryLocation(hit.requestPath): hit.track.id,
          };
          for (var i = 0; i < resolvedPreviews.length; i++) {
            final preview = resolvedPreviews[i];
            resolvedPreviews[i] = _HistoryPreviewFetch(
              sessionId: preview.sessionId,
              tracks: [
                for (final track in preview.tracks)
                  if (track.trackId == null || track.trackId!.isEmpty)
                    HistoryPreviewTrackData(
                      trackId: byPath[normalizeHistoryLocation(track.location)],
                      location: track.location,
                    )
                  else
                    track,
              ],
              minBpm: preview.minBpm,
              maxBpm: preview.maxBpm,
            );
          }
        } on Object {
          // Cover resolution is best-effort; plain tiles are the fallback.
        }
      }

      final ids = [
        for (final preview in resolvedPreviews)
          for (final track in preview.tracks)
            if (track.trackId case final id? when id.isNotEmpty) id,
      ];
      if (ids.isNotEmpty) {
        unawaited(ref.read(artworkCacheProvider.notifier).ensureLoaded(ids));
      }
      return {
        for (final preview in resolvedPreviews)
          preview.sessionId: HistoryPreviewData(
            tracks: preview.tracks,
            minBpm: preview.minBpm,
            maxBpm: preview.maxBpm,
          ),
      };
    });

/// One session's slice of the batched preview map.
final historySessionPreviewProvider =
    FutureProvider.family<HistoryPreviewData, String>((ref, sessionId) async {
      final previews = await ref.watch(historySessionPreviewsProvider.future);
      return previews[sessionId] ?? HistoryPreviewData.empty;
    });

final historyCanResumeProvider = FutureProvider<bool>((ref) async {
  ref.watch(historyRefreshTickProvider);
  final transport = await ref.watch(libraryTransportProvider.future);
  return transport.historyCanResume();
});

final selectedHistorySessionIdProvider =
    NotifierProvider<SelectedHistorySessionId, String?>(
      SelectedHistorySessionId.new,
    );

class SelectedHistorySessionId extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? id) => state = id;
}

final activeHistorySessionIdProvider = Provider<String?>((ref) {
  final selected = ref.watch(selectedHistorySessionIdProvider);
  final sessions = ref.watch(historySessionsProvider).asData?.value;
  if (sessions == null || sessions.isEmpty) {
    return null;
  }
  if (selected != null && sessions.any((s) => s.id == selected)) {
    return selected;
  }
  return sessions.first.id;
});

final historyEntriesProvider = FutureProvider<List<HistoryEntryInfo>>((
  ref,
) async {
  final sessionId = ref.watch(activeHistorySessionIdProvider);
  if (sessionId == null) {
    return const [];
  }
  ref.watch(historyRefreshTickProvider);
  final transport = await ref.watch(libraryTransportProvider.future);
  return transport.historySessionEntries(sessionId: sessionId);
});

/// Open (unclosed) history session, if any.
final openHistorySessionIdProvider = Provider<String?>((ref) {
  final sessions = ref.watch(historySessionsProvider).asData?.value;
  if (sessions == null) {
    return null;
  }
  for (final session in sessions) {
    if (!session.closed) {
      return session.id;
    }
  }
  return null;
});

/// Track ids / filesystem paths committed in the open history session.
class SessionPlayedKeys extends Equatable {
  const new({required this.trackIds, required this.paths});

  final Set<String> trackIds;
  final Set<String> paths;

  static const empty = SessionPlayedKeys(trackIds: {}, paths: {});

  bool matches({String? trackId, String? path}) {
    if (trackId != null && trackId.isNotEmpty && trackIds.contains(trackId)) {
      return true;
    }
    if (path != null && path.isNotEmpty && paths.contains(path)) {
      return true;
    }
    return false;
  }

  @override
  List<Object?> get props => [trackIds, paths];
}

/// Whether library-table dimming needs a repaint for [next] vs [previous].
///
/// History often re-emits the same track set (e.g. pause writes `ended_at`);
/// that must not tear down the track table.
bool sessionPlayedDimSetChanged(
  SessionPlayedKeys? previous,
  SessionPlayedKeys? next,
) => previous != next;

/// Convert history XSPF `location` (often `file://…`) to a filesystem path.
String normalizeHistoryLocation(String location) {
  if (location.startsWith('file://')) {
    try {
      return Uri.parse(location).toFilePath();
    } catch (_) {
      return location.substring('file://'.length);
    }
  }
  return location;
}

SessionPlayedKeys sessionPlayedKeysFromEntries(
  Iterable<HistoryEntryInfo> entries,
) {
  final trackIds = <String>{};
  final paths = <String>{};
  for (final entry in entries) {
    final id = entry.trackId;
    if (id != null && id.isNotEmpty) {
      trackIds.add(id);
    }
    final path = normalizeHistoryLocation(entry.location);
    if (path.isNotEmpty) {
      paths.add(path);
    }
  }
  return SessionPlayedKeys(trackIds: trackIds, paths: paths);
}

/// Keys for rows to dim when Settings → Library → Dim played tracks is on.
final sessionPlayedKeysProvider = FutureProvider<SessionPlayedKeys>((
  ref,
) async {
  final dimPlayed = ref.watch(
    appSettingsProvider.select((settings) {
      final value = settings.asData?.value;
      return value != null && value.historyEnabled && value.dimPlayedTracks;
    }),
  );
  if (!dimPlayed) {
    return SessionPlayedKeys.empty;
  }
  ref.watch(historyRefreshTickProvider);
  final sessionId = ref.watch(openHistorySessionIdProvider);
  if (sessionId == null) {
    return SessionPlayedKeys.empty;
  }
  final transport = await ref.watch(libraryTransportProvider.future);
  final entries = await transport.historySessionEntries(sessionId: sessionId);
  return sessionPlayedKeysFromEntries(entries);
});

/// Sync view of [sessionPlayedKeysProvider]. Equal key sets do not notify
/// (FutureProvider still flaps through loading on every history tick).
/// Prefer `AsyncValue.value` over `AsyncValue.asData` so a refresh keeps the
/// previous key set while loading (avoids undim/redim flicker).
final sessionPlayedKeysValueProvider = Provider<SessionPlayedKeys>((ref) {
  return ref.watch(sessionPlayedKeysProvider).value ?? SessionPlayedKeys.empty;
});

/// Per-row dim flag. Notifies only when this row's dim bool flips — pause /
/// ended_at history writes must not rebuild Opacity for already-dimmed rows.
final sessionTrackDimmedProvider = Provider.family<bool, (String, String)>((
  ref,
  trackKey,
) {
  final (trackId, path) = trackKey;
  return ref
      .watch(sessionPlayedKeysValueProvider)
      .matches(trackId: trackId, path: path);
});

class HistoryEntryFilter extends Notifier<String> {
  @override
  String build() => '';

  void set(String value) => state = value;
}

final historyEntryFilterProvider = NotifierProvider<HistoryEntryFilter, String>(
  HistoryEntryFilter.new,
);

String historyEntryDisplayTitle(HistoryEntryInfo entry) {
  if (entry.title?.isNotEmpty ?? false) {
    return entry.title!;
  }
  final slash = entry.location.lastIndexOf('/');
  return slash >= 0 ? entry.location.substring(slash + 1) : entry.location;
}

/// Drag payload for a logged play, mirroring the library track payload: an
/// entry with a stable track id loads through the library, otherwise by the
/// normalized filesystem path.
TrackDragPayload payloadFromHistoryEntry(HistoryEntryInfo entry) {
  final path = normalizeHistoryLocation(entry.location);
  final trackId = entry.trackId;
  final inLibrary = trackId != null && trackId.isNotEmpty;
  return TrackDragPayload(
    source: inLibrary ? TrackDragSource.library : TrackDragSource.filesystem,
    trackId: inLibrary ? trackId : null,
    path: path,
    title: trackDisplayTitle(
      title: historyEntryDisplayTitle(entry),
      path: path,
    ),
  );
}

bool historyEntryMatchesFilter(HistoryEntryInfo entry, String filter) {
  if (filter.isEmpty) {
    return true;
  }
  final haystack = [
    historyEntryDisplayTitle(entry),
    entry.artist ?? '',
    entry.album ?? '',
    entry.key ?? '',
    entry.isrc ?? '',
    deckDisplayLabel(entry.deck),
    fileNameFromPath(entry.location),
    entry.location,
  ].join('\n').toLowerCase();
  return haystack.contains(filter);
}

final filteredHistoryEntriesProvider =
    Provider<AsyncValue<List<HistoryEntryInfo>>>((ref) {
      final filter = ref.watch(historyEntryFilterProvider).trim().toLowerCase();
      final entries = ref.watch(historyEntriesProvider);
      return entries.whenData((list) {
        if (filter.isEmpty) {
          return list;
        }
        return [
          for (final entry in list)
            if (historyEntryMatchesFilter(entry, filter)) entry,
        ];
      });
    });

void invalidateHistory(WidgetRef ref) {
  ref.read(historyRefreshTickProvider.notifier).bump();
  ref.invalidate(collectionsProvider);
}

/// Apply history settings once settings + library transports are ready.
final historySettingsBootstrapProvider = Provider<void>((ref) {
  final settings = ref.watch(
    appSettingsProvider.select((async) {
      final value = async.asData?.value;
      if (value == null) {
        return null;
      }
      return (
        enabled: value.historyEnabled,
        sessionIdleMinutes: value.historySessionIdleMinutes,
        minPlaySeconds: value.historyMinPlaySeconds,
        minDeckVolume: value.historyMinDeckVolume,
      );
    }),
  );
  final library = ref.watch(libraryTransportProvider);
  if (settings != null && library is AsyncData<LibraryTransport>) {
    unawaited(
      library.value.applyHistorySettings(
        enabled: settings.enabled,
        sessionIdleMinutes: settings.sessionIdleMinutes,
        minPlaySeconds: settings.minPlaySeconds,
        minDeckVolume: settings.minDeckVolume,
      ),
    );
  }
});

String formatHistoryTimestamp(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed != null) {
    final local = parsed.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }
  if (iso.length >= 16) {
    return iso.substring(0, 16).replaceFirst('T', ' ');
  }
  return iso;
}

String formatPlayedDurationMs(int? ms) {
  if (ms == null || ms <= 0) {
    return '—';
  }
  final totalSec = ms ~/ 1000;
  final m = totalSec ~/ 60;
  final s = totalSec % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

const _historyWeekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const _historyMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

DateTime? _historyLocal(String iso) => DateTime.tryParse(iso)?.toLocal();

String _historyClock(DateTime local) =>
    '${local.hour.toString().padLeft(2, '0')}:'
    '${local.minute.toString().padLeft(2, '0')}';

bool _sameLocalDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String? _relativeDay(DateTime local, DateTime now) {
  if (_sameLocalDay(local, now)) {
    return 'Today';
  }
  final yesterday = now.subtract(const Duration(days: 1));
  if (_sameLocalDay(local, yesterday)) {
    return 'Yesterday';
  }
  return null;
}

String historyDayKey(String iso) {
  final local = _historyLocal(iso);
  if (local == null) {
    return iso;
  }
  return '${local.year}-${local.month}-${local.day}';
}

/// Full day heading for the narrow list: Today, Yesterday, then the date.
String historyDayHeading(String iso, {DateTime? now}) {
  final local = _historyLocal(iso);
  if (local == null) {
    return iso;
  }
  final relative = _relativeDay(local, now ?? DateTime.now());
  if (relative != null) {
    return relative;
  }
  final weekday = _historyWeekdays[local.weekday - 1];
  final month = _historyMonths[local.month - 1];
  return '$weekday ${local.day} $month';
}

/// Date shown on a dock session row: Today, Yesterday, or `21 Dec`.
String historyRowDateLabel(String iso, {DateTime? now}) {
  final local = _historyLocal(iso);
  if (local == null) {
    return formatHistoryTimestamp(iso);
  }
  final relative = _relativeDay(local, now ?? DateTime.now());
  if (relative != null) {
    return relative;
  }
  final month = _historyMonths[local.month - 1].substring(0, 3);
  return '${local.day} $month';
}

String historyClockLabel(String iso) {
  final local = _historyLocal(iso);
  if (local != null) {
    return _historyClock(local);
  }
  return iso.length >= 16 ? iso.substring(11, 16) : iso;
}

/// Date and time label used by the session detail header (`Today, 10:12`).
String historyDateTimeLabel(String iso, {DateTime? now}) {
  final date = historyRowDateLabel(iso, now: now);
  return '$date, ${historyClockLabel(iso)}';
}

/// `78–96 BPM`, one rounded number when equal, empty when there is no data.
String formatHistoryBpmRange(double? minBpm, double? maxBpm) {
  final low = minBpm ?? maxBpm;
  final high = maxBpm ?? minBpm;
  if (low == null || high == null) {
    return '';
  }
  final lowRounded = low.round();
  final highRounded = high.round();
  if (lowRounded == highRounded) {
    return '$lowRounded BPM';
  }
  return '$lowRounded–$highRounded BPM';
}
