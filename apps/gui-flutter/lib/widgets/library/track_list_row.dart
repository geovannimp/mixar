import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/track_list_menu_button.dart';
import 'package:gui_flutter/widgets/library/track_list_view.dart';
import 'package:gui_flutter/widgets/shell/mixar_context_menu.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

export 'track_list_card.dart' show TrackListCard;

/// One list row: selection fill, right-click menu, drag-to-deck and dimming.
///
/// Public and non-generic so tests (and future panes) can find it by type. The
/// owning [TrackListView] supplies the content and menu via builders.
class TrackListRow extends ConsumerWidget {
  const new({
    required this.index,
    required this.payloadOf,
    required this.menuBuilder,
    required this.contentBuilder,
    required this.onSelect,
    this.overlay,
    this.dimmedOf,
    this.reorderHandle,
    super.key,
  });

  final int index;

  /// Grip that arms list reordering, when the list is a sortable playlist.
  ///
  /// It sits beside the deck drag source, not inside it: dragging the body
  /// loads a deck, dragging the grip moves the row.
  final Widget? reorderHandle;
  final TrackDragPayload? Function(WidgetRef ref) payloadOf;
  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    VoidCallback dismiss,
  )
  menuBuilder;
  final Widget Function(BuildContext context, WidgetRef ref, Widget actionsSlot)
  contentBuilder;
  final Widget? overlay;
  final bool Function(WidgetRef ref)? dimmedOf;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    // Both watches below only flip for the row they belong to.
    final focused = ref.watch(
      focusedTrackRowIndexProvider.select((i) => i == index),
    );
    final cursorWins = ref.watch(
      libraryFocusZoneProvider.select(
        (zone) => focused && zone == LibraryFocusZone.trackList,
      ),
    );
    final content = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: contentBuilder(
        context,
        ref,
        _RowActionsSlot(
          menuBuilder: menuBuilder,
          width: trackActionsColumnWidth(narrow),
        ),
      ),
    );
    final stacked = overlay == null
        ? content
        : MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Stack(children: [content, overlay!]),
          );
    final payload = payloadOf(ref);
    final dragActive = ref.watch(libraryTrackDragActiveProvider.notifier);
    final drawerOpen = ref.watch(libraryDrawerOpenProvider.notifier);
    final draggable = payload != null && ref.watch(engineRunningProvider);
    final body = draggable
        ? libraryTrackDragSource(
            payload: payload,
            onDragStart: dragActive.begin,
            onDragEnd: () => drawerOpen.set(false),
            child: stacked,
          )
        : stacked;
    final row = DecoratedBox(
      decoration: BoxDecoration(
        color: !focused
            ? theme.colors.card
            : cursorWins
            ? libraryListSelectedRowColor(theme)
            : libraryListCursorRowColor(theme),
        border: focused
            ? null
            : Border(
                bottom: BorderSide(
                  color: theme.colors.border,
                  width: theme.style.borderWidth,
                ),
              ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: kTrackRowHorizontalPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (reorderHandle != null) ...[
              reorderHandle!,
              const SizedBox(width: kRowGutter),
            ],
            Expanded(child: body),
          ],
        ),
      ),
    );
    final dimmed = dimmedOf?.call(ref) ?? false;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => onSelect(),
      child: _RowContextMenu(
        enableLongPress: !(draggable && usesLongPressRowDrag),
        menuBuilder: menuBuilder,
        child: AnimatedOpacity(
          opacity: dimmed ? kSessionPlayedRowOpacity : 1,
          duration: const Duration(milliseconds: 120),
          child: row,
        ),
      ),
    );
  }
}

/// The 3-dot actions menu, centred in the reserved trailing slot.
class _RowActionsSlot extends StatelessWidget {
  const new({required this.menuBuilder, required this.width});

  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    VoidCallback dismiss,
  )
  menuBuilder;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Center(
        child: TrackListMenuButton(
          menuBuilder: menuBuilder,
          enableSecondaryPress: false,
          pressWidth: width,
        ),
      ),
    );
  }
}

/// Right-click / long-press menu wrapper. The menu body is built lazily so its
/// `ref.watch`es only run while it is open.
class _RowContextMenu extends StatelessWidget {
  const new({
    required this.menuBuilder,
    required this.child,
    this.enableLongPress = true,
  });

  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    VoidCallback dismiss,
  )
  menuBuilder;
  final Widget child;

  /// Whether a long press opens the menu. False on a touch host row whose
  /// press arms a drag instead — the two cannot share one gesture.
  final bool enableLongPress;

  @override
  Widget build(BuildContext context) {
    return MixarContextMenu(
      menuBuilder: (context, handle) => Consumer(
        builder: (context, ref, _) => menuBuilder(context, ref, handle.hide),
      ),
      childBuilder: (context, handle) => GestureDetector(
        onSecondaryTapDown: (details) => handle.showAt(details.globalPosition),
        onLongPressStart: enableLongPress
            ? (details) => handle.showAt(details.globalPosition)
            : null,
        child: child,
      ),
    );
  }
}
