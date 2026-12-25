import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/m_tab_bar.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class MTabEntry {
  const new({required this.label, required this.child});

  final Widget label;
  final Widget child;
}

/// Segmented tabs (Forui-adjacent): muted bar, sliding selected chip, [IndexedStack] panes.
///
/// [direction] lays out the tab bar: [Axis.horizontal] on top, [Axis.vertical] on the start edge.
/// Pass [index] to control selection; omit it for internal state.
///
/// When `expands` is true, the selected chip slides between equal slots
/// (Material `TabBar` parity). When false, the chip snaps onto the selected
/// label without a slide.
class MTabs extends StatefulWidget {
  const new({
    required this.children,
    this.direction = Axis.horizontal,
    this.index,
    this.onChange,
    this.expands = false,
    this.spacing = 0,
    this.barBottomBorder,
    this.verticalBarWidth,
    this.verticalBarOnRight = false,
    this.verticalBarBorder = true,
    this.verticalBarBackgroundColor,
    this.circularIndicator = false,
    this.verticalBarButtonSize,
    this.verticalBarIconSize = 18,
    this.lazy = false,
    super.key,
  }) : assert(children.length > 0, 'Must provide at least 1 tab.');

  final List<MTabEntry> children;

  /// Builds a tab's pane on first visit and keeps it mounted after that.
  ///
  /// The default `false` mounts every pane immediately, which is fine for
  /// stateless content. Tabs whose panes subscribe to providers or start I/O
  /// should opt in so hidden pages do not rebuild or fetch in the background.
  final bool lazy;
  final Axis direction;
  final int? index;
  final ValueChanged<int>? onChange;
  final bool expands;

  /// Gap between the tab bar and the content stack.
  final double spacing;

  /// Optional bottom border on the tab bar, so it can line up with a header row
  /// beside it that draws one (the library topbar). Other edges stay bare so
  /// the selected chip can sit flush to the bar.
  ///
  /// Only the colour (and style) are used: the width is forced to the theme
  /// hairline, since the width is part of `kMTabBarMinHeight`'s alignment
  /// contract and a wider side would overlap the header strip.
  final BorderSide? barBottomBorder;

  /// Fixed width for a [Axis.vertical] tab bar. When omitted, the bar keeps its
  /// intrinsic label width.
  final double? verticalBarWidth;

  /// Places a [Axis.vertical] tab bar on the physical right edge of the content
  /// instead of the leading edge. Ignored for horizontal tabs.
  final bool verticalBarOnRight;

  /// Whether a [Axis.vertical] tab bar paints its trailing hairline. Turn off
  /// for a rail that blends into its pane. Horizontal bottom borders are
  /// unaffected.
  final bool verticalBarBorder;

  /// Fill behind a [Axis.vertical] tab bar. Null keeps the default muted bar.
  final Color? verticalBarBackgroundColor;

  /// Paints the expanded selected indicator as a centered circle instead of the
  /// full-slot rounded square.
  final bool circularIndicator;

  /// When set on a vertical bar, renders round icon buttons of this size
  /// evenly spaced over the height instead of equal expanded slots with a
  /// sliding indicator.
  final double? verticalBarButtonSize;

  /// Icon size used inside the round vertical-bar buttons. Shell-owned default
  /// of 18 px; callers that have their own layout metric pass it explicitly.
  final double verticalBarIconSize;

  @override
  State<MTabs> createState() => _MTabsState();
}

class _MTabsState extends State<MTabs> {
  late int _uncontrolledIndex;
  late final Set<int> _mounted;

  @override
  void initState() {
    super.initState();
    _uncontrolledIndex = widget.index ?? 0;
    _mounted = {_current};
  }

  @override
  void didUpdateWidget(MTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = widget.index;
    if (index != null) {
      _uncontrolledIndex = index;
    }
    _mounted.add(_current);
  }

  int get _current {
    final index = widget.index;
    if (index != null) {
      return index.clamp(0, widget.children.length - 1);
    }
    return _uncontrolledIndex.clamp(0, widget.children.length - 1);
  }

  void _select(int i) {
    if (i == _current) {
      return;
    }
    if (widget.index == null) {
      setState(() {
        _uncontrolledIndex = i;
        _mounted.add(i);
      });
    }
    widget.onChange?.call(i);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final current = _current;
    final bar = MTabBar(
      direction: widget.direction,
      expands: widget.expands,
      current: current,
      children: widget.children,
      onSelect: _select,
      theme: theme,
      barBottomBorder: widget.barBottomBorder,
      verticalBarOnRight: widget.verticalBarOnRight,
      verticalBarBorder: widget.verticalBarBorder,
      verticalBarBackgroundColor: widget.verticalBarBackgroundColor,
      circularIndicator: widget.circularIndicator,
      verticalBarButtonSize: widget.verticalBarButtonSize,
      verticalBarIconSize: widget.verticalBarIconSize,
    );
    final stack = IndexedStack(
      index: current,
      sizing: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (!widget.lazy || _mounted.contains(i))
            widget.children[i].child
          else
            const SizedBox.shrink(),
      ],
    );

    if (widget.direction == Axis.horizontal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar,
          if (widget.spacing > 0) SizedBox(height: widget.spacing),
          Expanded(child: stack),
        ],
      );
    }

    final barWidth = widget.verticalBarWidth;
    final rail = barWidth == null ? bar : SizedBox(width: barWidth, child: bar);
    final content = Expanded(child: stack);
    final gap = widget.spacing > 0;

    return Row(
      // The rail side is physical: keep the composition left-to-right even in
      // right-to-left locales.
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widget.verticalBarOnRight
          ? [content, if (gap) SizedBox(width: widget.spacing), rail]
          : [rail, if (gap) SizedBox(width: widget.spacing), content],
    );
  }
}
