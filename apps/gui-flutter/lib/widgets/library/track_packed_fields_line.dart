import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const _packedIconSize = 14.0;
const _packedIconGap = 6.0;

/// One item in a packed second line: plain text, or an optional leading icon
/// with a tooltip and accessible label.
class TrackPackedFieldItem {
  const new(
    this.text, {
    this.icon,
    this.tooltip,
    this.semanticsLabel,
    this.semanticsValue,
  });

  final String text;
  final IconData? icon;
  final String? tooltip;
  final String? semanticsLabel;
  final String? semanticsValue;
}

/// Energy value shown on a packed second line as a flame icon and the number.
TrackPackedFieldItem energyPackedFieldItem(int energy) => TrackPackedFieldItem(
  '$energy',
  icon: LucideIcons.flame,
  tooltip: 'Energy',
  semanticsLabel: 'Energy',
  semanticsValue: '$energy out of 10',
);

/// One line of items, dropping whole items that do not fit, in order.
class TrackPackedFieldsLine extends StatelessWidget {
  const new({required this.items, required this.style, super.key});

  final List<TrackPackedFieldItem> items;
  final TextStyle style;

  static const separator = ' · ';

  @override
  Widget build(BuildContext context) {
    final iconColor = style.color ?? context.theme.colors.mutedForeground;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        final separatorWidth = measureTextWidth(context, separator, style);
        final kept = <TrackPackedFieldItem>[];
        var used = 0.0;
        for (final item in items) {
          final iconExtent = item.icon == null
              ? 0.0
              : _packedIconSize + _packedIconGap;
          final itemWidth =
              iconExtent + measureTextWidth(context, item.text, style);
          final cost = kept.isEmpty ? itemWidth : separatorWidth + itemWidth;
          if (used + cost > available) {
            continue;
          }
          used += cost;
          kept.add(item);
        }
        if (kept.isEmpty) {
          return const SizedBox.shrink();
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < kept.length; i++) ...[
              if (i > 0) Text(separator, maxLines: 1, style: style),
              _PackedFieldItem(
                item: kept[i],
                style: style,
                iconColor: iconColor,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PackedFieldItem extends StatelessWidget {
  const new({required this.item, required this.style, required this.iconColor});

  final TrackPackedFieldItem item;
  final TextStyle style;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.icon != null) ...[
          Icon(item.icon, size: _packedIconSize, color: iconColor),
          const SizedBox(width: _packedIconGap),
        ],
        Text(item.text, maxLines: 1, style: style),
      ],
    );
    Widget result = content;
    if (item.tooltip != null) {
      result = AppTooltip(
        tip: item.tooltip!,
        excludeFromSemantics: true,
        child: result,
      );
    }
    if (item.semanticsLabel != null) {
      result = Semantics(
        label: item.semanticsLabel,
        value: item.semanticsValue,
        excludeSemantics: true,
        child: result,
      );
    }
    return result;
  }
}
