import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Beat-grid edit panel for the performance surface.
///
/// ```text
/// Grid
/// Tempo
/// −  [128.00]  +
/// Alignment
/// ←  Set downbeat at playhead  →
/// ```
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

  bool get _controlsDisabled => disabled || !hasTrack;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final controlsDisabled = _controlsDisabled;

    Widget iconAction({
      required String tip,
      required IconData icon,
      required VoidCallback? onPress,
    }) {
      return deckToolIconAction(
        context: context,
        tip: tip,
        icon: icon,
        onPress: controlsDisabled ? null : onPress,
      );
    }

    Widget tempoGroup(DeckToolLayout layout) {
      final field = _BpmField(
        bpm: bpm,
        enabled: !controlsDisabled,
        onSubmit: onBpmSubmit,
        compact: layout == DeckToolLayout.ultra,
      );
      final minus = iconAction(
        tip: 'Decrease BPM',
        icon: LucideIcons.minus,
        onPress: onBpmDown,
      );
      final plus = iconAction(
        tip: 'Increase BPM',
        icon: LucideIcons.plus,
        onPress: onBpmUp,
      );
      return switch (layout) {
        DeckToolLayout.wide => Row(
          children: [
            minus,
            const SizedBox(width: 8),
            Expanded(child: field),
            const SizedBox(width: 8),
            plus,
          ],
        ),
        DeckToolLayout.stacked => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            const SizedBox(height: 8),
            Row(children: [minus, const Spacer(), plus]),
          ],
        ),
        DeckToolLayout.ultra => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            const SizedBox(height: 8),
            Center(child: minus),
            const SizedBox(height: 8),
            Center(child: plus),
          ],
        ),
      };
    }

    Widget downbeatAction() {
      return LayoutBuilder(
        builder: (context, constraints) {
          // MixerButton lays its label out in a Row, which gives children an
          // unbounded width. A fixed text width lets the full label wrap
          // instead of overflowing a narrow panel.
          // Narrow actions drop their insets so the whole word "downbeat"
          // stays on one line instead of splitting.
          final padding = EdgeInsets.symmetric(
            horizontal: constraints.maxWidth < 140 ? 2 : 10,
            vertical: 12,
          );
          final textWidth = constraints.hasBoundedWidth
              ? (constraints.maxWidth - padding.horizontal).clamp(
                  0.0,
                  double.infinity,
                )
              : null;
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kDeckToolTouchTarget),
            child: MixerButton(
              variant: .outline,
              size: .sm,
              padding: padding,
              semanticsLabel: 'Set downbeat at playhead',
              onPress: controlsDisabled ? null : onSetDownbeat,
              child: SizedBox(
                width: textWidth,
                child: Text(
                  'Set downbeat at playhead',
                  textAlign: TextAlign.center,
                  style: deckToolActionStyle(context),
                ),
              ),
            ),
          );
        },
      );
    }

    Widget alignmentGroup(DeckToolLayout layout) {
      final back = iconAction(
        tip: 'Nudge grid back',
        icon: LucideIcons.arrowLeftFromLine,
        onPress: onNudgeBack,
      );
      final forward = iconAction(
        tip: 'Nudge grid forward',
        icon: LucideIcons.arrowRightFromLine,
        onPress: onNudgeForward,
      );
      return switch (layout) {
        DeckToolLayout.wide => Row(
          children: [
            back,
            const SizedBox(width: 8),
            Expanded(child: downbeatAction()),
            const SizedBox(width: 8),
            forward,
          ],
        ),
        DeckToolLayout.stacked => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            downbeatAction(),
            const SizedBox(height: 8),
            Row(children: [back, const Spacer(), forward]),
          ],
        ),
        DeckToolLayout.ultra => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            downbeatAction(),
            const SizedBox(height: 8),
            Center(child: back),
            const SizedBox(height: 8),
            Center(child: forward),
          ],
        ),
      };
    }

    // Every mode can meet a short deck pane: the stacked and ultra forms add
    // 48 dp rows, and a short wide pane tightens its spacing. The scroll area
    // is the final fallback so the bottom nudge row is never clipped.
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final groupWidth = constraints.maxWidth - 32;
        final layout = deckToolLayoutFor(groupWidth);
        final wide = layout == DeckToolLayout.wide;
        final ultra = layout == DeckToolLayout.ultra;
        final short =
            wide &&
            constraints.hasBoundedHeight &&
            constraints.maxHeight < kDeckToolShortHeight;
        final labelGap = short ? 0.0 : (wide ? 6.0 : 2.0);
        final sectionGap = short ? 2.0 : (wide ? 12.0 : 8.0);
        final groupGap = short ? 2.0 : (wide ? 12.0 : 8.0);
        final controls = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Grid', style: deckToolSectionStyle(context)),
              SizedBox(height: sectionGap),
              deckToolGroupLabel(context, 'Tempo', bottom: labelGap),
              tempoGroup(layout),
              SizedBox(height: groupGap),
              deckToolGroupLabel(context, 'Alignment', bottom: labelGap),
              alignmentGroup(layout),
            ],
          ),
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            // A single 48 dp target must fit the four-deck pane's 49 px
            // control area once the 48 px tab rail is taken out.
            horizontal: ultra ? 4 : 16,
            vertical: wide ? (short ? 4 : 16) : 8,
          ),
          child: DeckToolScrollArea(
            center: wide,
            scrollKey: const ValueKey('deck-grid-scroll'),
            child: controls,
          ),
        );
      },
    );

    if (!bordered) {
      return body;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colors.border),
        borderRadius: theme.style.borderRadius.md,
        color: theme.colors.background.withValues(alpha: 0.8),
      ),
      child: body,
    );
  }
}

class _BpmField extends StatefulWidget {
  const new({
    required this.bpm,
    required this.enabled,
    required this.onSubmit,
    this.compact = false,
  });

  final double? bpm;
  final bool enabled;
  final ValueChanged<double> onSubmit;

  /// Ultra-narrow decks drop the field's horizontal insets so the full
  /// two-decimal value fits beside the 48 dp icon pairs.
  final bool compact;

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

  void _onScroll(PointerScrollEvent event) {
    // The panel scrolls now, so an unfocused wheel over the field belongs to
    // the panel. Tempo nudging is an editing gesture only.
    if (!widget.enabled || !_focus.hasFocus || event.scrollDelta.dy == 0) {
      return;
    }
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
    final bpmTextStyle = theme.typography.mono.md.copyWith(
      fontWeight: FontWeight.w700,
      fontFeatures: const [
        FontFeature.tabularFigures(),
        FontFeature.slashedZero(),
      ],
    );

    return Listener(
      onPointerSignal: (signal) {
        if (signal is PointerScrollEvent) {
          _onScroll(signal);
        }
      },
      child: MixarInput(
        enabled: widget.enabled,
        hint: 'BPM',
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.done,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.]'))],
        style: bpmTextStyle,
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 4 : 12,
          vertical: 12,
        ),
        controller: _controller,
        focusNode: _focus,
        onChanged: (_) => _hasUserEdit = true,
        onSubmitted: (_) => _commit(),
      ),
    );
  }
}
