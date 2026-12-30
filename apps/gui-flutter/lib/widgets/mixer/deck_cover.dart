import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_drop_hover.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Ink painted over artwork. Fixed instead of theme colours: the scrim is
/// always dark, so a light-theme `foreground` would vanish on it.
const _coverInk = Color(0xFFF4F4F5);

/// Scrim painted over the artwork while a track is dragged onto the deck.
const _dropScrimFill = Color(0xB309090B);

/// Unload chip fill: a small scrim at rest, a deeper one on hover/focus and
/// near-solid while pressed.
const _chipFill = Color(0x99101014);
const _chipFillExpanded = Color(0xCC09090B);
const _chipFillActive = Color(0xE609090B);

/// Deck cover — the deck's load surface.
///
/// The cover is what stands for the loaded track, so loading lives on the
/// tile rather than in the header: tapping an empty or loaded cover opens the
/// library, and a drop lands where the user is looking. When a track is
/// loaded, an 18 px eject button sits in its top-right corner with a 32 px
/// press area, leaving the rest of the tile as the load surface.
class DeckCover extends ConsumerStatefulWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    this.artwork,
    super.key,
  });

  final int deckId;
  final bool hasTrack;
  final Uint8List? artwork;

  @override
  ConsumerState<DeckCover> createState() => _DeckCoverState();
}

class _DeckCoverState extends ConsumerState<DeckCover> {
  String get _deckLabel => 'Deck ${String.fromCharCode(65 + widget.deckId)}';

