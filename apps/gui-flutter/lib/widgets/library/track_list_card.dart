import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/library/library_nav_row.dart';
import 'package:gui_flutter/widgets/library/track_list_menu_button.dart';
import 'package:gui_flutter/widgets/library/track_list_view.dart';
import 'package:gui_flutter/widgets/shell/mixar_context_menu.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One card-grid item: the same selection, context-menu, drag-to-deck and
/// dimming behaviour as the list row, in a bordered 64 px card.
class TrackListCard extends ConsumerWidget {
  const new({
    required this.index,
    required this.payloadOf,
    required this.menuBuilder,
    required this.contentBuilder,
    required this.onSelect,
    this.overlay,
    this.dimmedOf,
    super.key,
  });

  final int index;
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
        _CardActionsSlot(menuBuilder: menuBuilder),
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
    final radius = theme.style.borderRadius.xs;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: !focused
            ? theme.colors.card
            : cursorWins
            ? librarySelectedRowColor(theme)
            : libraryListCursorRowColor(theme),
        borderRadius: radius,
        border: Border.all(
          color: focused && cursorWins
              ? theme.colors.primary
              : theme.colors.border,
          width: theme.style.borderWidth,
        ),
      ),
      child: ClipRRect(borderRadius: radius, child: body),
    );
    final dimmed = dimmedOf?.call(ref) ?? false;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => onSelect(),
      child: _CardContextMenu(
        enableLongPress: !(draggable && usesLongPressRowDrag),
        menuBuilder: menuBuilder,
        child: AnimatedOpacity(
          opacity: dimmed ? kSessionPlayedRowOpacity : 1,
          duration: const Duration(milliseconds: 120),
          child: card,
        ),
      ),
    );
  }
}

class _CardActionsSlot extends StatelessWidget {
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
      width: 48,
      child: Center(
        child: TrackListMenuButton(
          menuBuilder: menuBuilder,
          enableSecondaryPress: false,
          pressWidth: 48,
        ),
      ),
    );
  }
}

class _CardContextMenu extends StatelessWidget {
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
