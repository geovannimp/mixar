import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Sort field + direction, as one pill next to the filter.
///
/// One click selects a field (ascending); another click on the active field
/// flips direction, like a table column header.
class TrackListSortMenu extends ConsumerWidget {
  const new({this.height = 36, super.key});

  /// Visual pill height: 36 in the dock, 40 in a narrow content band.
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final (field, ascending) = ref.watch(librarySortProvider);
    final sortable = ref.watch(activeCollectionSortableProvider);
    final manual = ref.watch(playlistManualOrderProvider);

    Widget sortItem({
      required String label,
      required bool active,
      required VoidCallback onPress,
      IconData? icon,
    }) {
      return MixarMenuItem(
        // `title`, not `child`: `child` skips the row padding.
        title: Row(
          children: [
            Expanded(
              // One line per row: a wrapped label doubles the row height and
              // breaks the menu's rhythm.
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active
                      ? theme.colors.primary
                      : theme.colors.foreground,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (active && icon != null)
              Icon(icon, size: 14, color: theme.colors.primary),
          ],
        ),
        onPress: onPress,
        selected: active,
      );
    }

    return MixarMenuAnchor(
      dialogTitle: 'Sort tracks',
      // Field labels are short, but keep headroom so an arrow + accent row
      // never wraps under body.sm.
      minWidth: 160,
      menuBuilder: (context, handle) => MixarMenuBody(
        groups: [
          if (sortable)
            MixarMenuGroup(
              children: [
                sortItem(
                  label: 'Manual order',
                  active: manual,
                  icon: LucideIcons.check,
                  onPress: () {
                    handle.hide();
                    ref
                        .read(playlistManualOrderProvider.notifier)
                        .setManual(manual: true);
                  },
                ),
              ],
            ),
          MixarMenuGroup(
            children: [
              for (final option in LibrarySortField.values)
                sortItem(
                  label: option.label,
                  active: !manual && option == field,
                  // Points the way the list reads: A→Z / low→high is ↓.
                  icon: ascending ? LucideIcons.arrowDown : LucideIcons.arrowUp,
                  onPress: () {
                    handle.hide();
                    ref.read(librarySortProvider.notifier).select(option);
                  },
                ),
            ],
          ),
        ],
      ),
      childBuilder: (context, handle) => ConstrainedBox(
        // Content-sized by default, capped when the pane is narrow.
        constraints: const BoxConstraints(maxWidth: 140),
        child: MTappable(
          onPress: handle.toggle,
          semanticsLabel: 'Sort tracks',
          builder: (context, state) {
            final focused = state.focused && !state.disabled;
            final fill = state.hovered || state.pressed
                ? Color.alphaBlend(theme.hoverWash, theme.colors.card)
                : theme.colors.card;
            return SizedBox(
              height: 48,
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: SizedBox(
                  height: height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: theme.style.borderRadius.pill,
                      border: Border.all(
                        color: focused
                            ? theme.colors.primary
                            : theme.colors.border,
                        width: focused ? 2 : theme.style.borderWidth,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            // The toolbar button is width-capped, so it keeps
                            // the short form; the menu spells out "Manual order".
                            manual ? 'Manual' : field.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.body.sm.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            // Manual order has no direction to point: the grip
                            // says the order is the playlist's own.
                            manual
                                ? LucideIcons.gripVertical
                                : ascending
                                ? LucideIcons.arrowDown
                                : LucideIcons.arrowUp,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
