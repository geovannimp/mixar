import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_choice_list.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

export 'package:gui_flutter/widgets/shell/mixar_choice_list.dart'
    show MixarChoice;

/// Row of equal choice tiles with an icon, a label and a check mark on the
/// chosen one.
class MixarChoiceTiles<T> extends StatelessWidget {
  const new({
    required this.value,
    required this.choices,
    required this.onChanged,
    super.key,
  });

  final T value;
  final List<MixarChoice<T>> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (final choice in choices)
            Expanded(
              child: _MixarChoiceTile<T>(
                choice: choice,
                selected: choice.value == value,
                onTap: () {
                  if (choice.value != value) {
                    onChanged(choice.value);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _MixarChoiceTile<T> extends StatelessWidget {
  const new({
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final MixarChoice<T> choice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final radius = theme.style.borderRadius.dialog;
    final labelColor = selected ? colors.primary : colors.foreground;
    final iconColor = selected ? colors.primary : colors.mutedForeground;

    return MTappable(
      onPress: onTap,
      selected: selected,
      semanticsLabel: choice.label,
      builder: (context, state) {
        final borderColor = selected || state.focused
            ? colors.primary
            : colors.border;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? colors.primaryTint : colors.background,
            borderRadius: radius,
            border: Border.all(
              color: borderColor,
              width: theme.style.borderWidth,
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 84),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 12,
                  ),
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 6,
                      children: [
                        if (choice.icon case final icon?)
                          Icon(icon, size: 20, color: iconColor),
                        Text(
                          choice.label,
                          textAlign: TextAlign.center,
                          style: theme.typography.body.sm.copyWith(
                            color: labelColor,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (selected)
                  PositionedDirectional(
                    top: 8,
                    end: 8,
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: Center(
                        child: Icon(
                          LucideIcons.check,
                          size: 14,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
