import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// A tip: accent icon, title and muted body — no card chrome and not
/// tappable.
///
/// Wide windows stack the three tips as centred columns ([column]); narrow and
/// short windows read them as rows with the icon on the left.
class OnboardingTipRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.column = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Desktop column layout: 300 wide, centred icon over centred text.
  final bool column;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final iconWidget = ExcludeSemantics(
      child: Icon(icon, size: 24, color: colors.primary),
    );
    final texts = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: column
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          title,
          textAlign: column ? TextAlign.center : TextAlign.start,
          style: theme.typography.body.md.copyWith(
            color: colors.foreground,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
        Text(
          subtitle,
          textAlign: column ? TextAlign.center : TextAlign.start,
          style: theme.typography.body.sm.copyWith(
            color: colors.mutedForeground,
            height: 1.5,
          ),
        ),
      ],
    );

    if (column) {
      return SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            iconWidget,
            SizedBox(width: double.infinity, child: texts),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        iconWidget,
        Expanded(child: texts),
      ],
    );
  }
}
