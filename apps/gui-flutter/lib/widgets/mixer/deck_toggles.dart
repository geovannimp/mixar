import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_key_lock_button.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/mixer_command.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const _slipOn = Color.fromARGB(191, 96, 165, 250);
const _slipFill = Color.fromARGB(28, 96, 165, 250);

/// Master, quantize, slip, stem EQ, and FX for one deck.
///
/// Wide decks join the five options in one pill in the title row. Narrow decks
/// collapse them into one options button (showing the active options) that
/// opens a menu with Key lock as a sixth row.
class DeckToggles extends ConsumerStatefulWidget {
  const new({
    required this.deckId,
    required this.hasTrack,
    required this.layout,
    required this.pressHeight,
    this.narrowMaxWidth,
    this.menuLink,
    this.menuOffset,
    super.key,
  });

  final int deckId;
  final bool hasTrack;
  final DeckLayout layout;
  final double pressHeight;
  final double? narrowMaxWidth;
  final LayerLink? menuLink;
  final Offset? menuOffset;

  @override
  ConsumerState<DeckToggles> createState() => _DeckTogglesState();
}

class _DeckTogglesState extends ConsumerState<DeckToggles> {
  OverlayEntry? _menuEntry;

  @override
  void didUpdateWidget(covariant DeckToggles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.layout.wide) {
      _removeMenu();
      return;
    }
    if (_menuEntry != null &&
        (oldWidget.menuOffset != widget.menuOffset ||
            oldWidget.menuLink != widget.menuLink)) {
      _menuEntry?.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    _removeMenu();
    super.dispose();
  }

  void _removeMenu() {
    _menuEntry?.remove();
    _menuEntry = null;
  }

  void _closeMenu() {
    if (_menuEntry == null) {
      return;
    }
    _removeMenu();
    if (mounted) {
      setState(() {});
    }
  }

