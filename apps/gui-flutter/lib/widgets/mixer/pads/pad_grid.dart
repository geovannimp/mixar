import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:silky_scroll/silky_scroll.dart';

/// Shared spacing for the pad grid, its cells, and the panel header.
const kPadSpacing = 8.0;
const _kPadMinRow = 24.0;
const _kPadMinWidth = 24.0;

/// Grid-wide pad face inset, so a one-pixel column or row difference cannot
/// switch neighbouring pads to a different padding tier.
class PadFaceSpacing extends InheritedWidget {
  const new({required this.padding, required super.child, super.key});

  final double padding;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PadFaceSpacing>()?.padding;

  @override
  bool updateShouldNotify(PadFaceSpacing oldWidget) =>
      padding != oldWidget.padding;
}

/// Column widths and the three inter-column gaps, in whole device pixels.
///
/// Roomy panes keep the full gap. Once four 24 px columns no longer fit, the
/// horizontal gap shrinks first; pads only go below 24 px when the pane cannot
/// hold them at all. Leftover device pixels widen pads, never the gaps, so
/// every gap stays [kPadSpacing] and every pad edge lands on a whole pixel.
({List<int> widths, List<int> gaps}) _padColumns(int availableDp, double dpr) {
  final gap = math.min(
    (kPadSpacing * dpr).round(),
    math.max(0, (availableDp - 4 * (_kPadMinWidth * dpr).ceil()) ~/ 3),
  );
  final usable = math.max(0, availableDp - 3 * gap);
  final width = usable ~/ 4;
  final remainder = usable - 4 * width;
  final widths = [for (var i = 0; i < 4; i++) width + (i < remainder ? 1 : 0)];
  return (widths: widths, gaps: List<int>.filled(3, gap));
}

/// 4-column, 8-pad grid shell (Tauri `PadGridContainer`).
///
/// Pads expand to fill the pane: four columns take its width and two rows its
/// height, with an 8 px gap between cells and the same inset on every edge.
/// Short panes keep 24 px rows and scroll.
class PadGrid extends StatefulWidget {
  new({required this.children, required this.inset, super.key}) {
    if (children.length != 8) {
      throw ArgumentError.value(
        children.length,
        'children.length',
        'PadGrid expects exactly 8 children',
      );
    }
  }

  final List<Widget> children;

  /// Space reserved on every side of the grid for the pane chrome. The deck
  /// aligns it with the mode header's inset; previews and tests pass 0 to stay
  /// flush.
  final double inset;

  @override
  State<PadGrid> createState() => _PadGridState();
}

class _PadGridState extends State<PadGrid> {
  final _controller = ScrollController();

  /// Lets a thumb drag stop an in-flight wheel glide.
  final _silkyKey = GlobalKey();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, pane) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Too narrow for a single device pixel: nothing to paint, and a
        // scrollbar with no scrollable child would assert in debug.
        if (pane.maxWidth * dpr < 1) {
          return const SizedBox.shrink();
        }
        final insetDp = (widget.inset * dpr).round();
        final availableWidthDp = math.max(
          0,
          (pane.maxWidth * dpr).floor() - 2 * insetDp,
        );
        final columns = _padColumns(availableWidthDp, dpr);
        // Rows fill the space between the top and bottom insets, but never
        // crush below 24 px: the remainder scrolls instead.
        final rowGapDp = (kPadSpacing * dpr).round();
        final minRowDp = (_kPadMinRow * dpr).ceil();
        final availableHeightDp = math.max(
          0,
          (pane.maxHeight * dpr).floor() - 2 * insetDp,
        );
        final usableHeightDp = math.max(0, availableHeightDp - rowGapDp);
        final roomyRowDp = usableHeightDp ~/ 2;
        final rowFits = roomyRowDp >= minRowDp;
        final rowHeightDp = rowFits ? roomyRowDp : minRowDp;
        // A roomy grid gives any leftover pixel to the first row, keeping the
        // row gap at kPadSpacing and both rows filling the pane exactly.
        final rowRemainder = rowFits ? usableHeightDp - 2 * roomyRowDp : 0;
        final topRowDp = rowHeightDp + rowRemainder;
        final contentHeight = (topRowDp + rowHeightDp + rowGapDp) / dpr;
        final widths = [for (final width in columns.widths) width / dpr];
        final padHeight = rowHeightDp / dpr;
        final gaps = [for (final gap in columns.gaps) gap / dpr];
        final shortestPad = math.min(
          widths.reduce(math.min),
          math.min(topRowDp, rowHeightDp) / dpr,
        );
        final facePadding = shortestPad < 16
            ? 0.0
            : shortestPad < 40
            ? 3.0
            : kPadSpacing;
        // Pads fire on pointer-down, so only wheel/thumb scrolling is safe.
        return SilkyGlideHandoff(
          scrollKey: _silkyKey,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(dragDevices: const {}),
            child: RawScrollbar(
              controller: _controller,
              thumbVisibility: true,
              interactive: true,
              child: SilkySingleChildScrollView(
                key: _silkyKey,
                controller: _controller,
                physics: mixarScrollPhysics(context),
                decayLogFactor: kMixarSilkyDecayLogFactor,
                blockWebOverscrollBehaviorX:
                    kMixarSilkyBlockWebOverscrollBehaviorX,
                child: Padding(
                  padding: EdgeInsets.all(insetDp / dpr),
                  child: PadFaceSpacing(
                    padding: facePadding,
                    child: SizedBox(
                      height: contentHeight,
                      child: Column(
                        children: [
                          _padRow(
                            widget.children.sublist(0, 4),
                            widths,
                            topRowDp / dpr,
                            gaps,
                          ),
                          SizedBox(height: rowGapDp / dpr),
                          _padRow(
                            widget.children.sublist(4),
                            widths,
                            padHeight,
                            gaps,
                          ),
                        ],
                      ),
                    ),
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

Widget _padRow(
  List<Widget> pads,
  List<double> widths,
  double height,
  List<double> gaps,
) {
  return SizedBox(
    height: height,
    child: Row(
      children: [
        for (var i = 0; i < pads.length; i++) ...[
          if (i > 0) SizedBox(width: gaps[i - 1]),
          SizedBox(width: widths[i], height: height, child: pads[i]),
        ],
      ],
    ),
  );
}
