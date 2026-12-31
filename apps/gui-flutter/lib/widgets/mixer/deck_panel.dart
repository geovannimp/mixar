import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/deck_cue_hold_session.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/engine.dart' show EngineTransport;
import 'package:gui_flutter/widgets/mixer/deck_cue_button.dart';
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_tempo_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_track_info.dart';
import 'package:gui_flutter/widgets/mixer/deck_transport_shape.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/track_drop_zone.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_divider.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Deck chrome (track info, performance tabs, transport) + tempo rail/bar.
class DeckPanel extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.label,
    required this.accent,
    super.key,
  });

  final int deckId;
  final String label;
  final DeckAccent accent;

  bool get _tempoOnRight => deckId.isEven;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loadedTitle = ref.watch(deckTrackTitleProvider(deckId));
    final hasTrack = ref.watch(deckHasTrackProvider(deckId));
    final engineRunning = ref.watch(engineRunningProvider);
    final loading = ref.watch(deckLoadingProvider(deckId));
    final loadDisabled = loading || !engineRunning;
    final transportDisabled = loadDisabled || !hasTrack;

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = DeckLayout.of(constraints);
        final theme = context.theme;
        final tempoOnRight = _tempoOnRight;
        final tempo = _DeckTempoRail(
          deckId: deckId,
          accent: accent,
          enabled: engineRunning,
          layout: layout,
          tempoOnRight: tempoOnRight,
        );

        // Play/pause must not rebuild DeckTrackInfo / pads (artwork blink).
        final play = _DeckPlayButton(
          deckId: deckId,
          disabled: transportDisabled,
        );
        final cue = _DeckCueControl(
          deckId: deckId,
          disabled: transportDisabled,
        );
        // Cue/Play keep the deck's existing left-to-right order from the row.
        final transport = tempoOnRight ? [cue, play] : [play, cue];

        final body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeckTrackInfo(
              deckId: deckId,
              hasTrack: hasTrack,
              title: loadedTitle,
              layout: layout,
            ),
            if (!layout.wide) tempo,
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final borderWidth = theme.style.borderWidth;
                  // One divider shape for both layouts so the two cannot drift.
                  Widget transportDivider({Axis axis = Axis.horizontal}) =>
                      MDivider(
                        key: const ValueKey(
                          'deck-performance-transport-divider',
                        ),
                        axis: axis,
                        color: theme.colors.border,
                        thickness: borderWidth,
                        padding: EdgeInsets.zero,
                      );
                  final performance = DeckPerformancePanel(
                    deckId: deckId,
                    hasTrack: hasTrack,
                    accent: accent,
                    layout: layout,
                    // Engine-level only: pad mode must stay selectable while
                    // the deck is empty; per-surface panels gate on `hasTrack`.
                    disabled: loadDisabled,
                  );
                  final available = constraints.maxHeight;
                  final compactGap = layout.compactGap;
                  // Tiny heights: the pair gap and fixed button height yield
                  // rather than overflow.
                  final pairGap = available >= compactGap ? compactGap : 0.0;
                  final widthBudget =
                      (constraints.maxWidth -
                              MixerPaneMetrics.deckMinCompactPanelWidth -
                              layout.compactSideInset * 2 -
                              borderWidth)
                          .clamp(0.0, double.infinity);
                  // Fit the circles to the width the pads can spare before
                  // giving the controls a bottom row: a smaller circle keeps
                  // the panel's floor and the pads' full height.
                  final diameter = ((available - pairGap) / 2)
                      .clamp(0.0, layout.compactDiameter)
                      .clamp(0.0, widthBudget);
                  final compactFits =
                      diameter >= MixerPaneMetrics.deckMinCompactButtonDiameter;
                  // A short deck cannot spare a full-width transport row
                  // without squeezing the pads to an unusable strip; a narrow
                  // one cannot spare the side column. In both cases the
                  // controls take the bottom row and the pads keep the room.
                  final stackedBlock = layout.transportRowBreakHeight;
                  if (available >=
                          MixerPaneMetrics.deckMinStackedPanelHeight +
                              stackedBlock ||
                      !compactFits) {
                    final rowGap = available >= stackedBlock
                        ? MixerPaneMetrics.deckTransportRowGap
                        : 0.0;
                    // The row never takes more than the deck's height: the pads
                    // get the non-negative remainder above it.
                    final buttonHeight = layout.transportRowHeight.clamp(
                      0.0,
                      (available - rowGap * 2).clamp(0.0, double.infinity),
                    );
                    Widget row() => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MixerPaneMetrics.deckTransportRowSideInset,
                      ),
                      child: SizedBox(
                        height: buttonHeight,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: MixerPaneMetrics.deckTransportRowSpacing,
                          children: [
                            for (final control in transport)
                              Expanded(child: control),
                          ],
                        ),
                      ),
                    );
                    if (rowGap > 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: performance),
                          // The divider is the top pixel of the transport
                          // block, so the Cue/Play area starts at the same
                          // line as the 2-deck crossfader.
                          SizedBox(
                            height: buttonHeight + rowGap * 2,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 0,
                                  child: transportDivider(),
                                ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: rowGap,
                                  bottom: rowGap,
                                  child: row(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: performance),
                        row(),
                      ],
                    );
                  }
                  // Compact: the two controls are perfect circles, capped by
                  // the column width and by the room a pair plus its gap needs.
                  // The pair is centred in the pads area, leaving the rest to
                  // the pads. Right-hand decks mirror the whole side.
                  final transportOnLeft = !tempoOnRight;
                  final side = SizedBox(
                    width: diameter + layout.compactSideInset * 2,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: pairGap,
                      children: [
                        // Cue is always above Play in the round column.
                        for (final control in [cue, play])
                          SizedBox.square(dimension: diameter, child: control),
                      ],
                    ),
                  );
                  final divider = transportDivider(axis: Axis.vertical);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: transportOnLeft
                        ? [side, divider, Expanded(child: performance)]
                        : [Expanded(child: performance), divider, side],
                  );
                },
              ),
            ),
          ],
        );

        final content = layout.wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!tempoOnRight) tempo,
                  Expanded(child: body),
                  if (tempoOnRight) tempo,
                ],
              )
            : body;

        return DeckLayoutScope(
          layout: layout,
          child: Semantics(
            container: true,
            label: label,
            child: TrackDropZone(
              deckId: deckId,
              child: ClipRect(
                child: ColoredBox(color: theme.colors.card, child: content),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tempo subscription boundary.
///
/// Pitch/tempo/sync updates arrive while the user drags the tempo fader. Keep
/// those provider watches here so they rebuild only the tempo panel instead of
/// the deck body, track card, pads and transport controls around it.
class _DeckTempoRail extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.accent,
    required this.enabled,
    required this.layout,
    required this.tempoOnRight,
  });

  final int deckId;
  final DeckAccent accent;
  final bool enabled;
  final DeckLayout layout;
  final bool tempoOnRight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final speed = ref.watch(deckSpeedProvider(deckId));
    final tempoRange = ref.watch(deckTempoRangeProvider(deckId));
    final syncMode = ref.watch(deckSyncModeProvider(deckId));
    final isMaster = ref.watch(deckIsMasterProvider(deckId));
    final trackBpm = ref.watch(deckBpmProvider(deckId));
    final playbackRatio = ref.watch(deckPlaybackRatioProvider(deckId));
    final loading = ref.watch(deckSkeletonProvider(deckId));
    final tempoRangeSteps = ref.watch(
      appSettingsProvider.select(
        (settings) => settings.value?.tempoRangeSteps ?? kTempoRangeSteps,
      ),
    );
    return DeckTempoPanel(
      accent: accent,
      speed: speed,
      tempoRange: tempoRange,
      syncMode: syncMode,
      isMaster: isMaster,
      trackBpm: trackBpm,
      playbackRatio: playbackRatio,
      loading: loading,
      enabled: enabled,
      layout: layout,
      tempoOnRight: tempoOnRight,
      tempoRangeSteps: tempoRangeSteps,
      onSpeedChange: (nextSpeed) {
        unawaited(
          _engineCmd(context, () => setDeckSpeed(ref, deckId, nextSpeed)),
        );
      },
      onTempoRangeChange: (nextTempoRange) {
        unawaited(
          _engineCmd(
            context,
            () => setDeckTempoRange(ref, deckId, nextTempoRange),
          ),
        );
      },
      onToggleSync: (beatSync) {
        unawaited(
          _engineCmd(
            context,
            () => toggleDeckSync(ref, deckId, beatSync: beatSync),
          ),
        );
      },
    );
  }
}

