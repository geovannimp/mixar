import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Space above a Settings section or results title, below the title bar.
const double kSettingsHeadingTopInset = 28;

/// Scrolling section title: 24 bold Space Grotesk above a 14 muted description.
class SettingsSectionHeading extends StatelessWidget {
  const new({
    required this.title,
    this.description,
    this.action,
    this.fontSize = 24,
    super.key,
  });

  final String title;
  final String? description;

  /// Optional action (the Save button before the floating bar) beside the title.
  final Widget? action;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final titleStyle = theme.typography.display.md.copyWith(
      color: theme.colors.foreground,
      fontSize: fontSize,
      height: 28 / 24,
      fontWeight: FontWeight.w700,
    );
    final descriptionStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
    );
    final description = this.description;
    final action = this.action;
    final titleWidget = Text(title, style: titleStyle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (action == null)
          titleWidget
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: titleWidget),
              const SizedBox(width: 12),
              action,
            ],
          ),
        if (description != null && description.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(description, style: descriptionStyle),
        ],
      ],
    );
  }
}
