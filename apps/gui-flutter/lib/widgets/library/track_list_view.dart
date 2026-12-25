import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/deck_load.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/library_list_message.dart';
import 'package:gui_flutter/widgets/library/library_list_surface.dart';
import 'package:gui_flutter/widgets/library/track_list_row.dart';
import 'package:gui_flutter/widgets/library/track_reorder_handle.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_label.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_segments.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:silky_scroll/silky_scroll.dart';

/// Opacity applied to rows already committed in the open history session.
const kSessionPlayedRowOpacity = 0.3;

/// The one list every place that shows tracks renders through — the library
/// list and the history detail list (and anything added later).
///
/// It owns the shared behaviors: selection, keyboard navigation, drag-to-deck,
/// the row actions menu, scroll-into-view and the artwork-window hook. Call
/// sites own their row *content* via [rowBuilder] and their source-specific
/// menu items via [extraMenuItems], so behaviors cannot drift between places.
class TrackListView<T> extends ConsumerStatefulWidget {
  const new({
    required this.items,
    required this.idOf,
    required this.payloadOf,
    required this.rowBuilder,
    required this.emptyBuilder,
    this.skipLoadingOnReload = false,
    this.extraMenuItems,
    this.overlayBuilder,
    this.dimmedOf,
    this.onVisibleRange,
    this.errorBuilder,
    this.onReorder,
    this.density,
    super.key,
  });

  /// Rows to render. Loading / error / empty states are handled here.
  final AsyncValue<List<T>> items;

  /// Stable row identity, used for keys and to pin the focused row across a
  /// re-sort or filter change.
  final String Function(T item) idOf;

  /// Drag payload for a row. `null` disables dragging that row.
  final TrackDragPayload? Function(WidgetRef ref, T item) payloadOf;

  /// Builds a row's *content* (leading, title, pills, trailing meta). The
  /// shared interaction layers wrap it and `actionsSlot` must be placed in the
  /// row's trailing slot.
  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    int index,
    T item,
    LibraryRowDensity density,
    Widget actionsSlot,
  )
  rowBuilder;

  /// Shown when there are no rows to render.
  final Widget Function(BuildContext context) emptyBuilder;

  /// Keep rendering the previous rows while a refreshed [items] is in flight,
  /// instead of swapping to the loader. Defaults to `false` (the library list's
  /// original semantics); the history list opts in.
  final bool skipLoadingOnReload;

  /// Extra menu items appended after the shared "Load to deck" group.
  final List<Widget> Function(
    BuildContext context,
    WidgetRef ref,
    T item,
    VoidCallback dismiss,
  )?
  extraMenuItems;

  /// Per-row overlay drawn over the content (analysis / stem status).
  final Widget? Function(T item)? overlayBuilder;

  /// Whether a row is dimmed.
  final bool Function(WidgetRef ref, T item)? dimmedOf;

  /// Called with the first/last visible index, for artwork prefetch. Emitted on
  /// scroll, on new results, and when the scroll metrics change without a
  /// scroll (a window resize), so a resize prefetches the rows it reveals.
  final void Function(int first, int last)? onVisibleRange;

  /// Error state; defaults to a destructive message.
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  /// Called when a row is dropped at a new position. Non-null turns the list
  /// into a reorderable one with a grip on every row.
  final Future<void> Function(int oldIndex, int newIndex)? onReorder;

  /// Effective layout for this list. Null reads [libraryRowDensityProvider];
  /// panes pass a fallback-resolved value so Cards can fall back to Comfortable
  /// without changing the saved/session choice.
  final LibraryRowDensity? density;

  @override
  ConsumerState<TrackListView<T>> createState() => _TrackListViewState<T>();
}

class _TrackListViewState<T> extends ConsumerState<TrackListView<T>> {
  final ScrollController _scroll = ScrollController();

  /// Lets keyboard/programmatic jumps stop an in-flight wheel glide.
  final GlobalKey _silkyKey = GlobalKey();

  /// Owned explicitly so the list can hold keyboard focus without relying on
  /// `autofocus`, and so a pane can hand the node to tests.
  final FocusNode _focusNode = FocusNode();
  List<T> _items = const [];

  /// Latest requested scroll target, and whether a frame callback is already
  /// queued to service it. See [_scrollToRow].
  int? _pendingScrollIndex;
  bool _scrollScheduled = false;

