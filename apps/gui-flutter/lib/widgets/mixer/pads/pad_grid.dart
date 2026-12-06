import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:silky_scroll/silky_scroll.dart';

const _kPadGap = 8.0;
const _kPadMinRow = 24.0;
const _kPadMinWidth = 24.0;

/// Column width and the three inter-column gaps, in whole device pixels.
///
/// Roomy panes keep the full gap. Once four 24 px columns no longer fit, the
/// horizontal gap shrinks first; pads only go below 24 px when the pane cannot
/// hold them at all. Any leftover device pixel is spread into the gaps so every
/// pad edge lands on a whole pixel.
({int width, List<int> gaps}) _padColumns(int availableDp, double dpr) {
  final gap = math.min(
    (_kPadGap * dpr).round(),
    math.max(0, (availableDp - 4 * (_kPadMinWidth * dpr).ceil()) ~/ 3),
  );
  final width = math.max(0, (availableDp - 3 * gap) ~/ 4);
  final gaps = List<int>.filled(3, gap);
  final remainder = availableDp - (4 * width + 3 * gap);
  for (var i = 0; i < remainder; i++) {
    gaps[i] += 1;
  }
  return (width: width, gaps: gaps);
}

/// 4-column, 8-pad grid shell (Tauri `PadGridContainer`).
///
/// Pads expand to fill the pane: four columns take its width and two rows its
/// height, with an 8 px gap only between cells. The sides and bottom keep the
/// panel inset while the top stays flush. Short panes keep 24 px rows and
/// scroll.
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

  /// Space reserved on the sides and below the grid for the pane chrome. The
  /// deck aligns it with the mode header's inset; previews and tests pass 0 to
  /// stay flush.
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
        // Rows fill the space above the bottom inset, but never crush below
        // 24 px: the remainder scrolls instead.
        final rowGapDp = (_kPadGap * dpr).round();
        final minRowDp = (_kPadMinRow * dpr).ceil();
        final availableHeightDp = math.max(
          0,
          (pane.maxHeight * dpr).floor() - insetDp,
        );
        final roomyRowDp = (availableHeightDp - rowGapDp) ~/ 2;
        final rowFits = roomyRowDp >= minRowDp;
        final rowHeightDp = rowFits ? roomyRowDp : minRowDp;
        // A roomy grid hands the leftover pixel to the row gap so two rows
        // still fill the pane exactly.
        final rowGapActualDp = rowFits
            ? rowGapDp + availableHeightDp - (2 * rowHeightDp + rowGapDp)
            : rowGapDp;
        final contentHeight = (2 * rowHeightDp + rowGapActualDp) / dpr;
        final padWidth = columns.width / dpr;
        final padHeight = rowHeightDp / dpr;
        final gaps = [for (final gap in columns.gaps) gap / dpr];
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
                  padding: EdgeInsets.only(
                    left: insetDp / dpr,
                    right: insetDp / dpr,
                    bottom: insetDp / dpr,
                  ),
                  child: SizedBox(
                    height: contentHeight,
                    child: Column(
                      children: [
                        _padRow(
                          widget.children.sublist(0, 4),
                          padWidth,
                          padHeight,
                          gaps,
                        ),
                        SizedBox(height: rowGapActualDp / dpr),
                        _padRow(
                          widget.children.sublist(4),
                          padWidth,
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
        );
      },
    );
  }
}

Widget _padRow(
  List<Widget> pads,
  double width,
  double height,
  List<double> gaps,
) {
  return SizedBox(
    height: height,
    child: Row(
      children: [
        for (var i = 0; i < pads.length; i++) ...[
          if (i > 0) SizedBox(width: gaps[i - 1]),
          SizedBox(width: width, height: height, child: pads[i]),
        ],
      ],
    ),
  );
}