/// Owns one ordered cue-hold session so begin/end never race.
class _DeckCueControl extends ConsumerStatefulWidget {
  const new({required this.deckId, required this.disabled});

  final int deckId;
  final bool disabled;

  @override
  ConsumerState<_DeckCueControl> createState() => _DeckCueControlState();
}

class _DeckCueControlState extends ConsumerState<_DeckCueControl> {
  final _session = DeckCueHoldSession();
  // Cached via listenManual — Riverpod forbids ref.read in dispose().
  EngineTransport? _engine;
  ProviderSubscription<AsyncValue<EngineTransport?>>? _engineListen;

  // Bound when a hold is requested, so the release always reaches the same
  // transport even if the provider publishes a replacement mid-hold.
  EngineTransport? _holdEngine;
  int? _holdDeckId;
  // Set when a release throws; a dispose that only awaited an already-queued
  // (swallowed) end uses it to retry that release once.
  var _lastReleaseFailed = false;

  @override
  void initState() {
    super.initState();
    _engineListen = ref.listenManual(engineTransportProvider, (prev, next) {
      _engine = next.asData?.value;
    }, fireImmediately: true);
  }

  void _beginHold() {
    final engine = _engine;
    final deckId = widget.deckId;
    if (engine == null || _holdEngine != null) {
      return;
    }
    _holdEngine = engine;
    _holdDeckId = deckId;
    _session.begin(() async {
      try {
        await _runHold(() => engine.beginCueHold(deckId: deckId));
      } on Object catch (_) {
        // No hold to release for this pair.
        _clearHold(engine, deckId);
        rethrow;
      }
    });
  }

