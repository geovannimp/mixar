import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/providers/library/artwork_cache.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/jog_platter.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

/// Interactive jog platter — `jog_touch` / `jog_turn` (Tauri `JogPlatter`).
class DeckJogHost extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    required this.accent,
    this.disabled = false,
    this.active = true,
    super.key,
  });

  final int deckId;
  final bool hasTrack;
  final DeckAccent accent;
  final bool disabled;

  /// Hidden tabs stay mounted in the tab stack; only the selected one should
  /// subscribe to the 30 Hz playhead.
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!active) {
      return const SizedBox.shrink();
    }
    // The deck's cover art, for the platter's centre label. DeckTrackInfo owns
    // the prefetch for this same track id, so this read only has to pick the
    // bytes up — a cold cache shows the plain label for a frame.
    final trackId = ref.watch(deckTrackIdProvider(deckId));
    final artwork = trackId == null
        ? null
        : ref.watch(artworkCacheProvider.select((cache) => cache[trackId]));
    // Disposal can release a held platter after this widget is gone; the
    // container stays valid, unlike the element-bound ref and context.
    final container = ProviderScope.containerOf(context, listen: false);

    return JogPlatter(
      accent: accent,
      playing: ref.watch(deckPlayingProvider(deckId)),
      bpm: ref.watch(deckBpmProvider(deckId)),
      hasTrack: hasTrack,
      artwork: artwork,
      enabled: !disabled && hasTrack,
      jogTouching: ref.watch(deckJogTouchingProvider(deckId)),
      positionMs: ref.watch(deckPositionMsProvider(deckId)),
      durationMs: ref.watch(deckDurationMsProvider(deckId)),
      speed: ref.watch(deckSpeedRatioProvider(deckId)),
      onJogTouch: (touching) {
        unawaited(_jogTouchCmd(context, container, deckId, touching));
      },
      onJogTurn: (delta) {
        unawaited(_engineCmd(context, () => jogTurn(ref, deckId, delta)));
      },
    );
  }
}

Future<void> _jogTouchCmd(
  BuildContext context,
  ProviderContainer container,
  int deckId,
  bool touching,
) async {
  try {
    container.read(engineUiProvider.notifier).setJogTouching(deckId, touching);
    final engine = await container.read(engineTransportProvider.future);
    await engine?.jogTouch(deckId: deckId, touching: touching);
  } catch (e) {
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

Future<void> _engineCmd(
  BuildContext context,
  Future<void> Function() fn,
) async {
  try {
    await fn();
  } catch (e) {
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
