import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:silky_scroll/silky_scroll.dart';

/// Shared spacing for the pad grid, its cells, and the panel header.
const kPadSpacing = 8.0;
const _kPadMinRow = 24.0;
const _kPadMinWidth = 24.0;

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
        final horizontalInset = math.min(widget.inset, pane.maxWidth / 2);
        final verticalInset = math.min(widget.inset, pane.maxHeight / 2);
        final availableWidth = pane.maxWidth - 2 * horizontalInset;
        if (availableWidth <= 0) {
          return const SizedBox.shrink();
        }
        // Shrink the horizontal gap before pads fall below 24 px.
        final gap = math.min<double>(
          kPadSpacing,
          math.max<double>(0, (availableWidth - 4 * _kPadMinWidth) / 3),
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
        // Rows fill the space between insets, never crushing below 24 px.
        final rowHeight = math.max(
          _kPadMinRow,
          (availableHeight - kPadSpacing) / 2,
        );
        final aspectRatio = cellWidth / rowHeight;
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
              child: SilkyGridView.count(
                key: _silkyKey,
                controller: _controller,
                physics: mixarScrollPhysics(context),
                decayLogFactor: kMixarSilkyDecayLogFactor,
                blockWebOverscrollBehaviorX:
                    kMixarSilkyBlockWebOverscrollBehaviorX,
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalInset,
                  vertical: verticalInset,
                ),
                crossAxisCount: 4,
                mainAxisSpacing: kPadSpacing,
                crossAxisSpacing: gap,
                childAspectRatio: aspectRatio,
                children: widget.children,
              ),
            ),
          ),
        );
      },
    );
  }
}
