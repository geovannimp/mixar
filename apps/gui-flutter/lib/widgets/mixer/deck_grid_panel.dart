import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Beat-grid edit panel for the performance surface.
///
/// Two captioned pill rows: Tempo (minus, editable BPM, plus) and Alignment
/// (nudge back, Set downbeat, nudge forward). Captions drop before rows shrink
/// when the pane is short; below the minimum row height the panel scrolls.
class DeckGridPanel extends StatelessWidget {
  const new({
    required this.bpm,
    required this.onSetDownbeat,
    required this.onNudgeBack,
    required this.onNudgeForward,
    required this.onBpmDown,
    required this.onBpmUp,
    required this.onBpmSubmit,
    this.hasTrack = false,
    this.disabled = false,
    this.bordered = true,
    this.railOnRight = false,
    super.key,
  });

  final double? bpm;
  final VoidCallback? onSetDownbeat;
  final VoidCallback onNudgeBack;
  final VoidCallback onNudgeForward;
  final VoidCallback onBpmDown;
  final VoidCallback onBpmUp;
  final ValueChanged<double> onBpmSubmit;
  final bool hasTrack;
  final bool disabled;
  final bool bordered;

  /// Whether the performance tab rail sits on the right edge of the panel.
  final bool railOnRight;

  bool get _controlsDisabled => disabled || !hasTrack;

  @override
  Widget build(BuildContext context) {
    final controlsDisabled = _controlsDisabled;

    Widget caption(BuildContext context, String label) {
      return SizedBox(
        height: MixerPaneMetrics.deckGridCaptionHeight,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(label, style: deckToolGroupStyle(context)),
        ),
      );
    }

    Widget gridRow({
      required BuildContext context,
      required double rowHeight,
      required Widget leading,
      required Widget center,
      required Widget trailing,
      bool dividers = false,
    }) {
      final theme = context.theme;
      final dividerHeight = rowHeight < 24 ? rowHeight : 24.0;
      return SizedBox(
        height: rowHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.secondary,
            border: Border.all(
              color: theme.colors.border,
              width: theme.style.borderWidth,
            ),
            borderRadius: theme.style.borderRadius.pill,
          ),
          child: Row(
            children: [
              leading,
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    center,
                    if (dividers) ...[
                      Positioned(
                        left: 0,
                        top: (rowHeight - dividerHeight) / 2,
                        child: SizedBox(
                          width: theme.style.borderWidth,
                          height: dividerHeight,
                          child: ColoredBox(color: theme.colors.border),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: (rowHeight - dividerHeight) / 2,
                        child: SizedBox(
                          width: theme.style.borderWidth,
                          height: dividerHeight,
                          child: ColoredBox(color: theme.colors.border),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      );
    }

    final body = LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : double.infinity;
        const captionHeight = MixerPaneMetrics.deckGridCaptionHeight;
        const captionGap = MixerPaneMetrics.deckGridCaptionGap;
        const rowBase = MixerPaneMetrics.deckGridRowHeight;
        const groupGap = MixerPaneMetrics.deckGridGroupGap;
        const rowGap = MixerPaneMetrics.deckGridRowGap;
        const minRow = MixerPaneMetrics.deckGridMinRowHeight;
        const fullHeight =
            captionHeight +
            captionGap +
            rowBase +
            groupGap +
            captionHeight +
            captionGap +
            rowBase;
        const bareHeight = rowBase + rowGap + rowBase;
        const minHeight = minRow * 2 + rowGap;

        final showCaptions = available >= fullHeight;
        final double rowHeight;
        if (showCaptions || available >= bareHeight) {
          rowHeight = rowBase;
        } else if (available >= minHeight) {
          rowHeight = ((available - rowGap) / 2).clamp(minRow, rowBase);
        } else {
          rowHeight = minRow;
        }

        final rowWidth = constraints.hasBoundedWidth
            ? math.min(
                MixerPaneMetrics.deckGridMaxWidth,
                math.max(
                  0.0,
                  constraints.maxWidth -
                      MixerPaneMetrics.deckGridHorizontalInset * 2,
                ),
              )
            : MixerPaneMetrics.deckGridMaxWidth;
        final endWidth = rowWidth >= rowBase * 2 + minRow
            ? MixerPaneMetrics.deckGridEndButtonWidth
            : ((rowWidth - minRow) / 2).clamp(
                0.0,
                MixerPaneMetrics.deckGridEndButtonWidth,
              );

        Widget endButton({
          required IconData icon,
          required String tip,
          required String semanticsLabel,
          required VoidCallback onPress,
        }) {
          return deckToolGlyphButton(
            icon: icon,
            tip: tip,
            semanticsLabel: semanticsLabel,
            width: endWidth,
            height: rowHeight,
            onPress: controlsDisabled ? null : onPress,
          );
        }

        final tempoRow = gridRow(
          context: context,
          rowHeight: rowHeight,
          leading: endButton(
            icon: LucideIcons.minus,
            tip: 'Decrease BPM',
            semanticsLabel: 'Decrease BPM',
            onPress: onBpmDown,
          ),
          center: _BpmField(
            bpm: bpm,
            enabled: !controlsDisabled,
            height: rowHeight,
            onSubmit: onBpmSubmit,
          ),
          trailing: endButton(
            icon: LucideIcons.plus,
            tip: 'Increase BPM',
            semanticsLabel: 'Increase BPM',
            onPress: onBpmUp,
          ),
        );

        final alignmentRow = gridRow(
          context: context,
          rowHeight: rowHeight,
          dividers: true,
          leading: endButton(
            icon: LucideIcons.arrowLeft,
            tip: 'Nudge grid back',
            semanticsLabel: 'Nudge grid back',
            onPress: onNudgeBack,
          ),
          center: deckToolTextButton(
            label: 'Set downbeat',
            semanticsLabel: 'Set downbeat at playhead',
            height: rowHeight,
            onPress: controlsDisabled ? null : onSetDownbeat,
          ),
          trailing: endButton(
            icon: LucideIcons.arrowRight,
            tip: 'Nudge grid forward',
            semanticsLabel: 'Nudge grid forward',
            onPress: onNudgeForward,
          ),
        );

        final controls = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showCaptions) ...[
              caption(context, 'Tempo'),
              const SizedBox(height: captionGap),
            ],
            tempoRow,
            SizedBox(height: showCaptions ? groupGap : rowGap),
            if (showCaptions) ...[
              caption(context, 'Alignment'),
              const SizedBox(height: captionGap),
            ],
            alignmentRow,
          ],
        );

        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MixerPaneMetrics.deckGridHorizontalInset,
          ),
          child: DeckToolScrollArea(
            center: true,
            scrollKey: const ValueKey('deck-grid-scroll'),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: MixerPaneMetrics.deckGridMaxWidth,
                ),
                child: SizedBox(width: double.infinity, child: controls),
              ),
            ),
          ),
        );
      },
    );

    if (!bordered) {
      return body;
    }

    return DecoratedBox(
      decoration: deckToolSurfaceDecoration(context),
      child: body,
    );
  }
}

