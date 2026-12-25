import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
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
    required this.layout,
    required this.pressHeight,
    this.visualCenterHeight,
    this.narrowMaxWidth,
    this.menuLink,
    this.menuOffset,
    this.menuAnchorKey,
    super.key,
  });

  final int deckId;
  final DeckLayout layout;

  /// Press height of the options control: the wide pill spans its title row;
  /// the narrow options button always gets the 48 px press target.
  final double pressHeight;

  /// Height of the row the visual sits in when it differs from [pressHeight]
  /// (the 44 px narrow-short title row inside the 48 px press target).
  final double? visualCenterHeight;
  final double? narrowMaxWidth;
  final LayerLink? menuLink;
  final Offset? menuOffset;
  final GlobalKey? menuAnchorKey;

  @override
  ConsumerState<DeckToggles> createState() => _DeckTogglesState();
}

class _DeckTogglesState extends ConsumerState<DeckToggles> {
  OverlayEntry? _menuEntry;
  final _optionsFocusNode = FocusNode(debugLabel: 'deck-options-button');
  final _menuFocusScopeNode = FocusScopeNode(debugLabel: 'deck-options-menu');

  @override
  void didUpdateWidget(covariant DeckToggles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.layout.wide) {
      _removeMenu();
      return;
    }
    if (_menuEntry != null &&
        (oldWidget.menuOffset != widget.menuOffset ||
            oldWidget.menuLink != widget.menuLink ||
            oldWidget.menuAnchorKey != widget.menuAnchorKey)) {
      _menuEntry?.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    _removeMenu();
    _optionsFocusNode.dispose();
    _menuFocusScopeNode.dispose();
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _optionsFocusNode.requestFocus();
        }
      });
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
        offset:
            widget.menuOffset ??
            Offset(
              MixerPaneMetrics.deckOptionsMenuEdgeInset,
              widget.pressHeight + MixerPaneMetrics.deckOptionsMenuAnchorGap,
            ),
        anchorKey: widget.menuAnchorKey,
        onDismiss: _closeMenu,
        focusScopeNode: _menuFocusScopeNode,
        menuBuilder: (maxWidth, maxHeight) => _NarrowOptionsMenu(
          deckId: widget.deckId,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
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
          MixerPaneMetrics.deckOptionsSummaryIconSize,
          Icon(
            LucideIcons.crown,
            size: MixerPaneMetrics.deckOptionsSummaryIconSize,
            color: theme.colors.cueOn,
          ),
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

    const padding = MixerPaneMetrics.deckOptionsNarrowButtonPadding * 2;
    const gap = MixerPaneMetrics.deckOptionsSummaryGap;
    const chevron = MixerPaneMetrics.deckOptionsSummaryChevronSize;
    const emptyIcon = MixerPaneMetrics.deckOptionsSummaryIconSize;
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
    final widthLimit = math.max(0.0, maxWidth);
    final hasActive = active.isNotEmpty;
    final open = _menuEntry != null;
    final List<_SummaryOption> shown;
    final String? plusText;
    final double rawWidth;
    if (!hasActive) {
      shown = const [];
      plusText = null;
      rawWidth = padding + emptyIcon + gap + chevron;
    } else {
      final fullWidth = widthFor(active.length, null);
      if (fullWidth <= maxWidth) {
        shown = active;
        plusText = null;
        rawWidth = fullWidth;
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
        if (chosenWidth > maxWidth) {
          shown = const [];
          plusText = null;
          rawWidth = padding + emptyIcon + gap + chevron;
        } else {
          shown = active.take(chosen).toList();
          plusText = chosenPlus;
          rawWidth = chosenWidth;
        }
      }
    }
    final width = math.min(rawWidth, widthLimit);

    final children = <Widget>[];
    void addGap() {
      if (children.isNotEmpty) {
        children.add(const SizedBox(width: gap));
      }
    }

    if (!hasActive || (shown.isEmpty && plusText == null)) {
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
          key: const ValueKey('deck-options-button-tappable'),
          focusNode: _optionsFocusNode,
          onPress: _toggleMenu,
          selected: hasActive,
          semanticsLabel: 'Deck options',
          builder: (context, state) {
            final focused = state.focused && !state.disabled;
            final visualFill = state.hovered || state.pressed
                ? Color.alphaBlend(theme.hoverWash, fill)
                : fill;
            final visualBorder = focused
                ? Border.all(
                    color: theme.colors.primary,
                    width: theme.style.borderWidth * 2,
                  )
                : border;
            final centerHeight =
                widget.visualCenterHeight ?? widget.pressHeight;
            final visualOffset = (centerHeight - widget.pressHeight) / 2;
            return Center(
              child: Transform.translate(
                offset: Offset(0, visualOffset),
                child: SizedBox(
                  key: const ValueKey('deck-options-button-visual'),
                  width: width,
                  height: MixerPaneMetrics.deckOptionsNarrowButtonHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: visualFill,
                      border: visualBorder,
                      borderRadius: theme.style.borderRadius.pill,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal:
                            MixerPaneMetrics.deckOptionsNarrowButtonPadding,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: ExcludeSemantics(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: children,
                            ),
                          ),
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
                            final vertical =
                                (pressHeight -
                                    MixerPaneMetrics
                                        .deckOptionsPillSegmentHeight) /
                                2;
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
                                          width: theme.style.borderWidth * 2,
                                        )
                                      : null,
                                  borderRadius: theme.style.borderRadius.pill,
                                ),
                                child: Center(
                                  child: Opacity(
                                    opacity: state.disabled
                                        ? theme.colors.disabledOpacity
                                        : 1,
                                    child: ExcludeSemantics(
                                      child: option.child,
                                    ),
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
    required this.focusScopeNode,
    required this.menuBuilder,
    this.anchorKey,
  });

  final LayerLink? link;
  final Offset offset;
  final GlobalKey? anchorKey;
  final VoidCallback onDismiss;
  final FocusScopeNode focusScopeNode;
  final Widget Function(double maxWidth, double? maxHeight) menuBuilder;

  Rect? _anchorRect() {
    final anchorContext = anchorKey?.currentContext;
    final renderObject = anchorContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onDismiss},
      child: FocusScope(
        node: focusScopeNode,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = constraints.biggest;
            final link = this.link;
            const edge = MixerPaneMetrics.deckOptionsMenuEdgeInset;
            final anchorRect = _anchorRect();
            final rawWidth = MixerPaneMetrics.deckOptionsMenuWidth;
            final rawHeight = MixerPaneMetrics.deckOptionsMenuHeight;
            final availableWidth = math.max(0.0, viewport.width - edge * 2);
            final availableHeight = math.max(0.0, viewport.height - edge * 2);
            final menuWidth = availableWidth > 0
                ? math.min(rawWidth, availableWidth)
                : rawWidth;
            final maxHeight = availableHeight > 0 && availableHeight < rawHeight
                ? availableHeight
                : null;
            final displayHeight = maxHeight ?? rawHeight;

            var followerOffset = offset;
            double? fallbackLeft;
            double? fallbackTop;
            if (anchorRect != null) {
              final rawLeft = anchorRect.left + offset.dx;
              final maxLeft = math.max(edge, viewport.width - edge - menuWidth);
              final menuLeft = rawLeft.clamp(edge, maxLeft);
              final desiredTop = anchorRect.top + offset.dy;
              final spaceBelow = viewport.height - edge - desiredTop;
              final spaceAbove = anchorRect.top - edge;
              double menuTop;
              if (spaceBelow >= displayHeight) {
                menuTop = desiredTop;
              } else if (spaceAbove >= displayHeight) {
                menuTop =
                    anchorRect.top -
                    MixerPaneMetrics.deckOptionsMenuAnchorGap -
                    displayHeight;
              } else {
                final rawTop = spaceBelow >= spaceAbove
                    ? desiredTop
                    : anchorRect.top -
                          MixerPaneMetrics.deckOptionsMenuAnchorGap -
                          displayHeight;
                final maxTop = math.max(
                  edge,
                  viewport.height - edge - displayHeight,
                );
                menuTop = rawTop.clamp(edge, maxTop);
              }
              followerOffset = Offset(
                menuLeft - anchorRect.left,
                menuTop - anchorRect.top,
              );
              fallbackLeft = menuLeft;
              fallbackTop = menuTop;
            } else if (link == null) {
              fallbackLeft = edge;
              fallbackTop = edge;
            }

            final menu = menuBuilder(menuWidth, maxHeight);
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
                      offset: followerOffset,
                      child: menu,
                    ),
                  )
                else
                  Positioned(
                    top: fallbackTop ?? edge,
                    left: fallbackLeft ?? edge,
                    child: menu,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NarrowOptionsMenu extends ConsumerStatefulWidget {
  const new({required this.deckId, this.maxWidth, this.maxHeight});

  final int deckId;
  final double? maxWidth;
  final double? maxHeight;

  @override
  ConsumerState<_NarrowOptionsMenu> createState() => _NarrowOptionsMenuState();
}

class _NarrowOptionsMenuState extends ConsumerState<_NarrowOptionsMenu> {
  static const _rowCount = MixerPaneMetrics.deckOptionsMenuRowCount;
  final List<FocusNode> _rowFocus = [
    for (var i = 0; i < _rowCount; i++)
      FocusNode(debugLabel: 'deck-options-row-$i'),
  ];
  var _enabled = List<bool>.filled(_rowCount, false);
  var _requestedInitialFocus = false;

  @override
  void dispose() {
    for (final node in _rowFocus) {
      node.dispose();
    }
    super.dispose();
  }

  void _focusFirst() {
    if (!mounted) {
      return;
    }
    final index = _enabled.indexWhere((enabled) => enabled);
    if (index >= 0) {
      _rowFocus[index].requestFocus();
    } else {
      FocusScope.of(context).requestFocus();
    }
  }

  void _moveFocus(int delta) {
    final current = _rowFocus.indexWhere((node) => node.hasFocus);
    if (current < 0) {
      _focusFirst();
      return;
    }
    var index = current;
    for (var step = 0; step < _rowCount; step++) {
      index = (index + delta + _rowCount) % _rowCount;
      if (_enabled[index]) {
        _rowFocus[index].requestFocus();
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final deckId = widget.deckId;
    final engineRunning = ref.watch(engineRunningProvider);
    final loadDisabled =
        ref.watch(deckLoadingProvider(deckId)) || !engineRunning;
    final hasTrack = ref.watch(deckHasTrackProvider(deckId));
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
    final keyLockEnabled = hasTrack && engineRunning;
    final keyLockOn = keyLock && hasTrack && engineRunning;

    final enabledRows = <bool>[
      !loadDisabled && !isMaster,
      !loadDisabled,
      !loadDisabled,
      engineRunning && stemsAudible,
      engineRunning,
      keyLockEnabled,
    ];
    _enabled = enabledRows;
    if (!_requestedInitialFocus) {
      _requestedInitialFocus = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusFirst();
        }
      });
    }

    final radius = theme.style.borderRadius.dialog;
    final rows = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DeckMenuRow(
          label: 'Master',
          on: masterOn,
          enabled: enabledRows[0],
          focusNode: _rowFocus[0],
          onPress: () {
            unawaited(
              runMixerCommand(context, () => setMasterDeck(ref, deckId)),
            );
          },
        ),
        _DeckMenuRow(
          label: 'Quantize',
          on: quantizeOn,
          enabled: enabledRows[1],
          focusNode: _rowFocus[1],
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
          enabled: enabledRows[2],
          focusNode: _rowFocus[2],
          onPress: () {
            final enabled = !slip;
            unawaited(
              runMixerCommand(context, () => setDeckSlip(ref, deckId, enabled)),
            );
          },
        ),
        _DeckMenuRow(
          label: 'Stem EQ',
          on: stemEqOn,
          enabled: enabledRows[3],
          focusNode: _rowFocus[3],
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
          enabled: enabledRows[4],
          focusNode: _rowFocus[4],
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
          on: keyLockOn,
          enabled: enabledRows[5],
          focusNode: _rowFocus[5],
          onPress: () {
            unawaited(deckSetKeyLock(context, ref, deckId, !keyLock));
          },
        ),
      ],
    );
    final scrollable =
        widget.maxHeight != null &&
        widget.maxHeight! < MixerPaneMetrics.deckOptionsMenuHeight;
    final menu = Container(
      key: const ValueKey('deck-options-menu'),
      width: widget.maxWidth ?? MixerPaneMetrics.deckOptionsMenuWidth,
      constraints: widget.maxHeight == null
          ? null
          : BoxConstraints(maxHeight: widget.maxHeight!),
      decoration: BoxDecoration(
        color: theme.colors.secondary,
        borderRadius: radius,
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        ),
        borderRadius: radius,
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.symmetric(
        vertical: MixerPaneMetrics.deckOptionsMenuVerticalPadding,
      ),
      child: scrollable ? SingleChildScrollView(child: rows) : rows,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveFocus(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveFocus(-1),
      },
      child: menu,
    );
  }
}

