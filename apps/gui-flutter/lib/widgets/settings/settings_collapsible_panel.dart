import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_panel_children.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsCollapsiblePanel extends StatefulWidget
    implements SettingsSearchableCard {
  const new({
    required this.topic,
    required this.options,
    this.entries = const [],
    this.decorated = true,
    super.key,
  });

  final Widget topic;

  /// Option rows below the topic, or `null` when the topic's switch is off.
  final List<Widget>? options;
  final List<SettingsCatalogEntry> entries;
  final bool decorated;

  @override
  bool matchesSettingsSearch(BuildContext context, String foldedQuery) {
    final l10n = AppLocalizations.of(context)!;
    return entries.any((entry) => entry.matches(foldedQuery, l10n));
  }

  @override
  State<SettingsCollapsiblePanel> createState() =>
      _SettingsCollapsiblePanelState();
}

class _SettingsCollapsiblePanelState extends State<SettingsCollapsiblePanel> {
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final options = widget.options;
    Widget? body;
    if (options != null && options.isNotEmpty) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: settingsPanelChildren(context, options, leadingRule: true),
      );
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        widget.topic,
        _SettingsCollapsibleBody(child: body),
      ],
    );
    if (!widget.decorated) {
      return content;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.card,
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        ),
      ),
      child: content,
    );
  }
}

/// Children with a full-bleed hairline inserted between each row.
const _ringBleed = 8.0;

class _PanelBodyClip extends CustomClipper<Rect> {
  const new();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -_ringBleed,
    0,
    size.width + _ringBleed,
    size.height + _ringBleed,
  );

  @override
  bool shouldReclip(covariant _PanelBodyClip oldClipper) => false;
}

class _SettingsCollapsibleBody extends StatefulWidget {
  const new({this.child});

  final Widget? child;

  @override
  State<_SettingsCollapsibleBody> createState() =>
      _SettingsCollapsibleBodyState();
}

class _SettingsCollapsibleBodyState extends State<_SettingsCollapsibleBody>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 200);

  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  Widget? _body;
  var _revealOnOpen = false;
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
  void didUpdateWidget(covariant _SettingsCollapsibleBody oldWidget) {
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
    if (!opening) {
      final viewport = scrollable.context.findRenderObject();
      final top = viewport is RenderBox
          ? box.localToGlobal(Offset.zero, ancestor: viewport).dy
          : 0.0;
      if (top >= position.viewportDimension || top + height <= 0) {
        return;
      }
    }
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) {
      return;
    }
    final reveal = viewport.getOffsetToReveal(box, 1).offset;
    final target = (reveal + 16).clamp(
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
      clipper: const _PanelBodyClip(),
      child: AnimatedBuilder(
        animation: _curve,
        builder: (context, child) => Align(
          alignment: Alignment.topLeft,
          heightFactor: _curve.value,
          child: child,
        ),
        child: FadeTransition(
          opacity: _curve,
          child: _body == null
              ? const SizedBox(width: double.infinity)
              : ExcludeSemantics(
                  excluding: widget.child == null,
                  child: IgnorePointer(
                    ignoring: widget.child == null,
                    child: _body,
                  ),
                ),
        ),
      ),
    );
  }
}
