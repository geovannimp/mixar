import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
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
/// ←  Set downbeat  →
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

    Widget iconAction({
      required String tip,
      required IconData icon,
      required VoidCallback? onPress,
    }) {
      return deckToolIconAction(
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
      return deckToolIconPair(
        layout: layout,
        leading: minus,
        center: field,
        trailing: plus,
      );
    }

    Widget downbeatAction() {
      return deckToolLabelledAction(
        label: 'Set downbeat',
        semanticsLabel: 'Set downbeat at playhead',
        onPress: controlsDisabled ? null : onSetDownbeat,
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
      return deckToolIconPair(
        layout: layout,
        leading: back,
        center: downbeatAction(),
        trailing: forward,
      );
    }

    // Every mode can meet a short deck pane: the stacked and ultra forms add
    // 48 dp rows, and a short wide pane tightens its spacing. The scroll area
    // is the final fallback so the bottom nudge row is never clipped.
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final metrics = deckToolMetricsOf(
          constraints,
          railOnRight: railOnRight,
        );
        final controls = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Grid', style: deckToolSectionStyle(context)),
            SizedBox(height: metrics.sectionGap),
            deckToolGroupLabel(context, 'Tempo', bottom: metrics.labelGap),
            tempoGroup(metrics.layout),
            SizedBox(height: metrics.groupGap),
            deckToolGroupLabel(context, 'Alignment', bottom: metrics.labelGap),
            alignmentGroup(metrics.layout),
          ],
        );
        return deckToolFrame(
          metrics: metrics,
          scrollKey: const ValueKey('deck-grid-scroll'),
          child: controls,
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
    final bpmTextStyle = theme.typography.mono.md.copyWith(
      fontWeight: FontWeight.w700,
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
        size: MixarSize.xl,
        horizontalPadding: widget.compact ? 4 : 12,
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
