import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

const double kHeaderPanelWidth = 360;
const double kHeaderPanelTopGap = 6;
const double kHeaderPanelEdgeMargin = 8;

/// Width of the Beat FX / Levels panels after staying inside the window.
double headerPanelWidthFor(double windowWidth) => math.min<double>(
  kHeaderPanelWidth,
  math.max<double>(0, windowWidth - kHeaderPanelEdgeMargin * 2),
);

/// Shared surface for the two top-bar panels: card fill, 12 radius, 1 px
/// border, and a scroll viewport when the window leaves less room below the
/// bar than the content needs.
class HeaderPanelSurface extends StatelessWidget {
  const new({required this.maxHeight, required this.child, super.key});

  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final radius = theme.style.borderRadius.dialog;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.max<double>(0, maxHeight)),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: ColoredBox(
            color: theme.colors.card,
            child: SingleChildScrollView(primary: false, child: child),
          ),
        ),
      ),
    );
  }
}
