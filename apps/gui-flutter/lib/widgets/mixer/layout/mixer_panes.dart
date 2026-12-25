import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_content.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_dividers.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_plan.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:panes/panes.dart';

/// The mixer body: two fixed pane stacks whose slots hold whatever the plan
/// puts in them.
///
/// The outer stack is the waveform band, the deck row and the bottom slot; its
/// boundaries are real 5px divider strips that resize by dragging. The deck
/// row is a nested horizontal stack of deck(s) | centre | deck(s); deck/mixer
/// and deck/waveform borders are painted over the deck column edge instead of
/// consuming layout, so the cards run edge to edge.
class MixerPanes extends StatelessWidget {
  const new({
    required this.main,
    required this.content,
    required this.plan,
    super.key,
  });

  /// Outer stack (vertical). Sizes are session-local; the page solves them.
  final PaneController main;

  /// The deck row (horizontal).
  final PaneController content;

  /// What each slot holds, for the layout the page solved.
  final MixerPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ColoredBox(
      color: theme.colors.card,
      child: PaneTheme(
        // Invisible chrome; keep a grab hit-area (was library divider:none).
        data: const PaneThemeData(
          resizerColor: Color(0x00000000),
          resizerHoverColor: Color(0x00000000),
          resizerFocusedColor: Color(0x00000000),
          resizerThickness: 0,
          resizerHitTestThickness: 8,
        ),
        child: _OuterStack(
          controller: main,
          plan: plan,
          slotBuilder: _mainSlot,
        ),
      ),
    );
  }

  Widget _mainSlot(BuildContext context, String id) {
    return switch (id) {
      MixerPaneIds.top => buildMixerContent(context, plan.top?.content),
      MixerPaneIds.content => _contentRow(),
      MixerPaneIds.bottom => buildMixerContent(context, plan.bottom?.content),
      _ => const SizedBox.shrink(),
    };
  }

  /// Decks | centre | decks. The centre pane is pinned by the page; the decks
  /// share what is left.
  ///
  /// Takes no context of its own: each pane builds with the context `MultiPane`
  /// hands its builder, so there is nothing to shadow.
  Widget _contentRow() => MultiPane(
    key: const ValueKey('mixer-content-row'),
    direction: Axis.horizontal,
    controller: content,
    paneBuilder: (context, id, _) {
      final row = plan.content;
      final spec = switch (id) {
        MixerPaneIds.left => row?.left,
        MixerPaneIds.center => row?.center,
        MixerPaneIds.right => row?.right,
        _ => null,
      };
      if (spec == null) {
        return const SizedBox.shrink();
      }
      return switch (id) {
        MixerPaneIds.left => DeckBorderScope(
          borderLeft: false,
          borderRight: row?.center != null,
          child: Builder(
            builder: (scopeContext) =>
                buildMixerContent(scopeContext, spec.content),
          ),
        ),
        MixerPaneIds.right => DeckBorderScope(
          borderLeft: row != null && (row.seam || row.center != null),
          borderRight: false,
          child: Builder(
            builder: (scopeContext) =>
                buildMixerContent(scopeContext, spec.content),
          ),
        ),
        _ => buildMixerContent(context, spec.content),
      };
    },
  );
}

class _OuterStack extends StatefulWidget {
  const new({
    required this.controller,
    required this.plan,
    required this.slotBuilder,
  });

  final PaneController controller;
  final MixerPlan plan;
  final Widget Function(BuildContext context, String id) slotBuilder;

  @override
  State<_OuterStack> createState() => _OuterStackState();
}

