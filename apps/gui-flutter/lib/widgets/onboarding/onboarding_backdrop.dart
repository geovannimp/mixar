import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_layout.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Whether [context] asks for motion-free UI (OS "reduce motion").
bool onboardingMotionDisabled(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Full-window atmosphere behind the setup steps: the page background with a
/// single soft glow derived from the current accent palette.
///
/// Static by design: setup moves only where the spec calls for it (the welcome
/// words and the progress dots), so the backdrop has no ticker of its own.
class OnboardingBackdrop extends StatelessWidget {
  const new({required this.accentPalette, super.key});

  final MixarAccentPalette accentPalette;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final mode = OnboardingLayoutScope.of(context);
    final scale = accentPalette.scale;
    final glow = theme.colors.brightness == Brightness.dark
        ? scale.s800
        : scale.s200;
    final spec = _glowSpecFor(mode);

    return ClipRect(
      child: ColoredBox(
        color: theme.colors.background,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final scaleX = width / spec.referenceWidth;
            final diameter = spec.diameter * scaleX;
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: spec.left * scaleX,
                  top: spec.top * scaleX,
                  width: diameter,
                  height: diameter,
                  child: Opacity(
                    opacity: 0.6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [glow, glow.withValues(alpha: 0)],
                          stops: const [0, 1],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Glow geometry from the design reference frames for one layout mode.
class _GlowSpec {
  const new({
    required this.referenceWidth,
    required this.left,
    required this.top,
    required this.diameter,
  });

  final double referenceWidth;
  final double left;
  final double top;
  final double diameter;
}

_GlowSpec _glowSpecFor(OnboardingLayoutMode mode) => switch (mode) {
  // 5.1 wide (1360x870): 1400 circle at (-20, -560).
  OnboardingLayoutMode.wide => const _GlowSpec(
    referenceWidth: 1360,
    left: -20,
    top: -560,
    diameter: 1400,
  ),
  // 5.8 phone (390x844): 800 circle at (-205, -380).
  OnboardingLayoutMode.narrow => const _GlowSpec(
    referenceWidth: 390,
    left: -205,
    top: -380,
    diameter: 800,
  ),
  // 5.15 short (932x430): 970 circle at (-20, -560).
  OnboardingLayoutMode.short => const _GlowSpec(
    referenceWidth: 932,
    left: -20,
    top: -560,
    diameter: 970,
  ),
};
