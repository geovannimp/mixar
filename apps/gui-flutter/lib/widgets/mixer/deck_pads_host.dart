import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/engine.dart' as rust;
import 'package:gui_flutter/src/rust/api/event_mirrors.dart'
    show SamplerSlotInfo;
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_panel.dart';
import 'package:gui_flutter/widgets/mixer/pads/sampler_pads.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

/// Watches engine/library providers and publishes named pad press/release cmds.
class DeckPadsHost extends ConsumerStatefulWidget {
  const new({
    required this.deckId,
    this.hasTrack = false,
    this.disabled = false,
    this.bordered = true,
    this.railOnRight = false,
    super.key,
  });

  final int deckId;
  final bool hasTrack;
  final bool disabled;
  final bool bordered;

  /// Whether the performance tab rail sits on the right edge of the panel.
  final bool railOnRight;

  @override
  ConsumerState<DeckPadsHost> createState() => _DeckPadsHostState();
}

class _DeckPadsHostState extends ConsumerState<DeckPadsHost> {
  String? _hydratedTrackId;
  ProviderSubscription<String?>? _trackIdListen;
  ProviderSubscription<AsyncValue<LibraryTransport>>? _libraryListen;

  rust.EngineTransport? get _engine =>
      ref.read(engineTransportProvider).asData?.value;

  PadMode _toEnginePadMode(PadMode mode) => switch (mode) {
    PadMode.hotCue => PadMode.hotCue,
    PadMode.loopRoll => PadMode.loopRoll,
    PadMode.beatJump => PadMode.beatJump,
    PadMode.sampler => PadMode.sampler,
    PadMode.stems => PadMode.stems,
    PadMode.keyboard => PadMode.keyboard,
    PadMode.keyShift => PadMode.keyShift,
  };

  Future<bool> _run(
    Future<void> Function(rust.EngineTransport engine) fn,
  ) async {
    final engine = _engine;
    if (engine == null) {
      return false;
    }
    try {
      await fn(engine);
      return true;
    } catch (e) {
      _toastError(e);
    }
    return false;
  }

  void _toastError(Object e) {
    if (!mounted) {
      return;
    }
    showMixarToast(
      context: context,
      variant: MixarToastVariant.destructive,
      title: Text('$e'),
    );
  }

  List<SamplerSlot> _slotsFromChrome(List<SamplerSlotInfo> chrome) {
    return [
      for (var i = 0; i < 8; i++)
        if (i < chrome.length)
          SamplerSlot(
            label: chrome[i].label,
            durationMs: chrome[i].durationMs,
            path: chrome[i].path,
          )
        else
          const SamplerSlot(),
    ];
  }

  SamplerPlayMode? _playModeFromWire(String? playMode) => switch (playMode) {
    kSamplerPlayModeOneshot => SamplerPlayMode.oneshot,
    kSamplerPlayModeHold => SamplerPlayMode.hold,
    kSamplerPlayModeLoop => SamplerPlayMode.loop,
    _ => null,
  };

  void _hydrateTrack(String? trackId) {
    if (trackId == _hydratedTrackId) {
      return;
    }
    final library = ref.read(libraryTransportProvider).asData?.value;
    if (library == null) {
      // Library not ready yet; leave `_hydratedTrackId` unset so a later
      // library-ready retry (or trackId change) can still hydrate.
      return;
    }
    _hydratedTrackId = trackId;
    if (trackId != null && trackId.isNotEmpty) {
      unawaited(library.refreshTrack(trackId: trackId).catchError(_toastError));
    }
  }

  @override
  void initState() {
    super.initState();
    _trackIdListen = ref.listenManual<String?>(
      deckTrackIdProvider(widget.deckId),
      (prev, next) => _hydrateTrack(next),
      fireImmediately: true,
    );
    _libraryListen = ref.listenManual<AsyncValue<LibraryTransport>>(
      libraryTransportProvider,
      (prev, next) {
        if (next.asData?.value != null) {
          _hydrateTrack(ref.read(deckTrackIdProvider(widget.deckId)));
        }
      },
    );
  }

