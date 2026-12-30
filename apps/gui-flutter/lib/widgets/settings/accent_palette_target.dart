import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart' show HintTrigger;

/// The accent palettes offered wherever an accent is chosen.
const accentPaletteOptions = <AccentPaletteSetting>[
  AccentPaletteSetting.teal,
  AccentPaletteSetting.blue,
  AccentPaletteSetting.violet,
  AccentPaletteSetting.orange,
  AccentPaletteSetting.pink,
];

/// A round accent target shared by Settings and the first-run wizard.
///
/// Callers choose the hit target and dot sizes; the selected/focus rings,
/// hover wash, tooltip, semantics and localized label treatment are shared.
class AccentPaletteTarget extends StatelessWidget {
  const new({
    required this.palette,
    required this.label,
    required this.size,
    required this.dotSize,
    required this.selected,
    required this.onPress,
    super.key,
  });

  final AccentPaletteSetting palette;
  final String label;
  final double size;
  final double dotSize;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = accentPaletteFromSettings(palette).scale.s500;
    return SizedBox(
      width: size,
      height: size,
      child: AppTooltip(
        tip: label,
        excludeFromSemantics: true,
        triggers: const {HintTrigger.hover, HintTrigger.focus},
        child: MTappable(
          onPress: onPress,
          selected: selected,
          semanticsLabel: label,
          builder: (context, state) {
            final ringColor = selected
                ? theme.colors.foreground
                : state.focused
                ? theme.colors.primary
                : null;
            return DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state.hovered || state.pressed
                    ? theme.hoverWash
                    : const Color(0x00000000),
                border: ringColor == null
                    ? null
                    : Border.all(color: ringColor, width: 2),
              ),
              child: Center(
                child: SizedBox.square(
                  dimension: dotSize,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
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