  /// Current card-grid column count, updated by the grid LayoutBuilder so
  /// focus scrolling and visible-range prefetch agree with what is painted.
  int _gridColumns = 1;

  /// Coalesce scroll-listener storms to at most one visible-range emit per
  /// frame so artwork prefetch does not spam ensureLoaded.
  bool _visibleRangeScheduled = false;

  /// Track the focused row is pinned to by id, not by index. A re-sort or a
  /// filter change reorders the list underneath the focus, and without this the
  /// highlighted row would silently jump to whatever now sits at the old index.
  String? _focusedId;

  /// Captured in `initState` because `ref` is unsafe to use from `dispose`.
  FocusedTrackPayload? _focusedPayload;

  /// Focus-zone subscription, closed in `dispose` so the provider does not keep
  /// this state (and its [_focusNode]) alive after the list is gone.
  ProviderSubscription<LibraryFocusZone>? _focusZoneListen;

  /// Identifies this list as the payload owner, and the mount that owns it.
  final Object _payloadOwner = Object();

  @override
  void initState() {
    super.initState();
    _focusedPayload = ref.read(focusedTrackPayloadProvider);
    _scroll.addListener(_requestVisibleRange);
    // A focus step (rotary press) hands the keys to the pane it names: taking
    // focus for the list, and dropping it when the sidebar takes over. Manual
    // because it drives a FocusNode rather than the widget tree.
    _focusZoneListen = ref.listenManual(libraryFocusZoneProvider, (_, zone) {
      if (!mounted) {
        return;
      }
      if (zone == LibraryFocusZone.trackList) {
        _focusNode.requestFocus();
      } else {
        _focusNode.unfocus();
      }
    });
    // The first result set arrives after this widget's first build, so the row
    // count and focus pin are applied in a post-frame callback. Doing it inline
    // from `build` would mutate a provider mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncFromItems();
      }
    });
    // Narrow library pages remount this list on every navigation, so the zone
    // is already `trackList` and `_focusZoneListen` never fires for this mount.
    // `getInheritedWidgetOfExactType` (not `dependOn…`) because initState must
    // not create a dependency.
    if ((context.getInheritedWidgetOfExactType<LibraryLayoutScope>()?.narrow ??
            false) &&
        ref.read(libraryFocusZoneProvider) == LibraryFocusZone.trackList) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focusNode.hasFocus) {
          _focusNode.requestFocus();
        }
      });
    }
  }

  @override
  void didUpdateWidget(TrackListView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      // Deferred for the same reason as `initState`.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _syncFromItems();
        }
      });
    }
    if (oldWidget.density != widget.density) {
      _scrollToRow(ref.read(focusedTrackRowIndexProvider));
    }
  }

  LibraryRowDensity _readDensity() =>
      widget.density ?? ref.read(libraryRowDensityProvider);

  LibraryRowDensity _watchDensity() =>
      widget.density ?? ref.watch(libraryRowDensityProvider);

  bool get _narrow =>
      context.getInheritedWidgetOfExactType<LibraryLayoutScope>()?.narrow ??
      false;

  int _cardsColumnsFor(double width) {
    // Reserve the pane's hairline gutter (2 px) so 1641 gives the approved
    // three columns while 1280 gives two at the 320 px minimum.
    const gutter = 2.0;
    final usable = width - 16 - gutter;
    return ((usable + kLibraryCardGap) /
            (kLibraryCardMinWidth + kLibraryCardGap))
        .floor()
        .clamp(1, 999);
  }

  @override
  void dispose() {
    // Relinquish the shared payload so a controller "load focused row" after
    // this list is gone no-ops instead of loading the last highlighted row.
    // Plain field writes: a provider must not be modified during teardown.
    final holder = _focusedPayload;
    if (holder != null && identical(holder.owner, _payloadOwner)) {
      holder.owner = null;
      holder.payload = null;
    }
    _scroll.removeListener(_requestVisibleRange);
    _scroll.dispose();
    _focusZoneListen?.close();
    _focusNode.dispose();
    super.dispose();
  }

  /// Row height is constant per density, so the visible window is plain offset
  /// arithmetic. Scroll listeners and scroll-metrics notifications can fire
  /// many times per frame; coalesce to one emit with the latest window.
  /// A list without an [TrackListView.onVisibleRange] hook (history) skips all
  /// of it, so it never schedules a frame for a no-op emit.
  void _requestVisibleRange() {
    if (widget.onVisibleRange == null || _visibleRangeScheduled) {
      return;
    }
    _visibleRangeScheduled = true;
    // A metrics-only change (window resize) schedules no frame of its own, so
    // without this the post-frame callback below can wait for a frame that
    // never comes. A no-op when a frame is already pending.
    WidgetsBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleRangeScheduled = false;
      if (!mounted) {
        return;
      }
      _emitVisibleRange();
    });
  }

  /// A window resize changes the viewport dimension without any scroll, so the
  /// scroll listener never fires and rows the taller window newly reveals would
  /// keep their placeholder artwork forever.
  /// [ScrollMetricsNotification] is dispatched whenever the scroll metrics
  /// change without a scroll (that resize, a content-extent change), in a
  /// microtask after the layout that moved them.
  bool _onScrollMetricsNotification(ScrollMetricsNotification _) {
    _requestVisibleRange();
    return false;
  }

  void _emitVisibleRange() {
    if (_items.isEmpty || !_scroll.hasClients) {
      return;
    }
    final density = _readDensity();
    int first;
    int last;
    if (density.isCards) {
      final stride = kLibraryCardHeight + kLibraryCardGap;
      final row = ((_scroll.offset - 8).clamp(0.0, double.infinity) / stride)
          .floor();
      final rows = (_scroll.position.viewportDimension / stride).ceil() + 2;
      first = (row * _gridColumns).clamp(0, _items.length - 1);
      last = ((row + rows) * _gridColumns).clamp(0, _items.length);
    } else {
      final height = density.heightFor(narrow: _narrow);
      first = (_scroll.offset / height).floor().clamp(0, _items.length - 1);
      final count = (_scroll.position.viewportDimension / height).ceil() + 2;
      last = (first + count).clamp(0, _items.length);
    }
    widget.onVisibleRange?.call(first, last);
  }

  /// Take a new result set: update the row count, re-pin focus onto the
  /// previously focused row, and publish the focused payload.
  void _syncFromItems() {
    ref.read(focusedTrackRowIndexProvider.notifier).setCount(_items.length);
    _restoreFocusedId();
    _publishFocusedPayload();
    _requestVisibleRange();
  }

  void _select(int index) {
    ref.read(focusedTrackRowIndexProvider.notifier).set(index);
  }

  /// Remember which row holds focus, so a re-sort or a new filter result can
  /// put it back on that same row rather than leaving the highlight on whatever
  /// now sits at the old index.
  void _pinFocusedId(int index) {
    if (index < 0 || index >= _items.length) {
      return;
    }
    _focusedId = widget.idOf(_items[index]);
    _publishFocusedPayload();
  }

  void _restoreFocusedId() {
    final id = _focusedId;
    if (id == null || _items.isEmpty) {
      return;
    }
    final next = _items.indexWhere((item) => widget.idOf(item) == id);
    if (next < 0) {
      // The focused row was filtered out; fall back to the top rather than
      // pointing at an index that no longer means it.
      ref.read(focusedTrackRowIndexProvider.notifier).set(0);
      return;
    }
    if (next != ref.read(focusedTrackRowIndexProvider)) {
      ref.read(focusedTrackRowIndexProvider.notifier).set(next);
    }
  }

  /// Publish the focused row's payload so controller "load focused row" works
  /// for whichever list is on screen.
  void _publishFocusedPayload() {
    final holder = _focusedPayload;
    if (holder == null) {
      return;
    }
    final index = ref.read(focusedTrackRowIndexProvider);
    holder.owner = _payloadOwner;
    holder.payload = (index >= 0 && index < _items.length)
        ? widget.payloadOf(ref, _items[index])
        : null;
  }

  /// Keyboard focus movement. [delta] is null for the absolute Home/End cases,
  /// where [edge] picks which end of the list to land on. The notifier clamps,
  /// so a stale row count cannot walk focus past either end.
  void _moveFocus(int? delta, _FocusEdge edge) {
    final focus = ref.read(focusedTrackRowIndexProvider.notifier);
    if (delta != null) {
      focus.navigate(delta);
      return;
    }
    final count = _items.length;
    focus.set(
      edge == _FocusEdge.first
          ? 0
          : count == 0
          ? 0
          : count - 1,
    );
  }

  void _loadFocusedDeck(int deckId) {
    final index = ref.read(focusedTrackRowIndexProvider);
    if (index < 0 || index >= _items.length) {
      return;
    }
    final payload = widget.payloadOf(ref, _items[index]);
    if (payload == null) {
      return;
    }
    unawaited(loadPayloadToDeck(ref, deckId, payload));
  }

  /// Bring [index] into view without jumping past a row the user can still see.
  ///
  /// Deferred to the next frame: the row extent comes from the density
  /// provider, and changing it (the toolbar's density toggle) leaves the
  /// controller measuring the *old* itemExtent until the list re-lays out.
  /// Scrolling synchronously would compute the target against a stale extent
  /// and land on the wrong row.
  ///
  /// Coalesced: rapid focus moves (held arrow key) or a focus change plus a
  /// density change in one frame would otherwise queue one callback each, and
  /// every stale target would still be jumped to.
  void _scrollToRow(int index) {
    if (index < 0) {
      return;
    }
    _pendingScrollIndex = index;
    if (_scrollScheduled) {
      return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      final target = _pendingScrollIndex;
      _pendingScrollIndex = null;
      if (mounted && target != null) {
        _scrollToRowNow(target);
      }
    });
  }

  void _scrollToRowNow(int index) {
    if (!_scroll.hasClients) {
      return;
    }
    // A wheel glide can still be ticking toward its previous target; stop it
    // before jumping, or it would pull the focused row back out of view.
    cancelSilkyGlide(_silkyKey);
    final density = _readDensity();
    final position = _scroll.position;
    if (density.isCards) {
      final stride = kLibraryCardHeight + kLibraryCardGap;
      final row = index ~/ _gridColumns;
      final target = 8 + row * stride;
      if (target < position.pixels) {
        _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
      } else if (target + kLibraryCardHeight >
          position.pixels + position.viewportDimension) {
        _scroll.jumpTo(
          (target + kLibraryCardHeight - position.viewportDimension).clamp(
            0.0,
            position.maxScrollExtent,
          ),
        );
      }
      return;
    }
    final height = density.heightFor(narrow: _narrow);
    final target = index * height;
    if (target < position.pixels) {
      _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
    } else if (target + height > position.pixels + position.viewportDimension) {
      _scroll.jumpTo(
        (target + height - position.viewportDimension).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
    }
  }

  /// The list itself: a plain fixed-extent list, the reorderable variant when
  /// the caller owns a manual order, or the card grid. All paths share one row
  /// builder so selection, drag-to-deck and menu behaviour cannot drift.
  Widget _buildList(
    BuildContext context,
    List<T> items,
    LibraryRowDensity density,
    bool narrow,
  ) {
    final onReorder = widget.onReorder;
    final reorderable = onReorder != null && !density.isCards;
    Widget buildRow(BuildContext context, int index) {
      final item = items[index];
      return TrackListRow(
        key: ValueKey(widget.idOf(item)),
        index: index,
        reorderHandle: reorderable ? TrackReorderHandle(index: index) : null,
        payloadOf: (ref) => widget.payloadOf(ref, item),
        menuBuilder: (context, ref, dismiss) =>
            _menuBody(context, ref, item, dismiss),
        contentBuilder: (context, ref, actionsSlot) =>
            widget.rowBuilder(context, ref, index, item, density, actionsSlot),
        overlay: widget.overlayBuilder?.call(item),
        dimmedOf: widget.dimmedOf == null
            ? null
            : (ref) => widget.dimmedOf!(ref, item),
        onSelect: () => _selectItem(index),
      );
    }

    Widget buildCard(BuildContext context, int index) {
      final item = items[index];
      return TrackListCard(
        key: ValueKey(widget.idOf(item)),
        index: index,
        payloadOf: (ref) => widget.payloadOf(ref, item),
        menuBuilder: (context, ref, dismiss) =>
            _menuBody(context, ref, item, dismiss),
        contentBuilder: (context, ref, actionsSlot) =>
            widget.rowBuilder(context, ref, index, item, density, actionsSlot),
        overlay: widget.overlayBuilder?.call(item),
        dimmedOf: widget.dimmedOf == null
            ? null
            : (ref) => widget.dimmedOf!(ref, item),
        onSelect: () => _selectItem(index),
      );
    }

    return SilkyGlideHandoff(
      scrollKey: _silkyKey,
      child: SilkyScroll(
        key: _silkyKey,
        controller: _scroll,
        physics: mixarScrollPhysics(context),
        decayLogFactor: kMixarSilkyDecayLogFactor,
        blockWebOverscrollBehaviorX: kMixarSilkyBlockWebOverscrollBehaviorX,
        builder: (context, controller, physics, _) {
          if (density.isCards) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final columns = _cardsColumnsFor(constraints.maxWidth);
                if (columns != _gridColumns) {
                  _gridColumns = columns;
                  _requestVisibleRange();
                }
                return GridView.builder(
                  controller: controller,
                  physics: physics,
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: kLibraryCardHeight,
                    crossAxisSpacing: kLibraryCardGap,
                    mainAxisSpacing: kLibraryCardGap,
                  ),
                  itemCount: items.length,
                  itemBuilder: buildCard,
                );
              },
            );
          }
          if (!reorderable) {
            return ListView.builder(
              controller: controller,
              physics: physics,
              itemExtent: density.heightFor(narrow: narrow),
              padding: EdgeInsets.zero,
              itemCount: items.length,
              itemBuilder: buildRow,
            );
          }
          // The widgets-layer list, not Material's `ReorderableListView`: the
          // app's Material bridge is material_ui, and the Flutter list insists
          // on Flutter's own `MaterialLocalizations`. This one owns the
          // scrollable itself, so the existing controller and fixed item extent
          // still apply.
          return ReorderableList(
            controller: controller,
            physics: physics,
            itemExtent: density.heightFor(narrow: narrow),
            padding: EdgeInsets.zero,
            // Rows already paint their own card fill; a raised proxy would
            // draw a second surface over it.
            proxyDecorator: (child, index, animation) => child,
            onReorderStart: (_) => cancelSilkyGlide(_silkyKey),
            onReorderItem: (oldIndex, newIndex) =>
                unawaited(onReorder(oldIndex, newIndex)),
            itemCount: items.length,
            itemBuilder: buildRow,
          );
        },
      ),
    );
  }

  void _selectItem(int index) {
    // Clicking a row also grants the list keyboard focus, so the arrow keys
    // keep working after a press.
    _focusNode.requestFocus();
    ref.read(libraryFocusZoneProvider.notifier).set(LibraryFocusZone.trackList);
    _select(index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final density = _watchDensity();
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;

    ref.listen(focusedTrackRowIndexProvider, (_, index) {
      _scrollToRow(index);
      _pinFocusedId(index);
    });
    // A density switch changes every row's extent, so the focused row can end
    // up outside the viewport even though the offset is unchanged.
    if (widget.density == null) {
      ref.listen(libraryRowDensityProvider, (_, _) {
        _scrollToRow(ref.read(focusedTrackRowIndexProvider));
      });
    }

    return widget.items.when(
      skipLoadingOnReload: widget.skipLoadingOnReload,
      loading: () => const Center(child: MLoader()),
      error: (e, _) =>
          widget.errorBuilder?.call(context, e) ??
          LibraryListMessage('$e', color: theme.colors.destructive),
      data: (items) {
        // Assigned here too so the very first paint already has the list
        // available for focus and the visible-window hook.
        _items = items;
        if (items.isEmpty) {
          return widget.emptyBuilder(context);
        }
        // Shortcuts and Actions wrap the focusable, never the other way round:
        // key events are dispatched from the focused node *up* the focus tree,
        // so a Shortcuts widget below the focused node never sees them.
        return LibraryListSurface(
          theme: theme,
          child: RepaintBoundary(
            child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.arrowDown):
                    _MoveDownIntent(),
                SingleActivator(LogicalKeyboardKey.arrowUp): _MoveUpIntent(),
                SingleActivator(LogicalKeyboardKey.home): _MoveFirstIntent(),
                SingleActivator(LogicalKeyboardKey.end): _MoveLastIntent(),
                SingleActivator(LogicalKeyboardKey.enter): _LoadDeckAIntent(),
                SingleActivator(LogicalKeyboardKey.enter, shift: true):
                    _LoadDeckBIntent(),
              },
              child: Actions(
                actions: {
                  _MoveDownIntent: CallbackAction<_MoveDownIntent>(
                    onInvoke: (_) {
                      _moveFocus(1, _FocusEdge.first);
                      return null;
                    },
                  ),
                  _MoveUpIntent: CallbackAction<_MoveUpIntent>(
                    onInvoke: (_) {
                      _moveFocus(-1, _FocusEdge.first);
                      return null;
                    },
                  ),
                  _MoveFirstIntent: CallbackAction<_MoveFirstIntent>(
                    onInvoke: (_) {
                      _moveFocus(null, _FocusEdge.first);
                      return null;
                    },
                  ),
                  _MoveLastIntent: CallbackAction<_MoveLastIntent>(
                    onInvoke: (_) {
                      _moveFocus(null, _FocusEdge.last);
                      return null;
                    },
                  ),
                  _LoadDeckAIntent: CallbackAction<_LoadDeckAIntent>(
                    onInvoke: (_) {
                      _loadFocusedDeck(0);
                      return null;
                    },
                  ),
                  _LoadDeckBIntent: CallbackAction<_LoadDeckBIntent>(
                    onInvoke: (_) {
                      _loadFocusedDeck(1);
                      return null;
                    },
                  ),
                },
                child: Focus(
                  focusNode: _focusNode,
                  // A list has no built-in focus ring; the focused row fill is
                  // the cue. Focus is requested on row press rather than via
                  // autofocus, so typing in the filter box does not steal the
                  // arrow keys.
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: _onScrollMetricsNotification,
                    child: _buildList(context, items, density, narrow),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Shared menu body: "Load to deck" plus the caller's extra items.
  Widget _menuBody(
    BuildContext context,
    WidgetRef ref,
    T item,
    VoidCallback dismiss,
  ) {
    return buildTrackListMenuBody(
      context: context,
      ref: ref,
      payload: widget.payloadOf(ref, item),
      extras:
          widget.extraMenuItems?.call(context, ref, item, dismiss) ??
          const <Widget>[],
      dismiss: dismiss,
    );
  }
}

/// Which end of the list an absolute focus move (Home / End) targets.
enum _FocusEdge { first, last }

/// Keyboard intents for the list. Focus movement and deck load are separate
/// intent types because a `CallbackAction` resolves to one concrete type.
class _MoveUpIntent extends Intent {
  const new();
}

class _MoveDownIntent extends Intent {
  const new();
}

class _MoveFirstIntent extends Intent {
  const new();
}

class _MoveLastIntent extends Intent {
  const new();
}

class _LoadDeckAIntent extends Intent {
  const new();
}

class _LoadDeckBIntent extends Intent {
  const new();
}

/// The shared row menu body: a "Load to deck" group (engine-gated) followed by
/// the caller's [extras]. Public so panes and tests compose the same menu.
Widget buildTrackListMenuBody({
  required BuildContext context,
  required WidgetRef ref,
  required TrackDragPayload? payload,
  required List<Widget> extras,
  required VoidCallback dismiss,
}) {
  final engineRunning = ref.watch(engineRunningProvider);
  final deckCount = ref.watch(
    appSettingsProvider.select((settings) => settings.value?.numDecks ?? 2),
  );
  void load(int deckId) {
    if (payload == null) {
      return;
    }
    unawaited(loadPayloadToDeck(ref, deckId, payload));
  }

  Color deckLabelColor(int deckId) =>
      deckInk(deckAccentFor(deckId)!, context.theme.colors.brightness);

  const deckLabels = ['A', 'B', 'C', 'D'];
  return MixarMenuBody(
    groups: [
      MixarMenuGroup(
        children: [
          const MixarMenuLabel(child: Text('Load to deck')),
          MixarMenuSegments(
            segments: [
              for (var deckId = 0; deckId < deckCount; deckId++)
                MixarMenuSegment(
                  label: deckLabels[deckId],
                  color: deckLabelColor(deckId),
                  semanticsLabel: 'Load to ${deckLabels[deckId]}',
                  onPress: engineRunning && payload != null
                      ? () {
                          dismiss();
                          load(deckId);
                        }
                      : null,
                ),
            ],
          ),
        ],
      ),
      if (extras.isNotEmpty) MixarMenuGroup(children: extras),
    ],
  );
}
