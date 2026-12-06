import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:silky_scroll/silky_scroll.dart';

const _kPadGap = 8.0;
const _kPadMinRow = 24.0;
const _kPadMinWidth = 24.0;

/// Column width and horizontal gap for a pane inset by [inset] on each side.
///
/// Roomy panes keep the full 8 px gap. Once four 24 px columns no longer fit,
/// the horizontal gap shrinks first; pads only go below 24 px when the pane
/// cannot hold them at all.
({double gap, double width}) _padColumns(double paneWidth, double inset) {
  final double available = math.max(0, paneWidth - 2 * inset);
  final double gap = math.min(
    _kPadGap,
    math.max(0, (available - 4 * _kPadMinWidth) / 3),
  );
  return (gap: gap, width: (available - 3 * gap) / 4);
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
        final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
        // Too narrow for a single device pixel: nothing to paint, and a
        // scrollbar with no scrollable child would assert in debug.
        if (pane.maxWidth * devicePixelRatio < 1) {
          return const SizedBox.shrink();
        }
        final columns = _padColumns(pane.maxWidth, widget.inset);
        // Rows fill the space above the bottom inset, but never crush below
        // 24 px: the remainder scrolls instead.
        final rowHeight = math.max(
          _kPadMinRow,
          (pane.maxHeight - widget.inset - _kPadGap) / 2,
        );
        final contentHeight = 2 * rowHeight + _kPadGap;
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
                    left: widget.inset,
                    right: widget.inset,
                    bottom: widget.inset,
                  ),
                  child: SizedBox(
                    height: contentHeight,
                    child: Column(
                      children: [
                        _padRow(
                          widget.children.sublist(0, 4),
                          columns.width,
                          rowHeight,
                          columns.gap,
                        ),
                        const SizedBox(height: _kPadGap),
                        _padRow(
                          widget.children.sublist(4),
                          columns.width,
                          rowHeight,
                          columns.gap,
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

Widget _padRow(List<Widget> pads, double width, double height, double gap) {
  return SizedBox(
    height: height,
    child: Row(
      children: [
        for (var i = 0; i < pads.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          SizedBox(width: width, height: height, child: pads[i]),
        ],
      ],
    ),
  );
}
