import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Smallest touch target every grid control keeps.
const _kGridTouchTarget = 48.0;

/// Below this width the icon buttons move onto their own line so the tempo
/// field and the downbeat action keep their labels.
const _kGridStackWidth = 200.0;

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
    final sectionStyle = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.4,
    );
    final groupStyle = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.8,
    );
    final actionStyle = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w700,
    );

    Widget groupLabel(String label, {double bottom = 6}) => Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Text(label, style: groupStyle),
    );

    Widget iconAction({
      required String tip,
      required IconData icon,
      required VoidCallback? onPress,
    }) {
      return SizedBox.square(
        dimension: _kGridTouchTarget,
        child: AppTooltip(
          tip: tip,
          child: MixerButton.icon(
            variant: .outline,
            size: .sm,
            semanticsLabel: tip,
            onPress: controlsDisabled ? null : onPress,
            child: Icon(icon, size: 18),
          ),
        ),
      );
    }

    final bpmField = _BpmField(
      bpm: bpm,
      enabled: !controlsDisabled,
      onSubmit: onBpmSubmit,
    );

    final tempoRow = LayoutBuilder(
      builder: (context, constraints) {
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
        if (constraints.maxWidth < _kGridStackWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bpmField,
              const SizedBox(height: 8),
              Row(children: [minus, const Spacer(), plus]),
            ],
          );
        }
        return Row(
          children: [
            minus,
            const SizedBox(width: 8),
            Expanded(child: bpmField),
            const SizedBox(width: 8),
            plus,
          ],
        );
      },
    );

    Widget downbeatAction() {
      const padding = EdgeInsets.symmetric(horizontal: 10, vertical: 12);
      return LayoutBuilder(
        builder: (context, constraints) {
          // MixerButton lays its label out in a Row, which gives children an
          // unbounded width. A fixed text width lets the full label wrap
          // instead of overflowing a narrow panel.
          final textWidth = constraints.hasBoundedWidth
              ? (constraints.maxWidth - padding.horizontal).clamp(
                  0.0,
                  double.infinity,
                )
              : null;
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kGridTouchTarget),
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
                  style: actionStyle,
                ),
              ),
            ),
          );
        },
      );
    }

    final alignmentRow = LayoutBuilder(
      builder: (context, constraints) {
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
        if (constraints.maxWidth < _kGridStackWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              downbeatAction(),
              const SizedBox(height: 8),
              Row(children: [back, const Spacer(), forward]),
            ],
          );
        }
        return Row(
          children: [
            back,
            const SizedBox(width: 8),
            Expanded(child: downbeatAction()),
            const SizedBox(width: 8),
            forward,
          ],
        );
      },
    );

    // The stacked form needs a second 48 dp row in each group, so it can be
    // taller than a short deck pane. Compact its spacing and scroll when the
    // content still does not fit instead of clipping the bottom nudge row.
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth - 32 < _kGridStackWidth;
        final labelGap = stacked ? 2.0 : 6.0;
        final sectionGap = stacked ? 8.0 : 12.0;
        final groupGap = stacked ? 8.0 : 12.0;
        final controls = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Grid', style: sectionStyle),
              SizedBox(height: sectionGap),
              groupLabel('Tempo', bottom: labelGap),
              tempoRow,
              SizedBox(height: groupGap),
              groupLabel('Alignment', bottom: labelGap),
              alignmentRow,
            ],
          ),
        );
        return Padding(
          padding: stacked
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
              : const EdgeInsets.all(16),
          child: stacked
              ? SingleChildScrollView(child: controls)
              : Center(child: controls),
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
  const new({required this.bpm, required this.enabled, required this.onSubmit});

  final double? bpm;
  final bool enabled;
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

  void _onScroll(PointerScrollEvent event) {
    if (!widget.enabled || event.scrollDelta.dy == 0) {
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        controller: _controller,
        focusNode: _focus,
        onChanged: (_) => _hasUserEdit = true,
        onSubmitted: (_) => _commit(),
      ),
    );
  }
}
