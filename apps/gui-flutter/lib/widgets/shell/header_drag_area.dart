import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

/// Window operations used by [HeaderDragArea].
///
/// Defaults to the host window on desktop and can be replaced in widget tests
/// to observe drag and double-click calls without a native window.
class HeaderWindowDragHooks {
  const new({
    required this.startDragging,
    required this.performTitleBarDoubleClick,
  });

  factory fromWindow() => HeaderWindowDragHooks(
    startDragging: () => WindowManager.instance.getCurrent()?.startDragging(),
    performTitleBarDoubleClick: () =>
        WindowManager.instance.getCurrent()?.performTitleBarDoubleClick(),
  );

  final VoidCallback startDragging;
  final VoidCallback performTitleBarDoubleClick;
}

/// The empty-chrome drag area of the desktop top bar.
///
/// A raw pointer listener (not a double-tap gesture recognizer) handles drag
/// movement so single taps on the bar's buttons resolve immediately. Points
/// over [isOverControl] never start a drag; moving an empty-area press past a
/// small threshold moves the native window, and a titlebar double-click
/// forwards the OS maximize gesture.
class HeaderDragArea extends StatefulWidget {
  const new({
    required this.isOverControl,
    required this.hooks,
    this.doubleClickTimeout = const Duration(milliseconds: 500),
    super.key,
  });

  final bool Function(Offset globalPosition) isOverControl;
  final HeaderWindowDragHooks hooks;
  final Duration doubleClickTimeout;

  @override
  State<HeaderDragArea> createState() => _HeaderDragAreaState();
}

class _HeaderDragAreaState extends State<HeaderDragArea> {
  int? _pointer;
  Offset? _down;
  var _dragging = false;
  Offset? _lastClickPosition;
  DateTime? _lastClickAt;

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) {
      return;
    }
    if (widget.isOverControl(event.position)) {
      return;
    }
    final now = DateTime.now();
    final last = _lastClickPosition;
    final lastAt = _lastClickAt;
    if (last != null &&
        lastAt != null &&
        now.difference(lastAt) < widget.doubleClickTimeout &&
        (event.position - last).distance < 10) {
      _lastClickPosition = null;
      _lastClickAt = null;
      _pointer = null;
      widget.hooks.performTitleBarDoubleClick();
      return;
    }
    _lastClickPosition = event.position;
    _lastClickAt = now;
    _pointer = event.pointer;
    _down = event.position;
    _dragging = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointer != event.pointer || _dragging) {
      return;
    }
    final down = _down;
    if (down == null || (event.position - down).distance < 4) {
      return;
    }
    _dragging = true;
    _lastClickPosition = null;
    _lastClickAt = null;
    widget.hooks.startDragging();
  }

  void _onPointerUp(PointerEvent event) {
    if (_pointer != event.pointer) {
      return;
    }
    _pointer = null;
    _down = null;
    _dragging = false;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_pointer != event.pointer) {
      return;
    }
    _pointer = null;
    _down = null;
    _dragging = false;
    // A cancelled press is not a click that should pair with the next one.
    _lastClickPosition = null;
    _lastClickAt = null;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: const SizedBox.expand(),
    );
  }
}
