import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Centered rows of wide choice cards that shrink equally to fit the window.
///
/// Cards in one row share the same width, never grow past [maxCardWidth], and
/// shrink together when the available width is smaller than the full row.
/// [maxPerRow] caps how many cards share a row; extra cards wrap onto further
/// centered rows. Narrow and short setup layouts keep their row tiles instead.
class OnboardingChoiceCardRow extends StatelessWidget {
  const new({
    required this.children,
    required this.maxCardWidth,
    this.maxPerRow = 3,
    this.gap = 24,
    this.rowSpacing = 24,
    super.key,
  }) : assert(maxPerRow > 0, 'maxPerRow must be positive');

  final List<Widget> children;
  final double maxCardWidth;
  final int maxPerRow;
  final double gap;
  final double rowSpacing;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) {
      return const SizedBox.shrink();
    }
    final rows = <List<Widget>>[
      for (var start = 0; start < children.length; start += maxPerRow)
        children.sublist(start, math.min(start + maxPerRow, children.length)),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: rowSpacing,
      children: [
        for (final row in rows)
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxCardWidth * row.length + gap * (row.length - 1),
              ),
              child: Row(
                spacing: gap,
                children: [for (final child in row) Expanded(child: child)],
              ),
            ),
          ),
      ],
    );
  }
}
