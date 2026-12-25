import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Which part of a divider's edge carries its 1px border.
enum MixerDividerEdge {
  /// A continuous line across the whole strip.
  full,

  /// Border only over the two deck columns; the mixer column keeps the strip
  /// and the mixer reading as one surface.
  decksOnly,
}

/// A 5px divider strip between areas: `border`, `secondary`, `border`, with an
/// optional centre gap where the strip meets the mixer column.
class MixerDividerStrip extends StatelessWidget {
  const new({
    this.top = MixerDividerEdge.full,
    this.bottom = MixerDividerEdge.full,
    this.centerWidth = 0,
    this.keyPrefix,
    super.key,
  });

  final MixerDividerEdge top;
  final MixerDividerEdge bottom;

  /// Width of the mixer centre column omitted from a [MixerDividerEdge.decksOnly]
  /// edge; zero keeps that edge full width.
  final double centerWidth;

  /// Prefix for the internal line keys, so tests can find each line.
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final line = theme.style.borderWidth;
    final border = theme.colors.border;
    final prefix = keyPrefix;
    return SizedBox(
      height: MixerPaneMetrics.dividerStrip,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final sideWidth = math.max(0.0, (width - centerWidth) / 2);
          final rightLeft = sideWidth + centerWidth;
          final rightWidth = math.max(0.0, width - rightLeft);

          Widget fullLine(String name, {required bool atTop}) => Positioned(
            left: 0,
            right: 0,
            top: atTop ? 0 : null,
            bottom: atTop ? null : 0,
            height: line,
            child: ColoredBox(
              key: prefix == null ? null : ValueKey('$prefix-$name'),
              color: border,
            ),
          );

          List<Widget> edgeLines(
            MixerDividerEdge edge,
            String name, {
            required bool atTop,
          }) {
            if (edge == MixerDividerEdge.full || centerWidth <= 0) {
              return [fullLine(name, atTop: atTop)];
            }
            return [
              Positioned(
                left: 0,
                width: sideWidth,
                top: atTop ? 0 : null,
                bottom: atTop ? null : 0,
                height: line,
                child: ColoredBox(
                  key: prefix == null ? null : ValueKey('$prefix-$name-left'),
                  color: border,
                ),
              ),
              Positioned(
                left: rightLeft,
                width: rightWidth,
                top: atTop ? 0 : null,
                bottom: atTop ? null : 0,
                height: line,
                child: ColoredBox(
                  key: prefix == null ? null : ValueKey('$prefix-$name-right'),
                  color: border,
                ),
              ),
            ];
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: ColoredBox(color: theme.colors.secondary)),
              ...edgeLines(top, 'line-top', atTop: true),
              ...edgeLines(bottom, 'line-bottom', atTop: false),
            ],
          );
        },
      ),
    );
  }
}