class _OuterStackState extends State<_OuterStack> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(_OuterStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  double? _pixelSize(String id) => widget.controller.getVisualPixelSize(id);

  double _fractionFor(PaneEntry entry) {
    final override = widget.controller.getFractionalSize(entry.id);
    if (override != null) {
      return override;
    }
    return switch (entry.initialSize) {
      PaneSizeFraction(:final fraction) => fraction,
      PaneSizePixel() => 0,
    };
  }

  double _minPixelsFor(PaneEntry entry, double scale) =>
      switch (entry.minSize) {
        null => 0.0,
        PaneSizePixel(:final pixels) => pixels,
        PaneSizeFraction(:final fraction) => fraction * scale,
      };

  double _maxPixelsFor(PaneEntry entry, double scale) =>
      switch (entry.maxSize) {
        null => double.infinity,
        PaneSizePixel(:final pixels) => pixels,
        PaneSizeFraction(:final fraction) => fraction * scale,
      };

  /// Resizes two visible outer slots directly in the displayed unit the stack
  /// lays out in: usable height (container minus visible divider strips) over
  /// the visible fraction sum. Hidden slots' stored fractions never enter the
  /// scale, so drag deltas stay 1:1 and floors clamp in visible pixels.
  void _resizeVisiblePair({
    required String paneId,
    required String adjacentId,
    required double delta,
    required double containerHeight,
  }) {
    final visible = [
      for (final entry in widget.controller.entries)
        if (widget.controller.isVisible(entry.id)) entry,
    ];
    if (visible.length < 2) {
      return;
    }
    const strip = MixerPaneMetrics.dividerStrip;
    final dividerCount = math.max(0, visible.length - 1);
    final usable = math.max(0.0, containerHeight - dividerCount * strip);

    var fixedPixels = 0.0;
    var fractionSum = 0.0;
    for (final entry in visible) {
      final pixel = _pixelSize(entry.id);
      if (pixel != null) {
        fixedPixels += pixel;
      } else {
        fractionSum += _fractionFor(entry);
      }
    }
    final flexSpace = math.max(0.0, usable - fixedPixels);
    if (fractionSum <= 0 || flexSpace <= 0) {
      return;
    }
    final entryA = visible.firstWhere((entry) => entry.id == paneId);
    final entryB = visible.firstWhere((entry) => entry.id == adjacentId);
    if (_pixelSize(entryA.id) != null || _pixelSize(entryB.id) != null) {
      return;
    }

    final scale = flexSpace / fractionSum;
    final heightA = _fractionFor(entryA) * scale;
    final heightB = _fractionFor(entryB) * scale;
    final minA = _minPixelsFor(entryA, scale);
    final maxA = _maxPixelsFor(entryA, scale);
    final minB = _minPixelsFor(entryB, scale);
    final maxB = _maxPixelsFor(entryB, scale);

    // Keep a tiny margin inside the floors/ceilings so fraction round-trips
    // never leave a pane a floating-point hair below its minimum.
    const margin = 1e-4;
    final lower = math.max(minA - heightA, heightB - maxB) + margin;
    final upper = math.min(maxA - heightA, heightB - minB) - margin;
    if (lower > upper) {
      return;
    }
    final applied = delta.clamp(lower, upper);
    if (applied == 0) {
      return;
    }

    final newFractionA = (heightA + applied) / scale;
    final newFractionB = (heightB - applied) / scale;
    widget.controller.updateSize(entryA.id, PaneSize.fraction(newFractionA));
    widget.controller.updateSize(entryB.id, PaneSize.fraction(newFractionB));
  }

  void _resetVisible() {
    for (final entry in widget.controller.entries) {
      if (widget.controller.isVisible(entry.id)) {
        widget.controller.resetSize(entry.id);
      }
    }
  }

  double get _mixerCenterWidth {
    final row = widget.plan.content;
    final center = row?.center;
    if (row == null || center == null) {
      return 0;
    }
    return center.content is MixerStripContent ? row.centerWidth : 0;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final entries = widget.controller.entries;
        final visible = [
          for (final entry in entries)
            if (widget.controller.isVisible(entry.id)) entry,
        ];
        if (visible.isEmpty) {
          return const SizedBox.shrink();
        }
        final containerSize = constraints.maxHeight;
        final strip = MixerPaneMetrics.dividerStrip;
        final dividerCount = math.max(0, visible.length - 1);
        final usable = math.max(0.0, containerSize - dividerCount * strip);

        var fixedPixels = 0.0;
        var fractionSum = 0.0;
        for (final entry in visible) {
          final pixel = _pixelSize(entry.id);
          if (pixel != null) {
            fixedPixels += pixel;
          } else {
            fractionSum += _fractionFor(entry);
          }
        }
        final flexSpace = math.max(0.0, usable - fixedPixels);

        final children = <Widget>[];
        for (var index = 0; index < visible.length; index++) {
          final entry = visible[index];
          final pixel = _pixelSize(entry.id);
          final height =
              pixel ??
              (fractionSum > 0
                  ? flexSpace * _fractionFor(entry) / fractionSum
                  : 0.0);
          children.add(
            SizedBox(
              key: ValueKey('mixer-slot-${entry.id}'),
              height: height,
              child: widget.slotBuilder(context, entry.id),
            ),
          );
          if (index < visible.length - 1) {
            final next = visible[index + 1];
            final isTop = entry.id == MixerPaneIds.top;
            children.add(
              SizedBox(
                key: ValueKey(
                  isTop ? 'mixer-divider-top' : 'mixer-divider-bottom',
                ),
                width: double.infinity,
                height: strip,
                child: _DividerHandle(
                  controller: widget.controller,
                  paneId: entry.id,
                  adjacentPaneId: next.id,
                  onReset: _resetVisible,
                  onResize: (delta) => _resizeVisiblePair(
                    paneId: entry.id,
                    adjacentId: next.id,
                    delta: delta,
                    containerHeight: containerSize,
                  ),
                  child: MixerDividerStrip(
                    keyPrefix: isTop
                        ? 'mixer-divider-top'
                        : 'mixer-divider-bottom',
                    top: isTop
                        ? MixerDividerEdge.full
                        : MixerDividerEdge.decksOnly,
                    bottom: isTop
                        ? MixerDividerEdge.decksOnly
                        : MixerDividerEdge.full,
                    centerWidth: _mixerCenterWidth,
                  ),
                ),
              ),
            );
          }
        }
        return Column(children: children);
      },
    );
  }
}