  /// Unloads the deck. A playing deck asks first: clearing it is audible, and
  /// the mistake is unrecoverable — the track has to be loaded again.
  Future<void> _unload() async {
    // Read at click time: the deck can start or stop between builds.
    if (ref.read(deckPlayingProvider(widget.deckId))) {
      final confirmed = await showMixarConfirm<bool>(
        context: context,
        title: 'Unload $_deckLabel?',
        body: '$_deckLabel is playing. Unloading stops the track on this deck.',
        actions: const [
          MixarDialogAction(
            label: 'Cancel',
            value: false,
            variant: MixarButtonVariant.outline,
          ),
          MixarDialogAction(
            label: 'Unload deck',
            value: true,
            variant: MixarButtonVariant.destructive,
          ),
        ],
      );
      if (confirmed != true || !mounted) {
        return;
      }
      // A controller load can start while the dialog is up. The dialog is
      // already gone, so a silent return would read as a broken control.
      if (!ref.read(engineRunningProvider) ||
          ref.read(deckLoadingProvider(widget.deckId))) {
        showMixarToast(
          context: context,
          title: const Text('Deck is busy — unload cancelled'),
        );
        return;
      }
    }
    try {
      await unloadDeck(ref, widget.deckId);
    } on Object catch (e) {
      if (!mounted) {
        return;
      }
      showMixarToast(
        context: context,
        variant: MixarToastVariant.destructive,
        title: Text('$e'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final loading = ref.watch(deckLoadingProvider(widget.deckId));
    final engineRunning = ref.watch(engineRunningProvider);
    final dropHover = DeckDropHover.of(context);
    // A load in flight owns the deck: replacing or ejecting under it would
    // race the host's prepare/apply.
    final ready = engineRunning && !loading;
    final loaded = widget.hasTrack;
    // Empty: the cover opens the library. Loaded: it remains the load surface,
    // while the corner eject button is the unload control.
    final canOpenLibrary = !loaded || ready;
    final canUnload = loaded && ready;

    return MTappable(
      onPress: canOpenLibrary ? () => openLibrary(ref) : null,
      semanticsLabel: loaded
          ? 'Replace track on $_deckLabel'
          : 'Load $_deckLabel',
      builder: (context, state) {
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: loaded
                  ? _artwork(theme)
                  : AppTooltip(
                      tip: 'Load track',
                      // With the engine stopped the deck installs no drop
                      // target, so only promise the library.
                      description: engineRunning
                          ? 'Opens the library. Drag a track here, or drop one.'
                          : 'Opens the library.',
                      child: _emptySlot(theme, state, dropHover),
                    ),
            ),
            if (dropHover)
              Positioned.fill(child: IgnorePointer(child: _dropScrim())),
            if (loaded)
              Positioned(
                top: 0,
                right: 0,
                child: LayoutBuilder(
                  builder: (context, constraints) => _EjectButton(
                    coverExtent: constraints.biggest.shortestSide,
                    enabled: canUnload,
                    onPress: canUnload ? () => unawaited(_unload()) : null,
                    tip: 'Unload $_deckLabel',
                  ),
                ),
              ),
            // Painted last so it cannot be covered by the eject chip; it is
            // an IgnorePointer, so it never takes the tile's press.
            if (state.focused)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: theme.colors.accent,
                        width: theme.style.borderWidth,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _artwork(MixarThemeData theme) {
    final bytes = widget.artwork;
    return DecoratedBox(
      decoration: BoxDecoration(color: theme.colors.background),
      child: ClipRect(
        child: bytes != null && bytes.isNotEmpty
            ? Image.memory(
                bytes,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(
                  child: Icon(
                    LucideIcons.disc3,
                    size: 20,
                    color: theme.colors.mutedForeground,
                  ),
                ),
              )
            : Center(
                child: Icon(
                  LucideIcons.disc3,
                  size: 20,
                  color: theme.colors.mutedForeground,
                ),
              ),
      ),
    );
  }

  /// Ghost load button: no frame and no inset — the tile itself is the button,
  /// so its wash fills the whole square like any other ghost control.
  Widget _emptySlot(
    MixarThemeData theme,
    MTappableState state,
    bool dropHover,
  ) {
    final accented = state.active || dropHover;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accented ? theme.colors.selection : null,
      ),
      child: Center(
        child: Icon(
          LucideIcons.plus,
          size: 20,
          color: accented
              ? theme.colors.accent
              : theme.colors.secondaryForeground,
        ),
      ),
    );
  }

  /// Only a drag paints over the artwork; a playing/hover cover is the eject
  /// button instead.
  Widget _dropScrim() {
    return const ColoredBox(
      color: _dropScrimFill,
      child: Center(
        child: Icon(LucideIcons.arrowDownToLine, size: 20, color: _coverInk),
      ),
    );
  }
}

/// Corner eject button: an 18 px visual inside a press area up to 32 px.
class _EjectButton extends StatelessWidget {
  const new({
    required this.coverExtent,
    required this.enabled,
    required this.onPress,
    required this.tip,
  });

  final double coverExtent;
  final bool enabled;
  final VoidCallback? onPress;
  final String tip;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final hit = math.min(
      MixerPaneMetrics.deckCoverEjectHitSize,
      coverExtent > 0 ? coverExtent : double.infinity,
    );
    const size = MixerPaneMetrics.deckCoverEjectSize;
    return AppTooltip(
      tip: tip,
      description: 'Clears the track from this deck.',
      child: MTappable(
        key: const ValueKey('deck-cover-eject-hit'),
        onPress: onPress,
        semanticsLabel: tip,
        builder: (context, state) {
          final fill = state.pressed
              ? _chipFillActive
              : state.hovered || state.focused
              ? _chipFillExpanded
              : _chipFill;
          final focused = state.focused && !state.disabled;
          return SizedBox(
            width: hit,
            height: hit,
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(
                  MixerPaneMetrics.deckCoverEjectInset,
                ),
                child: SizedBox(
                  key: const ValueKey('deck-cover-eject'),
                  width: size,
                  height: size,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: fill,
                      border: focused
                          ? Border.all(
                              color: theme.colors.primary,
                              width: theme.style.borderWidth * 2,
                            )
                          : null,
                      borderRadius: theme.style.borderRadius.sm,
                    ),
                    child: Center(
                      child: Icon(
                        LucideIcons.eject,
                        size: MixerPaneMetrics.deckCoverEjectIconSize,
                        color: enabled
                            ? _coverInk
                            : _coverInk.withValues(alpha: 0.55),
                      ),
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
