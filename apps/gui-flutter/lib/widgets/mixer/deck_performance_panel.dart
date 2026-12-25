import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/performance_modes.dart';
import 'package:gui_flutter/providers/library/deck_import_refresh.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_grid_host.dart';
import 'package:gui_flutter/widgets/mixer/deck_grid_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_jog_host.dart';
import 'package:gui_flutter/widgets/mixer/deck_loop_host.dart';
import 'package:gui_flutter/widgets/mixer/deck_loop_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_host.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_panel.dart';
import 'package:gui_flutter/widgets/mixer/jog_platter.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tabs.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Pads / Loop / Grid / Jog via vertical [MTabs].
///
/// When a deck id is given the panel mirrors its selected surface into
/// [deckPerformanceModeProvider], so that deck's waveform lane can emphasise
/// the grid while Grid is open. The selection is cleared when the panel
/// unmounts (the layout hid it) so emphasis never outlives the editor.
class DeckPerformancePanel extends ConsumerStatefulWidget {
  const new({
    this.deckId,
    this.hasTrack = false,
    this.disabled = false,
    this.accent = DeckAccent.a,
    this.layout,
    super.key,
  });

  final int? deckId;
  final bool hasTrack;

  /// Engine-level disable (not ready / loading). Surfaces that need a loaded
  /// track gate their own controls on [hasTrack]; pad mode stays selectable on
  /// an empty deck.
  final bool disabled;
  final DeckAccent accent;

  /// Shared deck layout variant; falls back to the scope or wide/tall.
  final DeckLayout? layout;

  @override
  ConsumerState<DeckPerformancePanel> createState() =>
      _DeckPerformancePanelState();
}