/// Draggable handle over a divider strip, resizing the visible pair around it.
class _DividerHandle extends StatefulWidget {
  const new({
    required this.controller,
    required this.paneId,
    required this.adjacentPaneId,
    required this.onReset,
    required this.onResize,
    required this.child,
  });

  final PaneController controller;
  final String paneId;
  final String adjacentPaneId;
  final VoidCallback onReset;
  final ValueChanged<double> onResize;
  final Widget child;

  @override
  State<_DividerHandle> createState() => _DividerHandleState();
}

class _DividerHandleState extends State<_DividerHandle> {
  double? _start;
  double _reported = 0;

  void _reset() {
    _start = null;
    _reported = 0;
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeRow,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: (details) {
          _start = details.globalPosition.dy;
          _reported = 0;
          widget.controller.beginResize(
            widget.paneId,
            adjacentPaneId: widget.adjacentPaneId,
          );
        },
        onPanUpdate: (details) {
          final start = _start ?? details.globalPosition.dy;
          final total = details.globalPosition.dy - start;
          final delta = total - _reported;
          _reported = total;
          if (delta == 0) {
            return;
          }
          widget.onResize(delta);
        },
        onPanEnd: (_) {
          _reset();
          widget.controller.endResize(
            widget.paneId,
            adjacentPaneId: widget.adjacentPaneId,
          );
        },
        onPanCancel: () {
          _reset();
          widget.controller.endResize(
            widget.paneId,
            adjacentPaneId: widget.adjacentPaneId,
          );
        },
        onDoubleTap: widget.onReset,
        child: widget.child,
      ),
    );
  }
}