class _BpmField extends StatefulWidget {
  const new({
    required this.bpm,
    required this.enabled,
    required this.height,
    required this.onSubmit,
  });

  final double? bpm;
  final bool enabled;
  final double height;
  final ValueChanged<double> onSubmit;

  @override
  State<_BpmField> createState() => _BpmFieldState();
}

class _BpmFieldState extends State<_BpmField> {
  late final TextEditingController _controller;
  late final FocusNode _focus;
  bool _hasUserEdit = false;
  double? _displayedBpmSource;

  @override
  void initState() {
    super.initState();
    _displayedBpmSource = widget.bpm;
    _controller = TextEditingController(text: _display(widget.bpm));
    _focus = FocusNode()..addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _BpmField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.bpm != oldWidget.bpm) {
      _showBpm(widget.bpm);
    }
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocusChange)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) {
      _commit();
    }
  }

  void _commit() {
    final text = _controller.text;
    final restoredDisplay =
        widget.bpm == _displayedBpmSource &&
        text == _display(_displayedBpmSource);
    final parsed = widget.enabled && _hasUserEdit && !restoredDisplay
        ? parseGridBpm(text)
        : null;
    if (parsed == null) {
      _showBpm(widget.bpm);
      return;
    }
    _showBpm(parsed);
    if (widget.bpm == null || (widget.bpm! - parsed).abs() > 1e-6) {
      widget.onSubmit(parsed);
    }
  }

  void _onPointerSignal(PointerSignalEvent signal) {
    if (signal is! PointerScrollEvent) {
      return;
    }
    // The panel scrolls now, so an unfocused wheel over the field belongs to
    // the panel. Tempo nudging is an editing gesture only, and claiming the
    // signal while focused stops the enclosing scroll view from also moving.
    if (!widget.enabled || !_focus.hasFocus || signal.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(signal, (event) {
      _nudgeTempo(event as PointerScrollEvent);
    });
  }

  void _nudgeTempo(PointerScrollEvent event) {
    final step = shiftKeyPressed() ? kGridBpmCoarseStep : kGridBpmStep;
    final base = parseGridBpm(_controller.text) ?? widget.bpm ?? defaultGridBpm;
    final next = stepGridBpm(base, event.scrollDelta.dy < 0 ? step : -step);
    _showBpm(next);
    widget.onSubmit(next);
  }

  void _showBpm(double? bpm) {
    _hasUserEdit = false;
    _displayedBpmSource = bpm;
    final text = _display(bpm);
    if (_controller.text != text) {
      _controller.text = text;
    }
  }

  static String _display(double? bpm) => bpm == null ? '' : formatBpm(bpm);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final bpmTextStyle = theme.typography.mono.sm.copyWith(
      fontSize: MixerPaneMetrics.deckGridValueSize,
      fontWeight: FontWeight.w600,
      height: 1,
      fontFeatures: const [
        FontFeature.tabularFigures(),
        FontFeature.slashedZero(),
      ],
    );

    return Listener(
      onPointerSignal: _onPointerSignal,
      child: MixarInput(
        enabled: widget.enabled,
        hint: 'BPM',
        borderless: true,
        height: widget.height,
        horizontalPadding: 4,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.]'))],
        style: bpmTextStyle,
        controller: _controller,
        focusNode: _focus,
        onChanged: (_) => _hasUserEdit = true,
        onSubmitted: (_) => _commit(),
      ),
    );
  }
}
