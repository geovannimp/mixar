import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';

/// One grid of checkbox options: 3 columns, 2 under 560 inside one panel.
class SettingsCheckboxGrid extends StatelessWidget {
  const new({required this.options, super.key, this.columns});

  final List<SettingsCheckboxGridOption> options;

  /// Explicit column count from the panel's outer layout width.
  final int? columns;

  @override
  Widget build(BuildContext context) {
    Widget buildGrid(int columns) {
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
    }

    final explicit = columns;
    if (explicit != null) {
      return buildGrid(explicit);
    }
    return LayoutBuilder(
      builder: (context, constraints) =>
          buildGrid(constraints.maxWidth < kSettingsRowWrapBreakpoint ? 2 : 3),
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
