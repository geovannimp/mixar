import 'package:flutter/widgets.dart';

/// Height of the setup title bar on every window size.
const double kOnboardingTitleBarHeight = 48;

/// Width below which setup uses its stacked phone layout.
const double kOnboardingNarrowBreakpoint = 720;

/// Height below which setup uses its horizontal short-window layout.
const double kOnboardingShortBreakpoint = 560;

/// Which of the three setup layouts a window gets.
enum OnboardingLayoutMode { wide, narrow, short }

/// Picks the setup layout from the window size.
///
/// Width is checked before height: a short window narrower than 720 px stays
/// stacked (`narrow`), not `short`, so the short horizontal layout only applies
/// to windows at least 720 px wide and under 560 px tall.
///
/// Determined once at the page root and shared with every step, so shared
/// choice tiles and the shell agree on the same breakpoint.
OnboardingLayoutMode onboardingLayoutModeFor(Size size) {
  if (size.width < kOnboardingNarrowBreakpoint) {
    return OnboardingLayoutMode.narrow;
  }
  if (size.height < kOnboardingShortBreakpoint) {
    return OnboardingLayoutMode.short;
  }
  return OnboardingLayoutMode.wide;
}

/// Shares the setup layout mode with the step content below the page root.
class OnboardingLayoutScope extends InheritedWidget {
  const new({required this.mode, required super.child, super.key});

  final OnboardingLayoutMode mode;

  static OnboardingLayoutMode? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OnboardingLayoutScope>()?.mode;

  static OnboardingLayoutMode of(BuildContext context) =>
      maybeOf(context) ?? OnboardingLayoutMode.wide;

  @override
  bool updateShouldNotify(OnboardingLayoutScope oldWidget) =>
      oldWidget.mode != mode;
}

extension OnboardingLayoutContext on BuildContext {
  OnboardingLayoutMode get onboardingLayout => OnboardingLayoutScope.of(this);
}
