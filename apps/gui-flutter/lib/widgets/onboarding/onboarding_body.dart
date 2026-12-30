import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_layout.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One setup step, centred in the area between the title bar and the footer.
///
/// Every step shares this scaffold: a centred headline and one line of text,
/// then the step's own content and an optional closing note. On short content
/// the block sits in the vertical middle; when it is taller than the window it
/// scrolls while the fixed title bar and footer stay put.
class OnboardingBody extends StatelessWidget {
  const new({
    required this.title,
    required this.description,
    this.child,
    this.emphasis = false,
    this.footnote,
    super.key,
  });

  final String title;
  final String description;

  /// Step-specific content between the headline and [footnote]. Omit it on
  /// steps that only have copy (Welcome), so no phantom gap shifts the block.
  final Widget? child;

  /// Renders the title at the Welcome size (64 desktop / 36 narrow).
  final bool emphasis;

  /// Centred note below the step content.
  final Widget? footnote;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final mode = OnboardingLayoutScope.of(context);
    final narrow = mode == OnboardingLayoutMode.narrow;
    final titleSize = emphasis
        ? (narrow ? 36.0 : 64.0)
        : (mode == OnboardingLayoutMode.wide ? 44.0 : 28.0);
    final gap = switch (mode) {
      OnboardingLayoutMode.wide => 40.0,
      OnboardingLayoutMode.narrow => 28.0,
      OnboardingLayoutMode.short => 16.0,
    };
    final horizontal = mode == OnboardingLayoutMode.wide ? 80.0 : 24.0;
    final vertical = mode == OnboardingLayoutMode.short ? 16.0 : 24.0;

    final headline = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.typography.display.xl5.copyWith(
              fontSize: titleSize,
              fontWeight: FontWeight.w700,
              height: 1.1,
              color: theme.colors.foreground,
            ),
          ),
          Text(
            description,
            textAlign: TextAlign.center,
            style: theme.typography.body.md.copyWith(
              color: theme.colors.mutedForeground,
              height: 1.6,
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxHeight - vertical * 2;
        final minHeight = available > 0 ? available : 0.0;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal,
            vertical: vertical,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: gap,
                  children: [
                    headline,
                    if (child case final content?) content,
                    if (footnote case final note?) Center(child: note),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