class _DeckPerformancePanelState extends ConsumerState<DeckPerformancePanel> {
  DeckPerformanceModeNotifier? _mode;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _connectMode();
  }

  void _connectMode() {
    final deckId = widget.deckId;
    _mode = deckId == null
        ? null
        : ref.read(deckPerformanceModeProvider(deckId).notifier);
  }

  @override
  void didUpdateWidget(covariant DeckPerformancePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deckId == widget.deckId) {
      return;
    }
    _clearAfterBuild(_mode);
    _selectedIndex = 0;
    _connectMode();
  }

  @override
  void dispose() {
    // Saved in a field: `ref` is unsafe once the element is unmounting, and
    // provider writes must wait until the tree is done finalizing.
    _clearAfterBuild(_mode);
    super.dispose();
  }

  static void _clearAfterBuild(DeckPerformanceModeNotifier? mode) {
    if (mode == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => mode.clear());
  }

  void _select(int index) {
    setState(() => _selectedIndex = index);
    _mode?.show(kDeckPerformanceModes[index]);
  }

  @override
  Widget build(BuildContext context) {
    final deckId = widget.deckId;
    if (deckId != null) {
      // Cues and loops hydrate for the deck even while Grid or Jog is open.
      ref.watch(deckTrackHydrationProvider(deckId));
    }
    final hasTrack = widget.hasTrack;
    final disabled = widget.disabled;
    final accent = widget.accent;
    final theme = context.theme;
    final deckLayout =
        widget.layout ??
        DeckLayoutScope.maybeOf(context) ??
        const DeckLayout(wide: true, tall: true);

    // Right-hand decks (B, D) mirror the rail; previews pick the same side
    // from their accent.
    final railOnRight =
        deckId?.isOdd ?? (accent == DeckAccent.b || accent == DeckAccent.d);
    return DeckLayoutScope(
      layout: deckLayout,
      child: ColoredBox(
        color: theme.colors.card,
        child: MTabs(
          direction: Axis.vertical,
          expands: true,
          verticalBarWidth: deckLayout.toolRailWidth,
          verticalBarBorder: false,
          verticalBarBackgroundColor: const Color(0x00000000),
          verticalBarButtonSize: deckLayout.toolButtonSize,
          verticalBarIconSize: deckLayout.toolIconSize,
          lazy: true,
          // Preview panels keep MTabs' internal state; a real deck mirrors the
          // selection into [deckPerformanceModeProvider]. Both paths record
          // [_selectedIndex] so only the visible surface subscribes to deck
          // providers.
          index: deckId == null ? null : _selectedIndex,
          onChange: _select,
          // Right-hand decks (B, D) mirror the rail; previews pick the same
          // side from their accent.
          verticalBarOnRight: railOnRight,
          children: [
            for (final mode in kDeckPerformanceModes)
              MTabEntry(
                label: AppTooltip(
                  tip: deckPerformanceModeLabel(mode),
                  child: Icon(
                    switch (mode) {
                      DeckPerformanceMode.pads => LucideIcons.layoutGrid,
                      DeckPerformanceMode.loop => LucideIcons.repeat2,
                      DeckPerformanceMode.grid => LucideIcons.audioLines,
                      DeckPerformanceMode.jog => LucideIcons.disc3,
                    },
                    size: deckLayout.toolIconSize,
                    semanticLabel: deckPerformanceModeLabel(mode),
                  ),
                ),
                child: switch (mode) {
                  DeckPerformanceMode.pads =>
                    deckId != null
                        ? DeckPadsHost(
                            deckId: deckId,
                            hasTrack: hasTrack,
                            disabled: disabled,
                            bordered: false,
                            railOnRight: railOnRight,
                            active:
                                _selectedIndex ==
                                kDeckPerformanceModes.indexOf(
                                  DeckPerformanceMode.pads,
                                ),
                          )
                        : DeckPadsPanel(
                            padMode: PadMode.hotCue,
                            onPadMode: (_) {},
                            hotCues: const [],
                            onHotCuePress: (_, _) {},
                            onHotCueRelease: (_) {},
                            onLoopRollPress: (_) {},
                            onLoopRollRelease: (_) {},
                            onBeatJumpPress: (_) {},
                            onBeatJumpRelease: (_) {},
                            samplerSlots: const [],
                            samplerBanks: const [],
                            onSamplerPress: (_, _) {},
                            onSamplerRelease: (_) {},
                            onSelectBank: (_) {},
                            onSaveBank: (_, _, _) {},
                            onCreateBank: (_, _) {},
                            onSelectPage: (_) {},
                            onKeyShiftPress: (_) {},
                            onKeyboardPress: (_) {},
                            onKeyboardRelease: (_) {},
                            hasTrack: hasTrack,
                            disabled: disabled,
                            bordered: false,
                            railOnRight: railOnRight,
                          ),
                  DeckPerformanceMode.loop =>
                    deckId != null
                        ? DeckLoopHost(
                            deckId: deckId,
                            hasTrack: hasTrack,
                            disabled: disabled,
                            bordered: false,
                            railOnRight: railOnRight,
                            active:
                                _selectedIndex ==
                                kDeckPerformanceModes.indexOf(
                                  DeckPerformanceMode.loop,
                                ),
                          )
                        : DeckLoopPanel(
                            loopActive: false,
                            loopBeats: 4,
                            onToggleLoop: () {},
                            onSelectBeats: (_) {},
                            onLoopIn: () {},
                            onLoopOut: () {},
                            hasTrack: hasTrack,
                            disabled: disabled,
                            bordered: false,
                            railOnRight: railOnRight,
                          ),
                  DeckPerformanceMode.grid =>
                    deckId != null
                        ? DeckGridHost(
                            deckId: deckId,
                            hasTrack: hasTrack,
                            disabled: disabled,
                            bordered: false,
                            railOnRight: railOnRight,
                            active:
                                _selectedIndex ==
                                kDeckPerformanceModes.indexOf(
                                  DeckPerformanceMode.grid,
                                ),
                          )
                        : DeckGridPanel(
                            bpm: null,
                            onSetDownbeat: () {},
                            onNudgeBack: () {},
                            onNudgeForward: () {},
                            onBpmDown: () {},
                            onBpmUp: () {},
                            onBpmSubmit: (_) {},
                            hasTrack: hasTrack,
                            disabled: disabled,
                            bordered: false,
                            railOnRight: railOnRight,
                          ),
                  DeckPerformanceMode.jog =>
                    deckId != null
                        ? Center(
                            child: DeckJogHost(
                              deckId: deckId,
                              hasTrack: hasTrack,
                              accent: accent,
                              disabled: disabled,
                              active:
                                  _selectedIndex ==
                                  kDeckPerformanceModes.indexOf(
                                    DeckPerformanceMode.jog,
                                  ),
                            ),
                          )
                        : Center(
                            child: JogPlatter(
                              accent: accent,
                              playing: false,
                              hasTrack: hasTrack,
                            ),
                          ),
                },
              ),
          ],
        ),
      ),
    );
  }
}
