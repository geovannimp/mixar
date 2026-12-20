import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_button.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_face.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_grid.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Key Shift pad mode: eight latch pads for the semitone [page].
///
/// Press latches the page action (absolute semitones, RESET, UP, DOWN); SYNC is
/// a no-op. This grid only reflects [activeSemitones]; page-5 specials
/// (RESET/UP/DOWN/SYNC) never highlight as an absolute semitone.
class KeyShiftPads extends StatelessWidget {
  const new({
    required this.page,
    required this.activeSemitones,
    required this.onPress,
    required this.inset,
    this.leadingInset,
    this.trailingInset,
    this.disabled = false,
    super.key,
  });

  final int page;
  final int activeSemitones;
  final ValueChanged<int> onPress;
  final bool disabled;

  /// Shared with the mode header so the pads line up with its controls.
  final double inset;
  final double? leadingInset;
  final double? trailingInset;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final pads = keyShiftPage(page);
    return PadGrid(
      inset: inset,
      leadingInset: leadingInset,
      trailingInset: trailingInset,
      children: [
        for (var slot = 0; slot < 8; slot++)
          () {
            final pad = pads[slot];
            final active =
                pad.action == PitchPadAction.semitone &&
                pad.semitones == activeSemitones;
            return PadButton(
              key: ValueKey('key-shift-pad-$slot${active ? '-active' : ''}'),
              disabled: disabled || pad.action == PitchPadAction.none,
              active: active,
              tooltip: _tooltip(pad),
              onPress: () => onPress(slot),
              fillChild: true,
              child: PadFace(
                action: 'SHIFT',
                // A latched, enabled pad fills with primary; muted ink on it
                // would fall to about 1.4:1 contrast. A disabled pad keeps the
                // muted caption — its fill is dark, not primary.
                actionColor: active && !disabled
                    ? theme.colors.primaryForeground
                    : null,
                label: Text(
                  pitchPadLabel(pad),
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }
}

String _tooltip(PitchPad pad) => switch (pad.action) {
  PitchPadAction.semitone => 'Key shift ${pitchPadLabel(pad)} semitones',
  PitchPadAction.keyReset => 'Reset key shift',
  PitchPadAction.semitoneUp => 'Key shift up one semitone',
  PitchPadAction.semitoneDown => 'Key shift down one semitone',
  PitchPadAction.keySync => 'Key sync',
  PitchPadAction.none => '',
};
