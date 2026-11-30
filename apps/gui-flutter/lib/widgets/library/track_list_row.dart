import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/library/track_list_menu_button.dart';
import 'package:gui_flutter/widgets/library/track_list_view.dart';
import 'package:gui_flutter/widgets/shell/mixar_context_menu.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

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
    // Both watches below only flip for the row they belong to: `focused` is
    // already narrowed with `select`, and the zone is ANDed with it here, so a
    // focus step rebuilds the cursor row rather than every visible row.
    final focused = ref.watch(
      focusedTrackRowIndexProvider.select((i) => i == index),
    );
    final cursorWins = ref.watch(
      libraryFocusZoneProvider.select(
        (zone) => focused && zone == LibraryFocusZone.trackList,
      ),
    );
    final content = contentBuilder(
      context,
      ref,
      _RowActionsSlot(menuBuilder: menuBuilder),
    );
    final stacked = overlay == null
        ? content
        : Stack(children: [content, overlay!]);
    final payload = payloadOf(ref);
    // Watch engine here so drag attaches after start without rebuilding the
    // surrounding list. The notifiers are captured during build: the callbacks
    // can fire while the row is on its way out, and a container-owned notifier
    // outlives the row where `ref` would not.
    final dragActive = ref.watch(libraryTrackDragActiveProvider.notifier);
    final drawerOpen = ref.watch(libraryDrawerOpenProvider.notifier);
    final draggable = payload != null && ref.watch(engineRunningProvider);
    final body = draggable
        ? libraryTrackDragSource(
            payload: payload,
            // Tuck the drawer away for the drag — it must never cover the deck
            // being dropped on — and close it when the drag ends. The tuck is
            // *not* released here: `MixerPage` holds it until the drawer is
            // next opened, because un-tucking during the close drags the panel
            // back into view mid-animation.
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
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: kTrackRowHorizontalPadding,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?reorderHandle,
            Expanded(child: body),
          ],
        ),
      ),
    );
    final dimmed = dimmedOf?.call(ref) ?? false;
    // Pointer-down (not tap): super_dnd's drag recognizer often wins the
    // gesture arena, so a tap handler never fires on a drag. Any button
    // selects, so the pressed row is the one highlighted as it is dragged and
    // the one a controller "load focused row" command acts on.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => onSelect(),
      child: _RowContextMenu(
        // On a touch host the long press is what arms the row's drag, so it
        // cannot open the menu as well: there the row's 3-dot button is the
        // menu. A row with no drag source (no payload, or the engine is not
        // running) keeps the long-press menu, since nothing else claims it.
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

/// The 3-dot actions menu, right-aligned in the reserved trailing slot.
class _RowActionsSlot extends StatelessWidget {
  const new({required this.menuBuilder});

  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    VoidCallback dismiss,
  )
  menuBuilder;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: kActionsColumnWidth,
      child: Center(
        // The row's context menu already handles secondary-press, so the
        // button only owns the primary toggle.
        child: TrackListMenuButton(
          menuBuilder: menuBuilder,
          enableSecondaryPress: false,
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