  @override
  void dispose() {
    _trackIdListen?.close();
    _libraryListen?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padMode = ref.watch(deckPadModeProvider(widget.deckId));
    final hotCues = ref.watch(deckHotCuesProvider(widget.deckId));
    final rustBanks = ref.watch(samplerBanksProvider).asData?.value ?? const [];
    final banks = [
      for (final bank in rustBanks)
        SamplerBank(
          id: bank.id,
          name: bank.name,
          playMode: switch (bank.playMode) {
            SamplerPlayMode.oneshot => kSamplerPlayModeOneshot,
            SamplerPlayMode.hold => kSamplerPlayModeHold,
            SamplerPlayMode.loop => kSamplerPlayModeLoop,
            null => null,
          },
        ),
    ];
    final activeBankId = ref.watch(
      deckActiveSamplerBankIdProvider(widget.deckId),
    );
    final resolvedBankId =
        activeBankId != null && banks.any((b) => b.id == activeBankId)
        ? activeBankId
        : (banks.isNotEmpty ? banks.first.id : null);
    final slots = _slotsFromChrome(
      ref.watch(deckSamplerSlotsProvider(widget.deckId)),
    );
    final keyShiftSemitones = ref
        .watch(deckKeyShiftProvider(widget.deckId))
        .round();
    final keyboardPage = ref.watch(deckKeyboardPageProvider(widget.deckId));
    final keyShiftPage = ref.watch(deckKeyShiftPageProvider(widget.deckId));
    final keyboardRootHotCue = ref.watch(
      deckKeyboardRootProvider(widget.deckId),
    );

    return DeckPadsPanel(
      padMode: padMode,
      onPadMode: (mode) {
        unawaited(
          _run(
            (engine) => engine.setPadMode(
              deckId: widget.deckId,
              mode: _toEnginePadMode(mode),
            ),
          ),
        );
      },
      hotCues: hotCues,
      onHotCuePress: (slot, shift) {
        unawaited(
          _run(
            (engine) => engine.hotCuePadPress(
              deckId: widget.deckId,
              slot: slot,
              shift: shift,
            ),
          ),
        );
      },
      onHotCueRelease: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.hotCuePadRelease(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      onLoopRollPress: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.loopRollPadPress(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      onLoopRollRelease: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.loopRollPadRelease(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      onBeatJumpPress: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.beatJumpPadPress(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      onBeatJumpRelease: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.beatJumpPadRelease(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      samplerSlots: slots,
      samplerBanks: banks,
      activeBankId: resolvedBankId,
      onSamplerPress: (slot, shift) {
        if (shift) {
          unawaited(
            _run(
              (engine) =>
                  engine.clearSampler(deckId: widget.deckId, slot: slot),
            ),
          );
          return;
        }
        unawaited(
          _run(
            (engine) => engine.samplerPadPress(
              deckId: widget.deckId,
              slot: slot,
              shift: false,
            ),
          ),
        );
      },
      onSamplerRelease: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.samplerPadRelease(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      onSelectBank: (id) {
        unawaited(
          _run(
            (engine) =>
                engine.setSamplerBank(deckId: widget.deckId, bankId: id),
          ),
        );
      },
      onSaveBank: (bankId, name, playMode) {
        unawaited(_saveBank(bankId, name, playMode));
      },
      onSamplerAssign: (slot, payload) {
        unawaited(_assignSampler(slot, payload));
      },
      stemMute: ref.watch(deckStemMuteProvider(widget.deckId)),
      stemIsolate: ref.watch(deckStemIsolateProvider(widget.deckId)),
      stemsReady: ref.watch(deckStemsReadyProvider(widget.deckId)),
      stemsLive: ref.watch(deckStemsLiveProvider(widget.deckId)),
      realtimeStemsEnabled: ref.watch(realtimeStemsEnabledProvider),
      stemsGenerating: ref.watch(deckStemsGeneratingProvider(widget.deckId)),
      onStemsPress: (slot) {
        unawaited(
          _run(
            (engine) => engine.padPress(
              deckId: widget.deckId,
              slot: slot,
              shift: false,
            ),
          ),
        );
      },
      keyShiftSemitones: keyShiftSemitones,
      keyboardPage: keyboardPage,
      keyShiftPage: keyShiftPage,
      keyboardRootHotCue: keyboardRootHotCue,
      onSelectRoot: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.setKeyboardRoot(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      onSelectPage: (page) {
        unawaited(
          _run(
            (engine) => switch (padMode) {
              PadMode.keyboard => engine.setKeyboardPage(
                deckId: widget.deckId,
                page: page,
              ),
              PadMode.keyShift => engine.setKeyShiftPage(
                deckId: widget.deckId,
                page: page,
              ),
              PadMode.hotCue ||
              PadMode.loopRoll ||
              PadMode.beatJump ||
              PadMode.sampler ||
              PadMode.stems => Future<void>.value(),
            },
          ),
        );
      },
      onCreateBank: (name, playMode) => unawaited(_createBank(name, playMode)),
      onKeyShiftPress: (slot) {
        unawaited(
          _run(
            (engine) => engine.keyShiftPadPress(
              deckId: widget.deckId,
              slot: slot,
              shift: shiftKeyPressed(),
            ),
          ),
        );
      },
      onKeyboardPress: (slot) {
        unawaited(
          _run(
            (engine) => engine.keyboardPadPress(
              deckId: widget.deckId,
              slot: slot,
              shift: shiftKeyPressed(),
            ),
          ),
        );
      },
      onKeyboardRelease: (slot) {
        unawaited(
          _run(
            (engine) =>
                engine.keyboardPadRelease(deckId: widget.deckId, slot: slot),
          ),
        );
      },
      hasTrack: widget.hasTrack,
      disabled: widget.disabled,
      bordered: widget.bordered,
      railOnRight: widget.railOnRight,
    );
  }

  Future<void> _createBank(String name, String? playMode) async {
    final library = ref.read(libraryTransportProvider).asData?.value;
    if (library == null) {
      _toastError('Library is still loading — bank was not created.');
      return;
    }
    try {
      final bank = await library.createSamplerBank(
        name: name,
        playMode: _playModeFromWire(playMode),
      );
      if (!mounted) {
        return;
      }
      ref.invalidate(samplerBanksProvider);
      await _run(
        (engine) =>
            engine.setSamplerBank(deckId: widget.deckId, bankId: bank.id),
      );
    } catch (e) {
      _toastError(e);
    }
  }

  Future<void> _saveBank(String bankId, String name, String? playMode) async {
    final ok = await _run(
      (engine) => engine.updateSamplerBank(
        bankId: bankId,
        name: name,
        playMode: _playModeFromWire(playMode),
      ),
    );
    if (ok) {
      ref.invalidate(samplerBanksProvider);
    }
  }

  Future<void> _assignSampler(int slot, TrackDragPayload payload) async {
    await _run((engine) async {
      if (payload.trackId != null && payload.trackId!.isNotEmpty) {
        await engine.assignSamplerTrack(
          deckId: widget.deckId,
          slot: slot,
          trackId: payload.trackId!,
        );
      } else {
        await engine.assignSampler(
          deckId: widget.deckId,
          slot: slot,
          path: payload.path,
        );
      }
    });
  }
}
