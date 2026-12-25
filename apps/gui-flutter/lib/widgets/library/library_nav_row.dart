import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Selected fill shared by library sidebar rows and track/history list rows.
///
/// Solid `MixarColors.selection` (teal-100 / teal-950) — same on every
/// surface, no alphaBlend that drifts with the base.
Color librarySelectedRowColor(MixarThemeData theme) => theme.colors.selection;

/// Full-width sidebar row: left accent, hover/selected fill from MixarTheme colors.
class LibraryNavRow extends StatelessWidget {
  const new({
    required this.title,
    super.key,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.selected = false,
    this.focused = false,
    this.indented = false,
    this.dropActive = false,
    this.onPress,
    this.height,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Custom leading widget (history cover mosaic). Takes precedence over [icon].
  final Widget? leading;

  final Widget? trailing;
  final bool selected;

  /// Fixed row height (44 dock, 60 narrow list). Null lets the content size it.
  final double? height;

  /// Whether the sidebar owns browser focus, which marks this row as the cursor
  /// the browse rotary moves. Without it a selected row and a focused row read
  /// the same while the track list owns focus.
  final bool focused;
  final bool indented;

  /// A valid drag payload is over this row. Painted like a selection plus a
  /// full outline in the accent colour, so the drop target reads at a glance
  /// without borrowing the row's selected state.
  final bool dropActive;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;

    Widget row({required bool hovered}) {
      // The cursor wears the same fill as a selection: a focused Drive volume
      // is not the active volume, and an outline with no fill reads as chrome
      // rather than as the row the rotary is on.
      final marked = selected || focused || dropActive;
      final fill = marked
          ? librarySelectedRowColor(theme)
          : hovered
          ? colors.card
          : null;
      final content = DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          // Focused cursor / drop target gets a full outline; selected rows are
          // carried by the tint fill alone (no left accent).
          border: dropActive || focused
              ? Border.all(color: colors.primary, width: 2)
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(indented ? 28 : 12, 0, 12, 0),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 12),
              ] else if (icon != null) ...[
                Icon(
                  icon,
                  size: 20,
                  color: marked
                      ? colors.selectionForeground
                      : colors.mutedForeground,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (narrow
                                  ? theme.typography.body.md
                                  : theme.typography.body.sm)
                              .copyWith(
                                color: marked
                                    ? colors.selectionForeground
                                    : colors.foreground,
                                fontWeight: FontWeight.w500,
                              ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xs.copyWith(
                          color: marked
                              ? colors.selectionForeground.withValues(
                                  alpha: 0.75,
                                )
                              : colors.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      );
      return height == null
          ? content
          : SizedBox(height: height, child: content);
    }

    // The sidebar's cursor can move onto rows past the viewport, so a row that
    // takes the cursor brings itself into view.
    return _ScrollFocusedIntoView(
      focused: focused,
      child: onPress == null
          ? row(hovered: false)
          : MTappable(
              selected: selected,
              onPress: onPress,
              builder: (context, state) => row(hovered: state.hovered),
            ),
    );
  }
}

/// Scrolls its child into view when [focused] turns on, so a cursor that moves
/// off the visible rows (a rotary step in a long sidebar list) is not lost.
///
/// One step at a time the newly focused row is adjacent to the one that had the
/// cursor, so it is already laid out and a single [Scrollable.ensureVisible]
/// reaches it — no fixed row extent to keep in step with the two row layouts.
class _ScrollFocusedIntoView extends StatefulWidget {
  const new({required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  State<_ScrollFocusedIntoView> createState() => _ScrollFocusedIntoViewState();
}

class _ScrollFocusedIntoViewState extends State<_ScrollFocusedIntoView> {
  @override
  void didUpdateWidget(_ScrollFocusedIntoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focused && !oldWidget.focused) {
      // After this frame's layout: the row is in the tree by then.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // The cursor may already have stepped off this row in the meantime —
        // scrolling it in would be churn for a row nobody is looking at.
        if (!mounted || !widget.focused) {
          return;
        }
        // A wheel glide still ticking would pull the row back out of view.
        cancelSilkyGlideFor(context);
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 120),
          alignment: 0.5,
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