  void _toggleMenu() {
    if (_menuEntry != null) {
      _closeMenu();
      return;
    }
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) {
      return;
    }
    final entry = OverlayEntry(
      builder: (overlayContext) => _NarrowOptionsOverlay(
        link: widget.menuLink,
        offset: widget.menuOffset ?? Offset(8, widget.pressHeight + 4),
        onDismiss: _closeMenu,
        child: _NarrowOptionsMenu(
          deckId: widget.deckId,
          hasTrack: widget.hasTrack,
        ),
      ),
    );
    overlay.insert(entry);
    setState(() => _menuEntry = entry);
  }

  @override
  Widget build(BuildContext context) {
    final engineRunning = ref.watch(engineRunningProvider);
    final loadDisabled =
        ref.watch(deckLoadingProvider(widget.deckId)) || !engineRunning;
    final isMaster = ref.watch(deckIsMasterProvider(widget.deckId));
    final quantize = ref.watch(deckQuantizeProvider(widget.deckId));
    final slip = ref.watch(deckSlipEnabledProvider(widget.deckId));
    final stemsAudible = ref.watch(deckStemsAudibleProvider(widget.deckId));
    final stemEqEnabled = ref.watch(deckStemEqEnabledProvider(widget.deckId));
    final fxRouted = ref.watch(deckFxRoutedProvider(widget.deckId));

    final masterOn = isMaster && !loadDisabled;
    final quantizeOn = quantize && !loadDisabled;
    final slipOn = slip && !loadDisabled;
    final stemEqOn = stemEqEnabled && stemsAudible && engineRunning;
    final fxOn = fxRouted && engineRunning;

    if (widget.layout.wide) {
      final theme = context.theme;
      final muted = theme.colors.mutedForeground;
      final chipStyle = theme.typography.body.xs.copyWith(
        fontSize: 13,
        height: 1,
        fontWeight: .w600,
      );
      Text chip(String label, Color color) =>
          Text(label, style: chipStyle.copyWith(color: color));

      final options = <_PillOption>[
        _PillOption(
          child: Icon(
            LucideIcons.crown,
            size: 14,
            color: masterOn ? theme.colors.cueOn : muted,
          ),
          selected: masterOn,
          enabled: !loadDisabled && !isMaster,
          selectedFill: theme.colors.cueTint,
          semanticsLabel: isMaster ? 'Master' : 'Set master',
          tip: isMaster ? 'Master' : 'Set master',
          description: isMaster
              ? 'This deck is the sync reference.'
              : 'Make this deck the tempo reference for sync.',
          onPress: () {
            unawaited(
              runMixerCommand(context, () => setMasterDeck(ref, widget.deckId)),
            );
          },
        ),
        _PillOption(
          child: chip('Q', quantizeOn ? theme.colors.primary : muted),
          selected: quantizeOn,
          enabled: !loadDisabled,
          selectedFill: theme.colors.primaryTint,
          semanticsLabel: quantize ? 'Quantize on' : 'Quantize off',
          tip: quantize ? 'Quantize on' : 'Quantize off',
          description:
              'Snap cues, loops, and hot cues to the grid, and start in time '
              'with the playing deck.',
          onPress: () {
            final enabled = !quantize;
            unawaited(
              runMixerCommand(
                context,
                () => setDeckQuantize(ref, widget.deckId, enabled),
              ),
            );
          },
        ),
        _PillOption(
          child: chip('S', slipOn ? _slipOn : muted),
          selected: slipOn,
          enabled: !loadDisabled,
          selectedFill: _slipFill,
          semanticsLabel: slip ? 'Slip on' : 'Slip off',
          tip: slip ? 'Slip on' : 'Slip off',
          description:
              'Shadow playhead keeps moving during loops and scratch; catch '
              'up on exit.',
          onPress: () {
            final enabled = !slip;
            unawaited(
              runMixerCommand(
                context,
                () => setDeckSlip(ref, widget.deckId, enabled),
              ),
            );
          },
        ),
        _PillOption(
          child: chip('ST', stemEqOn ? theme.colors.primary : muted),
          selected: stemEqOn,
          enabled: engineRunning && stemsAudible,
          selectedFill: theme.colors.primaryTint,
          semanticsLabel: !stemsAudible
              ? 'Stem EQ unavailable'
              : stemEqOn
              ? 'Stem EQ on'
              : 'Stem EQ off',
          tip: !stemsAudible
              ? 'Stem EQ unavailable'
              : stemEqOn
              ? 'Stem EQ on'
              : 'Stem EQ off',
          description: stemsAudible
              ? 'Route the mixer EQ knobs to the stems instead of the channel: '
                    'VOC, B/O, DRM.'
              : 'The deck is not playing stems right now, so the knobs stay '
                    'on the channel EQ.',
          onPress: () {
            final enabled = !stemEqEnabled;
            unawaited(
              runMixerCommand(
                context,
                () => setDeckStemEqEnabled(ref, widget.deckId, enabled),
              ),
            );
          },
        ),
        _PillOption(
          child: chip('FX', fxOn ? theme.colors.primary : muted),
          selected: fxOn,
          enabled: engineRunning,
          selectedFill: theme.colors.primaryTint,
          semanticsLabel: fxRouted ? 'FX on' : 'FX off',
          tip: fxRouted ? 'FX on' : 'FX off',
          description: 'Route this deck through the FX unit.',
          onPress: () {
            final routed = !fxRouted;
            unawaited(
              runMixerCommand(
                context,
                () => setDeckFxRouted(ref, widget.deckId, routed),
              ),
            );
          },
        ),
      ];
      return _JoinedOptionsPill(
        width: widget.layout.optionsPillWidth,
        pressHeight: widget.pressHeight,
        options: options,
      );
    }

    return _buildNarrow(
      context,
      masterOn: masterOn,
      quantizeOn: quantizeOn,
      slipOn: slipOn,
      stemEqOn: stemEqOn,
      fxOn: fxOn,
    );
  }

  Widget _buildNarrow(
    BuildContext context, {
    required bool masterOn,
    required bool quantizeOn,
    required bool slipOn,
    required bool stemEqOn,
    required bool fxOn,
  }) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final summaryStyle = theme.typography.body.xs.copyWith(
      fontSize: 12,
      height: 1,
      fontWeight: .w600,
    );
    double measure(String text) => _measureText(context, text, summaryStyle);

    final active = <_SummaryOption>[
      if (masterOn)
        _SummaryOption(
          14,
          Icon(LucideIcons.crown, size: 14, color: theme.colors.cueOn),
        ),
      if (quantizeOn)
        _SummaryOption(
          measure('Q'),
          Text('Q', style: summaryStyle.copyWith(color: theme.colors.primary)),
        ),
      if (slipOn)
        _SummaryOption(
          measure('S'),
          Text('S', style: summaryStyle.copyWith(color: _slipOn)),
        ),
      if (stemEqOn)
        _SummaryOption(
          measure('ST'),
          Text('ST', style: summaryStyle.copyWith(color: theme.colors.primary)),
        ),
      if (fxOn)
        _SummaryOption(
          measure('FX'),
          Text('FX', style: summaryStyle.copyWith(color: theme.colors.primary)),
        ),
    ];

    const padding = 18.0;
    const gap = 6.0;
    const chevron = 12.0;
    const emptyIcon = 14.0;
    double widthFor(int count, String? plus) {
      var width = padding;
      for (var i = 0; i < count; i++) {
        if (i > 0) {
          width += gap;
        }
        width += active[i].width;
      }
      if (plus != null) {
        if (count > 0) {
          width += gap;
        }
        width += measure(plus);
      }
      return width + gap + chevron;
    }

    final maxWidth = widget.narrowMaxWidth ?? double.infinity;
    final hasActive = active.isNotEmpty;
    final open = _menuEntry != null;
    final List<_SummaryOption> shown;
    final String? plusText;
    final double width;
    if (!hasActive) {
      shown = const [];
      plusText = null;
      width = padding + emptyIcon + gap + chevron;
    } else {
      final fullWidth = widthFor(active.length, null);
      if (fullWidth <= maxWidth) {
        shown = active;
        plusText = null;
        width = fullWidth;
      } else {
        var chosen = 0;
        var chosenPlus = '+${active.length}';
        var chosenWidth = widthFor(0, chosenPlus);
        for (var k = active.length - 1; k >= 0; k--) {
          final candidatePlus = '+${active.length - k}';
          final candidateWidth = widthFor(k, candidatePlus);
          chosen = k;
          chosenPlus = candidatePlus;
          chosenWidth = candidateWidth;
          if (candidateWidth <= maxWidth) {
            break;
          }
        }
        shown = active.take(chosen).toList();
        plusText = chosenPlus;
        width = chosenWidth > maxWidth ? maxWidth : chosenWidth;
      }
    }

    final children = <Widget>[];
    void addGap() {
      if (children.isNotEmpty) {
        children.add(const SizedBox(width: gap));
      }
    }

    if (!hasActive) {
      children.add(
        Icon(LucideIcons.slidersHorizontal, size: emptyIcon, color: muted),
      );
    } else {
      for (final item in shown) {
        addGap();
        children.add(item.child);
      }
      if (plusText != null) {
        addGap();
        children.add(
          Text(
            plusText,
            style: summaryStyle.copyWith(color: theme.colors.primary),
          ),
        );
      }
    }
    addGap();
    children.add(
      Icon(
        open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
        size: chevron,
        color: hasActive ? theme.colors.primary : muted,
      ),
    );

    final fill = hasActive ? theme.colors.primaryTint : theme.colors.secondary;
    final border = open || hasActive
        ? (open ? Border.all(color: theme.colors.primary) : null)
        : Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          );

    return SizedBox(
      key: const ValueKey('deck-options-button'),
      width: width,
      height: widget.pressHeight,
      child: AppTooltip(
        tip: 'Deck options',
        child: MTappable(
          onPress: _toggleMenu,
          selected: hasActive,
          semanticsLabel: 'Deck options',
          builder: (context, state) {
            return Center(
              child: SizedBox(
                key: const ValueKey('deck-options-button-visual'),
                width: width,
                height: 28,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: fill,
                    border: border,
                    borderRadius: theme.style.borderRadius.pill,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: children,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

double _measureText(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

class _SummaryOption {
  const new(this.width, this.child);

  final double width;
  final Widget child;
}

class _PillOption {
  const new({
    required this.child,
    required this.selected,
    required this.enabled,
    required this.selectedFill,
    required this.semanticsLabel,
    required this.tip,
    required this.onPress,
    this.description,
  });

  final Widget child;
  final bool selected;
  final bool enabled;
  final Color selectedFill;
  final String semanticsLabel;
  final String tip;
  final String? description;
  final VoidCallback onPress;
}

class _JoinedOptionsPill extends StatelessWidget {
  const new({
    required this.width,
    required this.pressHeight,
    required this.options,
  });

  final double width;
  final double pressHeight;
  final List<_PillOption> options;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    const pillHeight = MixerPaneMetrics.deckOptionsPillHeight;
    return SizedBox(
      key: const ValueKey('deck-options-press-area'),
      width: width,
      height: pressHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            key: const ValueKey('deck-options-pill'),
            width: width,
            height: pillHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colors.secondary,
                border: Border.all(
                  color: theme.colors.border,
                  width: theme.style.borderWidth,
                ),
                borderRadius: theme.style.borderRadius.pill,
              ),
            ),
          ),
          SizedBox(
            width: width,
            height: pressHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MixerPaneMetrics.deckOptionsPillPadding,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final option in options)
                    Expanded(
                      child: AppTooltip(
                        tip: option.tip,
                        description: option.description,
                        child: MTappable(
                          onPress: option.enabled ? option.onPress : null,
                          selected: option.selected,
                          semanticsLabel: option.semanticsLabel,
                          builder: (context, state) {
                            final base = option.selected
                                ? option.selectedFill
                                : const Color(0x00000000);
                            final fill = state.hovered || state.pressed
                                ? Color.alphaBlend(theme.hoverWash, base)
                                : base;
                            final vertical = (pressHeight - 28) / 2;
                            return Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: vertical > 0 ? vertical : 0,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: fill,
                                  border: state.focused
                                      ? Border.all(
                                          color: theme.colors.primary,
                                          width: 2,
                                        )
                                      : null,
                                  borderRadius: theme.style.borderRadius.pill,
                                ),
                                child: Center(
                                  child: Opacity(
                                    opacity: state.disabled ? 0.5 : 1,
                                    child: option.child,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NarrowOptionsOverlay extends StatelessWidget {
  const new({
    required this.link,
    required this.offset,
    required this.onDismiss,
    required this.child,
  });

  final LayerLink? link;
  final Offset offset;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final menu = child;
    final link = this.link;
    return Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onDismiss,
            child: const ColoredBox(color: Color(0x00000000)),
          ),
        ),
        if (link != null)
          Positioned(
            top: 0,
            left: 0,
            child: CompositedTransformFollower(
              link: link,
              showWhenUnlinked: false,
              offset: offset,
              child: menu,
            ),
          )
        else
          Positioned(top: 8, left: 8, child: menu),
      ],
    );
  }
}

class _NarrowOptionsMenu extends ConsumerWidget {
  const new({required this.deckId, required this.hasTrack});

  final int deckId;
  final bool hasTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final engineRunning = ref.watch(engineRunningProvider);
    final loadDisabled =
        ref.watch(deckLoadingProvider(deckId)) || !engineRunning;
    final isMaster = ref.watch(deckIsMasterProvider(deckId));
    final quantize = ref.watch(deckQuantizeProvider(deckId));
    final slip = ref.watch(deckSlipEnabledProvider(deckId));
    final stemsAudible = ref.watch(deckStemsAudibleProvider(deckId));
    final stemEqEnabled = ref.watch(deckStemEqEnabledProvider(deckId));
    final fxRouted = ref.watch(deckFxRoutedProvider(deckId));
    final keyLock = ref.watch(deckKeyLockProvider(deckId));

    final masterOn = isMaster && !loadDisabled;
    final quantizeOn = quantize && !loadDisabled;
    final slipOn = slip && !loadDisabled;
    final stemEqOn = stemEqEnabled && stemsAudible && engineRunning;
    final fxOn = fxRouted && engineRunning;

    return Container(
      key: const ValueKey('deck-options-menu'),
      width: 290,
      decoration: BoxDecoration(
        color: theme.colors.secondary,
        borderRadius: BorderRadius.circular(12),
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DeckMenuRow(
            label: 'Master',
            on: masterOn,
            enabled: !loadDisabled && !isMaster,
            onPress: () {
              unawaited(
                runMixerCommand(context, () => setMasterDeck(ref, deckId)),
              );
            },
          ),
          _DeckMenuRow(
            label: 'Quantize',
            on: quantizeOn,
            enabled: !loadDisabled,
            onPress: () {
              final enabled = !quantize;
              unawaited(
                runMixerCommand(
                  context,
                  () => setDeckQuantize(ref, deckId, enabled),
                ),
              );
            },
          ),
          _DeckMenuRow(
            label: 'Slip',
            on: slipOn,
            enabled: !loadDisabled,
            onPress: () {
              final enabled = !slip;
              unawaited(
                runMixerCommand(
                  context,
                  () => setDeckSlip(ref, deckId, enabled),
                ),
              );
            },
          ),
          _DeckMenuRow(
            label: 'Stem EQ',
            on: stemEqOn,
            enabled: engineRunning && stemsAudible,
            onPress: () {
              final enabled = !stemEqEnabled;
              unawaited(
                runMixerCommand(
                  context,
                  () => setDeckStemEqEnabled(ref, deckId, enabled),
                ),
              );
            },
          ),
          _DeckMenuRow(
            label: 'FX',
            on: fxOn,
            enabled: engineRunning,
            onPress: () {
              final routed = !fxRouted;
              unawaited(
                runMixerCommand(
                  context,
                  () => setDeckFxRouted(ref, deckId, routed),
                ),
              );
            },
          ),
          _DeckMenuRow(
            label: 'Key lock',
            on: keyLock,
            enabled: hasTrack && engineRunning,
            onPress: () {
              unawaited(deckSetKeyLock(context, ref, deckId, !keyLock));
            },
          ),
        ],
      ),
    );
  }
}

class _DeckMenuRow extends StatelessWidget {
  const new({
    required this.label,
    required this.on,
    required this.enabled,
    required this.onPress,
  });

  final String label;
  final bool on;
  final bool enabled;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MTappable(
      onPress: enabled ? onPress : null,
      selected: on,
      semanticsLabel: label,
      builder: (context, state) {
        final base = state.hovered || state.pressed
            ? theme.hoverWash
            : const Color(0x00000000);
        return Opacity(
          opacity: enabled ? 1 : 0.5,
          child: DecoratedBox(
            decoration: BoxDecoration(color: base),
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      label,
                      style: theme.typography.body.md.copyWith(
                        fontSize: 16,
                        height: 1,
                        fontWeight: on ? .w600 : .w400,
                        color: on
                            ? theme.colors.foreground
                            : theme.colors.mutedForeground,
                      ),
                    ),
                    if (on)
                      Icon(
                        LucideIcons.check,
                        size: 18,
                        color: theme.colors.primary,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
