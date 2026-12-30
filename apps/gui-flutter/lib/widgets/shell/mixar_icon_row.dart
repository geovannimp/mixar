import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Colour family of the icon in a [MixarIconRow].
enum MixarIconRowTone { muted, warning, destructive }

/// Icon row used for outcomes, warnings and errors.
///
/// The 18px icon sits in a 24px slot, 12 from the text. Without a heading it
/// centres on the first line of text; with a heading it centres on the heading
/// and text together.
class MixarIconRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.text,
    this.heading,
    this.tone = MixarIconRowTone.muted,
    super.key,
  });

  final IconData icon;
  final String text;
  final String? heading;
  final MixarIconRowTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final iconColor = switch (tone) {
      MixarIconRowTone.muted => colors.mutedForeground,
      MixarIconRowTone.warning => colors.cueOn,
      MixarIconRowTone.destructive => colors.destructive,
    };
    final bodyStyle = theme.typography.body.sm.copyWith(
      color: colors.foreground,
      height: 1.4,
    );
    final headingStyle = theme.typography.body.xs.copyWith(
      color: colors.mutedForeground,
      fontWeight: FontWeight.w600,
      height: 1.3,
    );
    final bodyFontSize = bodyStyle.fontSize ?? 14;
    final firstLineHeight =
        MediaQuery.textScalerOf(context).scale(bodyFontSize) *
        (bodyStyle.height ?? 1.4);
    final hasHeading = heading != null;
    final iconWidget = ExcludeSemantics(
      child: Icon(icon, size: 18, color: iconColor),
    );
    final textColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (heading case final heading?) Text(heading, style: headingStyle),
        Text(text, style: bodyStyle),
      ],
    );

    if (hasHeading) {
      return Row(
        spacing: 12,
        children: [
          SizedBox(width: 24, height: 24, child: Center(child: iconWidget)),
          Expanded(child: textColumn),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        SizedBox(
          width: 24,
          height: firstLineHeight,
          child: Center(child: iconWidget),
        ),
        Expanded(child: textColumn),
      ],
    );
  }
}
