import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:silky_scroll/silky_scroll.dart';

const _kPadGap = 8.0;
const _kPadInset = 8.0;
const _kPadMinSide = 24.0;

/// The horizontal inset and gap the row can afford at [width].
///
/// Roomy panes keep the full 8 px. An ultra-narrow pane gives up the gap first
/// and then the inset, never below zero, so four columns always fit instead of
/// overflowing the row.
({double gap, double inset}) _padMetrics(double width) {
  var gap = _kPadGap;
  var inset = _kPadInset;
  const minColumns = 4 * _kPadMinSide;
  if (width < minColumns + 3 * gap + 2 * inset) {
    gap = ((width - minColumns - 2 * inset) / 3).clamp(0.0, _kPadGap);
  }
  if (width < minColumns + 3 * gap + 2 * inset) {
    inset = ((width - minColumns - 3 * gap) / 2).clamp(0.0, _kPadInset);
  }
  return (gap: gap, inset: inset);
}

/// 4-column, 8-pad grid shell (Tauri `PadGridContainer`).
///
/// Two centred rows of four square pads, with an 8 px inset and 8 px between
/// neighbours. A short pane scrolls and holds the pads at 24 px where the width
/// allows; an ultra-narrow pane shrinks the gaps, inset and pads so four
/// columns still fit.
class PadGrid extends StatefulWidget {
  new({required this.children, super.key}) {
    if (children.length != 8) {
      throw ArgumentError.value(
        children.length,
        'children.length',
        'PadGrid expects exactly 8 children',
      );
    }
  }

  final List<Widget> children;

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
        final metrics = _padMetrics(pane.maxWidth);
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
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.inset,
                  vertical: _kPadInset,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final double side = math.max(
                      0,
                      math.min(
                        (constraints.maxWidth - 3 * metrics.gap) / 4,
                        math.max(
                          _kPadMinSide,
                          (constraints.maxHeight - metrics.gap) / 2,
                        ),
                      ),
                    );
                    return SilkySingleChildScrollView(
                      key: _silkyKey,
                      controller: _controller,
                      physics: mixarScrollPhysics(context),
                      decayLogFactor: kMixarSilkyDecayLogFactor,
                      blockWebOverscrollBehaviorX:
                          kMixarSilkyBlockWebOverscrollBehaviorX,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: SizedBox(
                            width: 4 * side + 3 * metrics.gap,
                            height: 2 * side + metrics.gap,
                            child: Column(
                              children: [
                                _padRow(
                                  widget.children.sublist(0, 4),
                                  side,
                                  metrics.gap,
                                ),
                                SizedBox(height: metrics.gap),
                                _padRow(
                                  widget.children.sublist(4),
                                  side,
                                  metrics.gap,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Widget _padRow(List<Widget> pads, double side, double gap) {
  return SizedBox(
    height: side,
    child: Row(
      children: [
        for (var i = 0; i < pads.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          SizedBox(width: side, height: side, child: pads[i]),
        ],
      ],
    ),
  );
}
