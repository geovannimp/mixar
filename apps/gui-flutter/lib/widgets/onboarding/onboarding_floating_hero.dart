import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_backdrop.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_layout.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The marketing-site hero shape: icons and words drifting around the stage.
///
/// Words and positions come from the approved Welcome frames: the desktop
/// cloud has fourteen items, the phone and short-window clouds eleven (no
/// Analyze/BPM/Cue). Positions are relative to the viewport; the drift is a
/// few pixels plus a slight rotation and stops completely with reduced motion.
class OnboardingFloatingHero extends StatefulWidget {
  const new({super.key});

  @override
  State<OnboardingFloatingHero> createState() => _OnboardingFloatingHeroState();
}

class _OnboardingFloatingHeroState extends State<OnboardingFloatingHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (onboardingMotionDisabled(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<_HeroItem> _items(AppLocalizations l10n, OnboardingLayoutMode mode) {
    if (mode == OnboardingLayoutMode.short) {
      // Compact geometry for a wide-but-short window (932 x 430 reference)
      // instead of squeezing the 1360 x 870 desktop cloud into it.
      return [
        _HeroItem(
          x: 24,
          y: 70,
          amp: 7,
          phase: 0,
          icon: LucideIcons.layers2,
          iconSize: 16,
          gap: 10,
          label: l10n.onboardingFloatDecks,
          size: 22,
          titleFont: true,
        ),
        _HeroItem(
          x: 220,
          y: 84,
          amp: 9,
          phase: 0.3,
          icon: LucideIcons.audioWaveform,
          iconSize: 14,
          gap: 7,
          label: l10n.onboardingFloatWaveform,
          size: 14,
        ),
        _HeroItem(
          x: 610,
          y: 72,
          amp: 6,
          phase: 0.62,
          icon: LucideIcons.gitBranch,
          iconSize: 13,
          gap: 10,
          label: l10n.onboardingFloatStems,
          size: 18,
          titleFont: true,
        ),
        _HeroItem(
          x: 820,
          y: 92,
          amp: 8,
          phase: 0.15,
          icon: LucideIcons.slidersHorizontal,
          iconSize: 14,
          gap: 7,
          label: l10n.onboardingFloatMixer,
          size: 14,
        ),
        _HeroItem(
          x: 80,
          y: 170,
          amp: 10,
          phase: 0.8,
          icon: LucideIcons.refreshCw,
          iconSize: 14,
          gap: 10,
          label: l10n.onboardingFloatSync,
          size: 19,
          titleFont: true,
        ),
        _HeroItem(
          x: 30,
          y: 250,
          amp: 11,
          phase: 0.66,
          icon: LucideIcons.music2,
          iconSize: 13,
          gap: 10,
          label: l10n.onboardingFloatKeys,
          size: 18,
          titleFont: true,
        ),
        _HeroItem(
          x: 140,
          y: 340,
          amp: 7,
          phase: 0.12,
          icon: LucideIcons.flag,
          iconSize: 14,
          gap: 7,
          label: l10n.onboardingFloatCues,
          size: 14,
        ),
        _HeroItem(
          x: 360,
          y: 130,
          amp: 8,
          phase: 0.05,
          icon: LucideIcons.repeat,
          iconSize: 12,
          gap: 10,
          label: l10n.onboardingFloatLoop,
          size: 16,
          titleFont: true,
        ),
        _HeroItem(
          x: 760,
          y: 190,
          amp: 7,
          phase: 0.5,
          icon: LucideIcons.disc3,
          iconSize: 14,
          gap: 7,
          label: l10n.onboardingFloatJog,
          size: 14,
        ),
        _HeroItem(
          x: 780,
          y: 330,
          amp: 5,
          phase: 0.22,
          icon: LucideIcons.music,
          iconSize: 14,
          gap: 7,
          label: l10n.onboardingFloatLibrary,
          size: 14,
        ),
        _HeroItem(
          x: 420,
          y: 360,
          amp: 6,
          phase: 0.72,
          icon: LucideIcons.zap,
          iconSize: 14,
          gap: 7,
          label: l10n.onboardingFloatFx,
          size: 14,
        ),
      ];
    }
    return mode == OnboardingLayoutMode.narrow
        ? [
            _HeroItem(
              x: 150,
              y: 625,
              amp: 7,
              phase: 0.12,
              icon: LucideIcons.flag,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatCues,
              size: 14,
            ),
            _HeroItem(
              x: 60,
              y: 550,
              amp: 11,
              phase: 0.66,
              icon: LucideIcons.music2,
              iconSize: 13,
              gap: 10,
              label: l10n.onboardingFloatKeys,
              size: 18,
              titleFont: true,
            ),
            _HeroItem(
              x: 290,
              y: 640,
              amp: 5,
              phase: 0.22,
              icon: LucideIcons.music,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatLibrary,
              size: 14,
            ),
            _HeroItem(
              x: 40,
              y: 640,
              amp: 6,
              phase: 0.72,
              icon: LucideIcons.zap,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatFx,
              size: 14,
            ),
            _HeroItem(
              x: 230,
              y: 560,
              amp: 8,
              phase: 0.05,
              icon: LucideIcons.repeat,
              iconSize: 12,
              gap: 10,
              label: l10n.onboardingFloatLoop,
              size: 16,
              titleFont: true,
            ),
            _HeroItem(
              x: 110,
              y: 235,
              amp: 10,
              phase: 0.8,
              icon: LucideIcons.refreshCw,
              iconSize: 14,
              gap: 10,
              label: l10n.onboardingFloatSync,
              size: 19,
              titleFont: true,
            ),
            _HeroItem(
              x: 300,
              y: 230,
              amp: 7,
              phase: 0.5,
              icon: LucideIcons.disc3,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatJog,
              size: 14,
            ),
            _HeroItem(
              x: 60,
              y: 190,
              amp: 8,
              phase: 0.15,
              icon: LucideIcons.slidersHorizontal,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatMixer,
              size: 14,
            ),
            _HeroItem(
              x: 210,
              y: 165,
              amp: 6,
              phase: 0.62,
              icon: LucideIcons.gitBranch,
              iconSize: 13,
              gap: 10,
              label: l10n.onboardingFloatStems,
              size: 18,
              titleFont: true,
            ),
            _HeroItem(
              x: 250,
              y: 90,
              amp: 9,
              phase: 0.3,
              icon: LucideIcons.audioWaveform,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatWaveform,
              size: 14,
            ),
            _HeroItem(
              x: 40,
              y: 110,
              amp: 7,
              phase: 0,
              icon: LucideIcons.layers2,
              iconSize: 16,
              gap: 10,
              label: l10n.onboardingFloatDecks,
              size: 22,
              titleFont: true,
            ),
          ]
        : [
            _HeroItem(
              x: 330,
              y: 640,
              amp: 9,
              phase: 0.52,
              icon: LucideIcons.activity,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatAnalyze,
              size: 14,
            ),
            _HeroItem(
              x: 1190,
              y: 500,
              amp: 7,
              phase: 0.12,
              icon: LucideIcons.flag,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatCues,
              size: 14,
            ),
            _HeroItem(
              x: 1060,
              y: 400,
              amp: 11,
              phase: 0.66,
              icon: LucideIcons.music2,
              iconSize: 16,
              gap: 10,
              label: l10n.onboardingFloatKeys,
              size: 22,
              titleFont: true,
            ),
            _HeroItem(
              x: 1080,
              y: 240,
              amp: 8,
              phase: 0.36,
              icon: LucideIcons.gauge,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatBpm,
              size: 14,
            ),
            _HeroItem(
              x: 1160,
              y: 680,
              amp: 5,
              phase: 0.22,
              icon: LucideIcons.music,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatLibrary,
              size: 14,
            ),
            _HeroItem(
              x: 560,
              y: 690,
              amp: 6,
              phase: 0.72,
              icon: LucideIcons.zap,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatFx,
              size: 14,
            ),
            _HeroItem(
              x: 930,
              y: 610,
              amp: 8,
              phase: 0.05,
              icon: LucideIcons.repeat,
              iconSize: 14,
              gap: 10,
              label: l10n.onboardingFloatLoop,
              size: 20,
              titleFont: true,
            ),
            _HeroItem(
              x: 110,
              y: 620,
              amp: 6,
              phase: 0.42,
              icon: LucideIcons.headphones,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatCue,
              size: 14,
            ),
            _HeroItem(
              x: 190,
              y: 480,
              amp: 10,
              phase: 0.8,
              icon: LucideIcons.refreshCw,
              iconSize: 17,
              gap: 10,
              label: l10n.onboardingFloatSync,
              size: 24,
              titleFont: true,
            ),
            _HeroItem(
              x: 1240,
              y: 280,
              amp: 7,
              phase: 0.5,
              icon: LucideIcons.disc3,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatJog,
              size: 14,
            ),
            _HeroItem(
              x: 110,
              y: 330,
              amp: 8,
              phase: 0.15,
              icon: LucideIcons.slidersHorizontal,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatMixer,
              size: 14,
            ),
            _HeroItem(
              x: 300,
              y: 270,
              amp: 6,
              phase: 0.62,
              icon: LucideIcons.gitBranch,
              iconSize: 16,
              gap: 10,
              label: l10n.onboardingFloatStems,
              size: 22,
              titleFont: true,
            ),
            _HeroItem(
              x: 420,
              y: 130,
              amp: 9,
              phase: 0.3,
              icon: LucideIcons.audioWaveform,
              iconSize: 14,
              gap: 7,
              label: l10n.onboardingFloatWaveform,
              size: 14,
            ),
            _HeroItem(
              x: 120,
              y: 170,
              amp: 7,
              phase: 0,
              icon: LucideIcons.layers2,
              iconSize: 20,
              gap: 10,
              label: l10n.onboardingFloatDecks,
              size: 28,
              titleFont: true,
            ),
          ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final mode = OnboardingLayoutScope.of(context);
    final still = onboardingMotionDisabled(context);
    final items = _items(l10n, mode);
    final referenceWidth = switch (mode) {
      OnboardingLayoutMode.narrow => 390.0,
      OnboardingLayoutMode.short => 932.0,
      OnboardingLayoutMode.wide => 1360.0,
    };
    final referenceHeight = switch (mode) {
      OnboardingLayoutMode.narrow => 844.0,
      OnboardingLayoutMode.short => 430.0,
      OnboardingLayoutMode.wide => 870.0,
    };
    final viewport = MediaQuery.sizeOf(context);

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (animationContext, _) {
            final t = still ? 0.0 : _controller.value * math.pi * 2;
            return LayoutBuilder(
              builder: (layoutContext, constraints) {
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final item in items)
                      Positioned(
                        left: item.x / referenceWidth * viewport.width,
                        top:
                            item.y / referenceHeight * viewport.height -
                            kOnboardingTitleBarHeight,
                        child: Transform.translate(
                          offset: still
                              ? Offset.zero
                              : Offset(
                                  0,
                                  math.sin(t + item.phase * math.pi * 2) *
                                      item.amp,
                                ),
                          child: Transform.rotate(
                            angle: still
                                ? 0
                                : math.sin(t * 0.5 + item.phase) * 0.015,
                            child: _HeroItemView(item: item),
                          ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _HeroItem {
  const new({
    required this.x,
    required this.y,
    required this.amp,
    required this.phase,
    required this.icon,
    required this.iconSize,
    required this.gap,
    required this.label,
    required this.size,
    this.titleFont = false,
  });

  /// Position in the design reference frame, relative to the full viewport.
  final double x;
  final double y;

  /// Drift amplitude in pixels and phase offset.
  final double amp;
  final double phase;
  final IconData icon;
  final double iconSize;
  final double gap;
  final String label;
  final double size;
  final bool titleFont;
}

/// Icon and word: icon in the accent, word in the foreground ink.
class _HeroItemView extends StatelessWidget {
  const new({required this.item});

  final _HeroItem item;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: item.gap,
      children: [
        Icon(item.icon, size: item.iconSize, color: colors.primary),
        Text(
          item.label,
          style: item.titleFont
              ? theme.typography.display.xl3.copyWith(
                  fontSize: item.size,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  color: colors.foreground,
                )
              : theme.typography.body.sm.copyWith(
                  fontSize: 14,
                  height: 1,
                  fontWeight: FontWeight.w400,
                  color: colors.foreground,
                ),
        ),
      ],
    );
  }
}
