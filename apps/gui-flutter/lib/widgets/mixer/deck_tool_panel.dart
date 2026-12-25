import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Fill treatment for a pill button on a deck tool panel.
enum DeckToolButtonTone {
  /// `secondary` fill with a 1 px `border` — loop lengths and filled actions.
  filled,

  /// Transparent fill with a 1 px `border` — outlined actions that sit beside
  /// filled controls, such as the loop region keys.
  outlined,
}

/// Pill action shared by the Loop and Grid tools.
///
/// Unselected controls use [tone]; selected controls take `primaryTint` with
/// `primary` ink and no stroke. `pending` keeps the filled secondary look of a
/// pending loop-in on an outlined action.
Widget deckToolButton({
  required Widget child,
  required String semanticsLabel,
  required double height,
  VoidCallback? onPress,
  String? tip,
  String? description,
  DeckToolButtonTone tone = DeckToolButtonTone.filled,
  bool selected = false,
  bool pending = false,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 8),
}) {
  return _DeckToolButton(
    semanticsLabel: semanticsLabel,
    height: height,
    onPress: onPress,
    tip: tip,
    description: description,
    tone: tone,
    selected: selected,
    pending: pending,
    padding: padding,
    child: child,
  );
}

class _DeckToolButton extends StatelessWidget {
  const new({
    required this.child,
    required this.semanticsLabel,
    required this.height,
    required this.onPress,
    required this.tip,
    required this.description,
    required this.tone,
    required this.selected,
    required this.pending,
    required this.padding,
  });

