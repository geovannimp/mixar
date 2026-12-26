import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/widgets.dart';

/// Room the collapsing body keeps outside its own box.
///
/// Fields paint their focus ring outside their bounds (shad inflates the ring
/// 4 px and strokes it 2 px wide), while a card or panel only cuts the body's
/// height. Without the bleed the side strokes fall outside the clip, and the
/// last field's bottom stroke is cut at the body's own bottom edge: a focused
/// field then reads as stray top lines.
const _ringBleed = 8.0;

class _BodyClip extends CustomClipper<Rect> {
  const new();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -_ringBleed,
    0,
    size.width + _ringBleed,
    size.height + _ringBleed,
  );

  @override
  bool shouldReclip(covariant _BodyClip oldClipper) => false;
}

/// Shared collapsing body for settings cards and panels.
///
/// Keeps the last non-null body mounted while collapsing so fields fade and
/// slide away instead of vanishing before the container shrinks. On a
/// user-driven open it scrolls just enough to reveal the body's end.
class SettingsCollapsibleBody extends StatefulWidget {
  const new({
    super.key,
    this.child,
    this.revealInset = 16,
    this.alignment = Alignment.topLeft,
  });

  final Widget? child;

  /// Extra scroll margin kept below the revealed body.
  final double revealInset;

  final AlignmentGeometry alignment;

  @override
  State<SettingsCollapsibleBody> createState() =>
      _SettingsCollapsibleBodyState();
}

class _SettingsCollapsibleBodyState extends State<SettingsCollapsibleBody>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 200);

  late final AnimationController _controller;
  late final CurvedAnimation _curve;

  /// Body painted while open or collapsing; cleared once fully closed.
  Widget? _body;

  /// Set when a closed body opens, so only user-driven expansion scrolls.
  var _revealOnOpen = false;

  /// Body height used by the last auto reveal.
  ///
  /// Async fields (device lists, hints) can land after the open animation and
  /// grow the body past the viewport; a rebuild that changes this height gets
  /// one more nudge. Null until a user-driven open has revealed, so cards that
  /// merely mount open never scroll on rebuild.
  double? _revealedHeight;

  @override
  void initState() {
    super.initState();
    _body = widget.child;
    _controller = AnimationController(
      vsync: this,
      duration: _duration,
      value: widget.child == null ? 0 : 1,
    )..addStatusListener(_handleStatus);
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void didUpdateWidget(covariant SettingsCollapsibleBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final child = widget.child;
    if (child != null) {
      _body = child;
      if (oldWidget.child == null) {
        _revealOnOpen = true;
      } else if (_revealedHeight != null) {
        _scheduleRevealIfGrown();
      }
      _controller.forward();
    } else if (oldWidget.child != null) {
      _revealedHeight = null;
      _controller.reverse();
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      if (_revealOnOpen) {
        _revealOnOpen = false;
        _revealOpenedBody();
      }
      return;
    }
    if (status != AnimationStatus.dismissed || _body == null) {
      return;
    }
    setState(() => _body = null);
  }

  void _revealOpenedBody() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.isCompleted || widget.child == null) {
        return;
      }
      _reveal(opening: true);
    });
  }

  void _scheduleRevealIfGrown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.isCompleted || widget.child == null) {
        return;
      }
      _reveal(opening: false);
    });
  }

  void _reveal({required bool opening}) {
    final scrollable = Scrollable.maybeOf(context);
    final box = context.findRenderObject();
    if (scrollable == null || box is! RenderBox || !box.hasSize) {
      return;
    }
    final position = scrollable.position;
    if (!position.hasContentDimensions) {
      return;
    }
    final height = box.size.height;
    final revealed = _revealedHeight;
    _revealedHeight = height;
    if (!opening && revealed != null && height <= revealed + 0.5) {
      return;
    }
    // A just-opened body may start below the fold and still needs revealing;
    // late growth, however, must not yank the page while the card is
    // off-screen.
    if (!opening) {
      final viewport = scrollable.context.findRenderObject();
      final top = viewport is RenderBox
          ? box.localToGlobal(Offset.zero, ancestor: viewport).dy
          : 0.0;
      if (top >= position.viewportDimension || top + height <= 0) {
        return;
      }
    }
    // Reveal the body's end plus [revealInset], never scrolling back up: an
    // already visible body leaves the page alone, a cropped one scrolls just
    // enough to clear the last fields from the viewport edge.
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) {
      return;
    }
    final reveal = viewport.getOffsetToReveal(box, 1).offset;
    final target = (reveal + widget.revealInset).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target <= position.pixels) {
      return;
    }
    final duration = _controller.duration ?? _duration;
    if (duration == Duration.zero) {
      position.jumpTo(target);
      return;
    }
    position.animateTo(target, duration: duration, curve: Curves.easeOutCubic);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Motion is opt-out for users who ask the platform for less of it.
    _controller.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _duration;
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      clipper: const _BodyClip(),
      child: AnimatedBuilder(
        animation: _curve,
        builder: (context, child) => Align(
          alignment: widget.alignment,
          heightFactor: _curve.value,
          child: child,
        ),
        child: FadeTransition(
          opacity: _curve,
          child: _body == null
              ? const SizedBox(width: double.infinity)
              : ExcludeSemantics(
                  // Fields are already gone logically while they fade out.
                  excluding: widget.child == null,
                  child: IgnorePointer(
                    // Collapsing fields must not take taps.
                    ignoring: widget.child == null,
                    child: _body,
                  ),
                ),
        ),
      ),
    );
  }
}
