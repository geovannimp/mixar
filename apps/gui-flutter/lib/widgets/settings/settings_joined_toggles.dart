import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

@immutable
class SettingsToggleOption {
  const new({
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.semanticsLabel,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final String? semanticsLabel;
}

/// Joined pill of 2–4 independent toggles, matching the joined choice style:
/// selected parts use `primaryTint` fill with `primary` text.
class SettingsJoinedToggles extends StatelessWidget {
  const new({required this.options, super.key});

  final List<SettingsToggleOption> options;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final height = settingsControlHeight();
    final radius = theme.style.borderRadius.pill;
    return LayoutBuilder(
      builder: (context, constraints) {
        final flexible = constraints.hasBoundedWidth;
        return SizedBox(
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.secondary,
              border: Border.all(
                color: theme.colors.border,
                width: theme.style.borderWidth,
              ),
              borderRadius: radius,
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < options.length; i++) ...[
                    if (i > 0) const SizedBox(width: 0),
                    if (flexible)
                      Flexible(child: _ToggleCell(option: options[i]))
                    else
                      _ToggleCell(option: options[i]),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToggleCell extends StatelessWidget {
  const new({required this.option});

  final SettingsToggleOption option;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final radius = theme.style.borderRadius.pill;
    return MTappable(
      onPress: option.enabled ? () => option.onChanged(!option.value) : null,
      selected: option.value,
      semanticsLabel: option.semanticsLabel ?? option.label,
      builder: (context, state) {
        final fill = option.value
            ? theme.colors.primaryTint
            : state.hovered || state.pressed
            ? theme.hoverWash
            : const Color(0x00000000);
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: state.focused
                ? Border.all(color: theme.colors.primary, width: 2)
                : null,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: fill, borderRadius: radius),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(
                    color: option.value
                        ? theme.colors.primary
                        : option.enabled
                        ? theme.colors.mutedForeground
                        : theme.colors.mutedForeground.withValues(alpha: 0.6),
                    fontWeight: FontWeight.w600,
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