class _DeckMenuRow extends StatelessWidget {
  const new({
    required this.label,
    required this.on,
    required this.enabled,
    required this.onPress,
    required this.focusNode,
  });

  final String label;
  final bool on;
  final bool enabled;
  final VoidCallback onPress;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MTappable(
      key: ValueKey('deck-menu-row-$label'),
      focusNode: focusNode,
      onPress: enabled ? onPress : null,
      selected: on,
      semanticsLabel: label,
      builder: (context, state) {
        final focused = state.focused && !state.disabled;
        final active = state.hovered || state.pressed || focused;
        final fill = active ? theme.hoverWash : const Color(0x00000000);
        final border = focused
            ? Border.all(
                color: theme.colors.primary,
                width: theme.style.borderWidth,
              )
            : null;
        return Opacity(
          opacity: enabled ? 1 : theme.colors.disabledOpacity,
          child: DecoratedBox(
            decoration: BoxDecoration(color: fill, border: border),
            child: SizedBox(
              height: MixerPaneMetrics.deckOptionsMenuRowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal:
                      MixerPaneMetrics.deckOptionsMenuRowHorizontalPadding,
                ),
                child: ExcludeSemantics(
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
                          size: MixerPaneMetrics.deckOptionsMenuCheckSize,
                          color: theme.colors.primary,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
