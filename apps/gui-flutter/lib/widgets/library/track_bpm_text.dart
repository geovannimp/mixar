import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Tempo value in the numeric mono face.
class TrackBpmText extends StatelessWidget {
  const new({required this.bpm, this.style, super.key});

  final double bpm;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final text = bpm.toStringAsFixed(1);
    return Text(
      text,
      maxLines: 1,
      semanticsLabel: '$text BPM',
      style: (style ?? theme.typography.mono.md).copyWith(
        color: theme.colors.foreground,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}
