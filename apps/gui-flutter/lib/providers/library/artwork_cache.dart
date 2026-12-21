import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';

/// In-memory artwork keyed by track id
/// (`getTrack` only — lists stay artwork-free).
class ArtworkCache extends Notifier<Map<String, Uint8List?>> {
  /// shortcut: session map of cover blobs; cap + drop non-visible first.
  /// Eviction among eligible keys is insertion-order FIFO (LinkedHashMap),
  /// not LRU. Upgrade path: true LRU / disk thumbnail cache once covers
  /// live in library.db.
  static const _maxEntries = 300;

  final Set<String> _inFlight = {};

  /// Latest visible window — eviction hint only. Not used to cancel loads:
  /// concurrent [ensureLoaded] replaces this set, and claimed in-flight ids
  /// must still complete (doc: stores completions that scrolled away).
  Set<String> _wanted = {};

  @override
  Map<String, Uint8List?> build() => {};

  /// Fetch missing ids for [ids]; still stores completions that scrolled away.
  Future<void> ensureLoaded(List<String> ids) async {
    _wanted = ids.toSet();
    // Claim in-flight synchronously so concurrent unawaited ensureLoaded
    // calls cannot both schedule getTrack for the same id.
    final missing = <String>[
      for (final id in ids)
        if (!state.containsKey(id) && _inFlight.add(id)) id,
    ];
    if (missing.isEmpty) {
      return;
    }
    // shortcut: batch pool — at most 3 concurrent getTrack calls
    for (var i = 0; i < missing.length; i += 3) {
      final batch = missing.skip(i).take(3).toList();
      try {
        final bytes = await Future.wait(batch.map(_loadOne));
        _storeBatch({
          for (var index = 0; index < batch.length; index++)
            batch[index]: bytes[index],
        });
      } finally {
        // Keep every id claimed until its result is readable from state, so a
        // concurrent ensureLoaded cannot schedule a duplicate getTrack.
        _inFlight.removeAll(batch);
      }
    }
  }

  Future<Uint8List?> _loadArtwork(String id) async {
    final LibraryTransport transport;
    try {
      transport = await ref.read(libraryTransportProvider.future);
    } on Object {
      // The transport itself failed to open (no bridge, unreadable DB). The
      // library pane already reports that once; repeating it for every visible
      // row would drown the log. Artwork stays empty, the null sentinel is
      // stored by the caller.
      return null;
    }
    final track = await transport.getTrack(trackId: id);
    return track?.artwork;
  }

  Future<Uint8List?> _loadOne(String id) async {
    // [id] was already claimed in [ensureLoaded] via [_inFlight.add]. The
    // batch releases the claim only after [_storeBatch] publishes the result.
    try {
      return await _loadArtwork(id);
    } on Object catch (error, stack) {
      // Prefetch is unawaited: catch Exception and Error so one bad id
      // cannot abort later batches. The null sentinel is stored by the batch
      // so scroll/deck ensureLoaded stops retrying (#461). Recovery is
      // eviction from the 300-entry map — not per-frame refetch. Report both
      // Exception (FRB/I/O) and Error so failures are not silent in logs.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'artwork_cache',
          context: ErrorDescription('loading artwork for $id'),
        ),
      );
      return null;
    }
  }

  /// Publishes one concurrent batch as a single map copy and notification.
  ///
  /// 30 visible rows used to copy the 300-entry cache map and re-evaluate every
  /// artwork selector once per image; batching cuts that by the pool width.
  void _storeBatch(Map<String, Uint8List?> loaded) {
    if (loaded.isEmpty) {
      return;
    }
    final next = Map<String, Uint8List?>.of(state)..addAll(loaded);
    if (next.length > _maxEntries) {
      final drop = next.length - _maxEntries;
      // Prefer dropping non-wanted (latest visible window). If every key is
      // still wanted, fall back to oldest wanted (insertion FIFO) so the
      // hard cap never overshoots — accepted trade-off vs placeholder flash.
      // Keep every key from this batch out of the victim lists: a peer that is
      // no longer in the latest visible window still needs this publication.
      final nonWanted = <String>[];
      final wantedFallback = <String>[];
      for (final key in next.keys) {
        if (loaded.containsKey(key)) {
          continue;
        }
        if (_wanted.contains(key)) {
          wantedFallback.add(key);
        } else {
          nonWanted.add(key);
        }
      }
      final victims = [...nonWanted, ...wantedFallback].take(drop).toSet();
      next.removeWhere((key, _) => victims.contains(key));
    }
    state = next;
  }
}

final artworkCacheProvider =
    NotifierProvider<ArtworkCache, Map<String, Uint8List?>>(ArtworkCache.new);
