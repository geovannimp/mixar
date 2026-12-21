import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/mixer/waveform/waveform_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/mixer/deck_grid_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

/// Watches deck/library beat grid state and publishes grid edits.
class DeckGridHost extends ConsumerStatefulWidget {
  const new({
    required this.deckId,
    this.hasTrack = false,
    this.disabled = false,
    this.bordered = true,
    this.railOnRight = false,
    this.active = true,
    super.key,
  });

  final int deckId;
  final bool hasTrack;
  final bool disabled;
  final bool bordered;

  /// Whether the performance tab rail sits on the right edge of the panel.
  final bool railOnRight;

  /// Hidden tabs stay mounted in the tab stack; only the selected one should
  /// watch deck providers.
  final bool active;

  @override
  ConsumerState<DeckGridHost> createState() => _DeckGridHostState();
}

class _DeckGridHostState extends ConsumerState<DeckGridHost> {
  String? _pendingTrackId;
  double? _pendingBpm;
  double? _pendingFirstBeat;
  int? _pendingFirstSpanMs;
  Future<void> _saveChain = Future<void>.value();

  void _resetPending() {
    _pendingTrackId = null;
    _pendingBpm = null;
    _pendingFirstBeat = null;
    _pendingFirstSpanMs = null;
  }

  void _clearPending() {
    if (_pendingTrackId == null &&
        _pendingBpm == null &&
        _pendingFirstBeat == null) {
      return;
    }
    setState(_resetPending);
  }

  bool _pendingSettledBy(BeatGridData? grid) {
    final pendingBpm = _pendingBpm;
    final gridBpm = grid?.bpm;
    if (pendingBpm == null || gridBpm == null) {
      return false;
    }
    final first = beatGridFirstBeatSecs(grid);
    final pendingSpan = _pendingFirstSpanMs;
    return (gridBpm - pendingBpm).abs() < 1e-6 &&
        (first - (_pendingFirstBeat ?? 0)).abs() < 1e-4 &&
        (pendingSpan == null || firstGridSpanMs(grid!) == pendingSpan);
  }

  /// Reconcile edits that were made before this host went offscreen.
  void _reconcilePending() {
    if (_pendingTrackId == null &&
        _pendingBpm == null &&
        _pendingFirstBeat == null) {
      return;
    }
    final trackId = ref.read(deckTrackIdProvider(widget.deckId));
    if (_pendingTrackId != trackId) {
      _resetPending();
      return;
    }
    if (trackId != null &&
        _pendingSettledBy(ref.read(beatGridProvider(trackId)))) {
      _resetPending();
    }
  }

  void _toast(Object message) {
    if (!mounted) {
      return;
    }
    showMixarToast(
      context: context,
      variant: MixarToastVariant.destructive,
      title: Text('$message'),
    );
  }

  double _baseBpm(BeatGridData? grid) =>
      _pendingBpm ?? grid?.bpm ?? defaultGridBpm;

  double _baseFirstBeat(BeatGridData? grid) =>
      _pendingFirstBeat ?? beatGridFirstBeatSecs(grid);

  Future<void> _enqueueEdit({
    required String trackId,
    required BeatGridData? grid,
    required double? bpmOverride,
    required double? firstBeatOverride,
  }) async {
    final previousBpm = _baseBpm(grid);
    final bpm = bpmOverride ?? previousBpm;
    final requestedFirstBeat = firstBeatOverride ?? _baseFirstBeat(grid);
    final firstBeatSecs = requestedFirstBeat < 0 ? 0.0 : requestedFirstBeat;
    final firstCount = grid?.segments.firstOrNull?.beatsToNext?.toDouble();
    var firstSpan = _pendingFirstSpanMs;
    if ((grid?.segmentCount ?? 0) < 2 || firstCount == null) {
      firstSpan = null;
    } else if (bpm != previousBpm) {
      firstSpan = (firstCount * 60000 / bpm).round();
    }
    // A phase-only edit keeps the span, just like a phase-only save in Rust.
    setState(() {
      _pendingTrackId = trackId;
      _pendingBpm = bpm;
      _pendingFirstBeat = firstBeatSecs;
      _pendingFirstSpanMs = firstSpan;
    });

    final save = _saveChain.then((_) async {
      if (!mounted || _pendingTrackId != trackId) {
        return;
      }
      final library = ref.read(libraryTransportProvider).asData?.value;
      if (library == null) {
        _toast('Library not ready');
        return;
      }
      try {
        await library.saveBeatGrid(
          trackId: trackId,
          bpm: bpm,
          firstBeatSecs: firstBeatSecs,
          replace: false,
        );
      } on Object catch (e) {
        _toast(e);
      }
    });
    _saveChain = save.catchError((_) {});
    await save;
  }