  void _endHold() {
    final engine = _holdEngine;
    final deckId = _holdDeckId;
    if (engine == null || deckId == null) {
      return;
    }
    _session.end(() => _runRelease(engine, deckId));
  }

  /// Release bound to the hold's transport. Failures are rethrown so the
  /// session keeps the hold active, and flagged so a dispose that only
  /// awaited a swallowed queued end can still retry.
  Future<void> _runRelease(EngineTransport engine, int deckId) async {
    try {
      await engine.endCueHold(deckId: deckId);
      _lastReleaseFailed = false;
      _clearHold(engine, deckId);
    } on Object catch (e) {
      _lastReleaseFailed = true;
      _reportCueError(e);
      rethrow;
    }
  }

  void _clearHold(EngineTransport engine, int deckId) {
    if (identical(_holdEngine, engine) && _holdDeckId == deckId) {
      _holdEngine = null;
      _holdDeckId = null;
    }
  }

  /// Runs a hold command for the session: failures are surfaced and rethrown
  /// so the session keeps the hold active and a later release can retry.
  Future<void> _runHold(Future<void> Function() command) async {
    try {
      await command();
    } on Object catch (e) {
      _reportCueError(e);
      rethrow;
    }
  }

  void _setCue() {
    final engine = _engine;
    final deckId = widget.deckId;
    if (engine == null) {
      return;
    }
    unawaited(_setCuePoint(engine, deckId));
  }

  Future<void> _setCuePoint(EngineTransport engine, int deckId) async {
    try {
      await engine.setCuePoint(deckId: deckId);
    } on Object catch (e) {
      _reportCueError(e);
    }
  }

  void _reportCueError(Object error) {
    if (!mounted) {
      return;
    }
    showMixarToast(
      context: context,
      variant: MixarToastVariant.destructive,
      title: Text('$error'),
    );
  }

  @override
  void dispose() {
    final engine = _holdEngine;
    final deckId = _holdDeckId;
    // Fire-and-forget: dispose cannot await. The session retries once when
    // the queued release failed, so a transient engine error cannot leave the
    // deck auditioning with no control left.
    unawaited(_releaseOnDispose(engine, deckId));
    _engineListen?.close();
    super.dispose();
  }

  Future<void> _releaseOnDispose(EngineTransport? engine, int? deckId) async {
    if (engine == null || deckId == null) {
      return;
    }
    Future<void> release() async {
      await _session.disposeEnd(() => _runRelease(engine, deckId));
      if (_lastReleaseFailed) {
        throw StateError('cue release failed');
      }
    }

    try {
      await release();
    } on Object catch (e) {
      debugPrint('DeckCueControl: endCueHold failed during dispose: $e');
      try {
        await release();
      } on Object catch (e) {
        debugPrint(
          'DeckCueControl: endCueHold retry failed during dispose: $e',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DeckCueButton(
      disabled: widget.disabled,
      onBeginHold: _beginHold,
      onEndHold: _endHold,
      onSetCue: _setCue,
    );
  }
}

class _DeckPlayButton extends ConsumerWidget {
  const new({required this.deckId, required this.disabled});

  final int deckId;
  final bool disabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final playing = ref.watch(deckPlayingProvider(deckId));
    final playLabel = playing ? 'Pause' : 'Play';
    return AppTooltip(
      tip: playLabel,
      child: MTappable(
        selected: playing,
        onPress: disabled
            ? null
            : () {
                final wantPlaying = !playing;
                unawaited(_setPlaying(context, ref, deckId, wantPlaying));
              },
        semanticsLabel: playLabel,
        builder: (context, state) {
          final highlighted =
              !state.disabled && (state.hovered || state.pressed);
          final fill = playing
              ? theme.colors.primaryTint
              : theme.colors.secondary;
          final border = playing
              ? null
              : Border.all(
                  color: highlighted
                      ? theme.colors.primary
                      : theme.colors.border,
                  width: theme.style.borderWidth,
                );
          final fg = playing || highlighted
              ? theme.colors.primary
              : theme.colors.foreground;
          return Opacity(
            opacity: state.disabled ? 0.5 : 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: border,
                borderRadius: deckTransportRadius(theme),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: MixerPaneMetrics.deckTransportRowHeightNarrow,
                ),
                child: Center(
                  // Optical nudge for the play triangle.
                  child: Transform.translate(
                    offset: playing ? Offset.zero : const Offset(1, 0),
                    child: Icon(
                      playing ? LucideIcons.pause : LucideIcons.play,
                      size: 22,
                      color: fg,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

Future<void> _engineCmd(
  BuildContext context,
  Future<void> Function() fn,
) async {
  try {
    await fn();
  } on Object catch (e) {
    if (!context.mounted) {
      return;
    }
    showMixarToast(
      context: context,
      variant: MixarToastVariant.destructive,
      title: Text('$e'),
    );
  }
}

Future<void> _setPlaying(
  BuildContext context,
  WidgetRef ref,
  int deckId,
  bool playing,
) async {
  await _engineCmd(context, () => setDeckPlaying(ref, deckId, playing));
}
