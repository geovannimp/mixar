import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';

/// One grid of checkbox options: 3 columns, 2 under 560 inside one panel.
class SettingsCheckboxGrid extends StatelessWidget {
  const new({required this.options, super.key});

  final List<SettingsCheckboxGridOption> options;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < kSettingsRowWrapBreakpoint
            ? 2
            : 3;
        final rows = <Widget>[];
        for (var i = 0; i < options.length; i += columns) {
          final slice = options.sublist(
            i,
            (i + columns).clamp(0, options.length),
          );
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                for (final option in slice)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: SettingsCheckbox(
                        label: option.label,
                        value: option.value,
                        onChanged: option.onChanged,
                      ),
                    ),
                  ),
                for (var c = slice.length; c < columns; c++)
                  const Expanded(child: SizedBox.shrink()),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        );
      },
    );
  }
}

class SettingsCheckboxGridOption {
  const new({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
}
