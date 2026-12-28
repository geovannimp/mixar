import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_backdrop.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Setup progress as dots only: one dot per step, the current one stretched.
///
/// Dots are not buttons — Back is how a person returns to a step — and the
/// wrapper announces the position for screen readers.
class OnboardingProgressDots extends StatelessWidget {
  const new({required this.step, required this.total, super.key});

  /// Zero-based current step.
  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final l10n = AppLocalizations.of(context)!;
    final lineStrong = colors.brightness == Brightness.dark
        ? MixarZinc.s700
        : MixarBone.s300;
    final duration = onboardingMotionDisabled(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);

    return Semantics(
      container: true,
      label: l10n.onboardingStepProgress(step + 1, total),
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            for (var i = 0; i < total; i++)
              AnimatedContainer(
                key: ValueKey('onboarding-progress-dot-$i'),
                duration: duration,
                curve: Curves.easeOutCubic,
                width: i == step ? 32 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i <= step ? colors.primary : lineStrong,
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