  @override
  void didUpdateWidget(covariant DeckGridHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.deckId != oldWidget.deckId ||
        (widget.active && !oldWidget.active)) {
      _reconcilePending();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPending =
        _pendingTrackId != null ||
        _pendingBpm != null ||
        _pendingFirstBeat != null;
    final trackId = widget.active
        ? ref.watch(deckTrackIdProvider(widget.deckId))
        : null;
    if (widget.active || hasPending) {
      ref.listen(deckTrackIdProvider(widget.deckId), (prev, next) {
        if (prev != next) {
          _clearPending();
        }
      });
    }
    final acknowledgementTrackId = widget.active ? trackId : _pendingTrackId;
    if (acknowledgementTrackId != null && (widget.active || hasPending)) {
      ref.listen(beatGridProvider(acknowledgementTrackId), (prev, next) {
        if (_pendingTrackId != acknowledgementTrackId ||
            !_pendingSettledBy(next)) {
          return;
        }
        _clearPending();
      });
    }
    if (!widget.active) {
      return const SizedBox.shrink();
    }
    final libraryReady = ref.watch(libraryTransportProvider).hasValue;
    final grid = trackId == null ? null : ref.watch(beatGridProvider(trackId));
    final gridReady =
        trackId != null && ref.watch(beatGridReadyForEditProvider(trackId));

    final displayBpm = _pendingTrackId == trackId
        ? (_pendingBpm ?? grid?.bpm)
        : grid?.bpm;
    final panelDisabled = widget.disabled || !libraryReady || !gridReady;
    int? downbeatOffset() => gridDownbeatOffsetMs(
      grid,
      _baseBpm(grid),
      pendingFirstSpanMs: _pendingFirstSpanMs,
    );
    final canSetDownbeat = downbeatOffset() != null;

    return DeckGridPanel(
      key: ValueKey(trackId),
      bpm: displayBpm,
      hasTrack: widget.hasTrack && trackId != null,
      disabled: panelDisabled,
      bordered: widget.bordered,
      railOnRight: widget.railOnRight,
      onSetDownbeat: trackId == null || !canSetDownbeat
          ? null
          : () {
              // The BPM field can commit on blur before the next build.
              final offsetMs = downbeatOffset();
              if (offsetMs == null) {
                return;
              }
              final positionMs = ref.read(
                deckPositionMsProvider(widget.deckId),
              );
              final firstBeatMs = positionMs - offsetMs;
              if (firstBeatMs < 0) {
                _toast(
                  AppLocalizations.of(context)?.deckGridDownbeatBeforeStart ??
                      'Move the playhead forward to set the downbeat.',
                );
                return;
              }
              unawaited(
                _enqueueEdit(
                  trackId: trackId,
                  grid: grid,
                  bpmOverride: null,
                  firstBeatOverride: firstBeatMs / 1000.0,
                ),
              );
            },
      onNudgeBack: () {
        if (trackId == null) {
          return;
        }
        unawaited(
          _enqueueEdit(
            trackId: trackId,
            grid: grid,
            bpmOverride: null,
            firstBeatOverride: nudgeFirstBeatSecs(
              _baseFirstBeat(grid),
              -kGridNudgeMs,
            ),
          ),
        );
      },
      onNudgeForward: () {
        if (trackId == null) {
          return;
        }
        unawaited(
          _enqueueEdit(
            trackId: trackId,
            grid: grid,
            bpmOverride: null,
            firstBeatOverride: nudgeFirstBeatSecs(
              _baseFirstBeat(grid),
              kGridNudgeMs,
            ),
          ),
        );
      },
      onBpmDown: () {
        if (trackId == null) {
          return;
        }
        unawaited(
          _enqueueEdit(
            trackId: trackId,
            grid: grid,
            bpmOverride: stepGridBpm(_baseBpm(grid), -kGridBpmStep),
            firstBeatOverride: null,
          ),
        );
      },
      onBpmUp: () {
        if (trackId == null) {
          return;
        }
        unawaited(
          _enqueueEdit(
            trackId: trackId,
            grid: grid,
            bpmOverride: stepGridBpm(_baseBpm(grid), kGridBpmStep),
            firstBeatOverride: null,
          ),
        );
      },
      onBpmSubmit: (bpm) {
        if (trackId == null) {
          return;
        }
        unawaited(
          _enqueueEdit(
            trackId: trackId,
            grid: grid,
            bpmOverride: bpm,
            firstBeatOverride: null,
          ),
        );
      },
    );
  }
}