  final Widget child;
  final String semanticsLabel;
  final double height;
  final VoidCallback? onPress;
  final String? tip;
  final String? description;
  final DeckToolButtonTone tone;
  final bool selected;
  final bool pending;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final disabled = onPress == null;
    Widget button = MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      builder: (context, state) {
        final baseFill = selected
            ? theme.colors.primaryTint
            : pending
            ? theme.colors.secondary
            : switch (tone) {
                DeckToolButtonTone.filled => theme.colors.secondary,
                DeckToolButtonTone.outlined => const Color(0x00000000),
              };
        final fill = state.hovered || state.pressed
            ? Color.alphaBlend(theme.hoverWash, baseFill)
            : baseFill;
        final foreground = selected
            ? theme.colors.primary
            : pending
            ? theme.colors.secondaryForeground
            : theme.colors.foreground;
        final border = selected
            ? null
            : Border.all(
                color: theme.colors.border,
                width: theme.style.borderWidth,
              );
        final visualBorder = state.focused && !disabled
            ? Border.all(
                color: theme.colors.primary,
                width: theme.style.borderWidth * 2,
              )
            : border;
        return Opacity(
          opacity: disabled ? theme.colors.disabledOpacity : 1,
          child: SizedBox(
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: visualBorder,
                borderRadius: theme.style.borderRadius.pill,
              ),
              child: Padding(
                padding: padding,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ExcludeSemantics(
                      child: DefaultTextStyle.merge(
                        style: theme.typography.body.md.copyWith(
                          fontSize: MixerPaneMetrics.deckLoopLabelSize,
                          fontWeight: .w600,
                          color: foreground,
                          height: 1,
                        ),
                        child: IconTheme.merge(
                          data: IconThemeData(
                            color: foreground,
                            size: MixerPaneMetrics.deckLoopIconSize,
                          ),
                          child: child,
                        ),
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
    if (tip != null && tip!.isNotEmpty) {
      button = AppTooltip(tip: tip!, description: description, child: button);
    }
    return button;
  }
}

/// Transparent glyph button for one end of a Grid pill row.
Widget deckToolGlyphButton({
  required IconData icon,
  required String tip,
  required String semanticsLabel,
  required double width,
  required double height,
  VoidCallback? onPress,
}) {
  return _DeckToolGlyphButton(
    icon: icon,
    tip: tip,
    semanticsLabel: semanticsLabel,
    width: width,
    height: height,
    onPress: onPress,
  );
}

class _DeckToolGlyphButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.tip,
    required this.semanticsLabel,
    required this.width,
    required this.height,
    required this.onPress,
  });

  final IconData icon;
  final String tip;
  final String semanticsLabel;
  final double width;
  final double height;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final disabled = onPress == null;
    return AppTooltip(
      tip: tip,
      child: MTappable(
        onPress: onPress,
        semanticsLabel: semanticsLabel,
        builder: (context, state) {
          final fill = state.hovered || state.pressed
              ? Color.alphaBlend(theme.hoverWash, const Color(0x00000000))
              : const Color(0x00000000);
          final border = state.focused && !disabled
              ? Border.all(
                  color: theme.colors.primary,
                  width: theme.style.borderWidth * 2,
                )
              : null;
          return Opacity(
            opacity: disabled ? theme.colors.disabledOpacity : 1,
            child: SizedBox(
              width: width,
              height: height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fill,
                  border: border,
                  borderRadius: theme.style.borderRadius.pill,
                ),
                child: Center(
                  child: Icon(
                    icon,
                    size: MixerPaneMetrics.deckGridIconSize,
                    color: theme.colors.foreground,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Transparent labelled button filling the middle of a Grid pill row.
Widget deckToolTextButton({
  required String label,
  required String semanticsLabel,
  required double height,
  VoidCallback? onPress,
  String? tip,
}) {
  return _DeckToolTextButton(
    label: label,
    semanticsLabel: semanticsLabel,
    height: height,
    onPress: onPress,
    tip: tip,
  );
}

class _DeckToolTextButton extends StatelessWidget {
  const new({
    required this.label,
    required this.semanticsLabel,
    required this.height,
    required this.onPress,
    required this.tip,
  });

  final String label;
  final String semanticsLabel;
  final double height;
  final VoidCallback? onPress;
  final String? tip;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final disabled = onPress == null;
    Widget button = MTappable(
      onPress: onPress,
      semanticsLabel: semanticsLabel,
      builder: (context, state) {
        final fill = state.hovered || state.pressed
            ? Color.alphaBlend(theme.hoverWash, const Color(0x00000000))
            : const Color(0x00000000);
        final border = state.focused && !disabled
            ? Border.all(
                color: theme.colors.primary,
                width: theme.style.borderWidth * 2,
              )
            : null;
        return Opacity(
          opacity: disabled ? theme.colors.disabledOpacity : 1,
          child: SizedBox(
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: border,
                borderRadius: theme.style.borderRadius.pill,
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ExcludeSemantics(
                      child: Text(
                        label,
                        maxLines: 1,
                        style: theme.typography.body.md.copyWith(
                          fontSize: MixerPaneMetrics.deckGridValueSize,
                          fontWeight: .w600,
                          color: theme.colors.foreground,
                          height: 1,
                        ),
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
    if (tip != null && tip!.isNotEmpty) {
      button = AppTooltip(tip: tip!, child: button);
    }
    return button;
  }
}

/// Neutral bordered surface for a standalone tool panel preview.
BoxDecoration deckToolSurfaceDecoration(BuildContext context) {
  final theme = context.theme;
  return BoxDecoration(
    border: Border.all(color: theme.colors.border),
    borderRadius: theme.style.borderRadius.md,
    color: theme.colors.background.withValues(alpha: 0.8),
  );
}

/// Caption style for one Grid group (for example "Tempo").
TextStyle deckToolGroupStyle(BuildContext context) {
  final theme = context.theme;
  return theme.typography.body.xs.copyWith(
    fontSize: 12,
    color: theme.colors.mutedForeground,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    height: 1,
  );
}

/// Scroll fallback shared by the deck tool tabs.
///
/// A short pane's height is not guaranteed to fit every form, so the content
/// always gets a scroll path; the thumb stays hidden when there is nothing to
/// scroll. [center] centres short content instead of pinning it to the top,
/// and [scrollKey] keeps an existing test/scroll key.
class DeckToolScrollArea extends StatefulWidget {
  const new({
    required this.center,
    required this.child,
    this.scrollKey,
    super.key,
  });

  /// Centres short content instead of pinning it to the top.
  final bool center;
  final Widget child;
  final Key? scrollKey;

  @override
  State<DeckToolScrollArea> createState() => _DeckToolScrollAreaState();
}

class _DeckToolScrollAreaState extends State<DeckToolScrollArea> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final minHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 0.0;
        return RawScrollbar(
          controller: _controller,
          thumbVisibility: true,
          interactive: true,
          child: SingleChildScrollView(
            key: widget.scrollKey ?? const ValueKey('deck-tool-scroll'),
            controller: _controller,
            physics: mixarScrollPhysics(context),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: widget.center ? Center(child: widget.child) : widget.child,
            ),
          ),
        );
      },
    );
  }
}
