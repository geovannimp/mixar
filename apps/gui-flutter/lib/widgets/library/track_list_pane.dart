import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/collection_actions.dart';
import 'package:gui_flutter/core/utils/folder_path.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/library_row_fields.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/artwork_cache.dart';
import 'package:gui_flutter/providers/library/focused_load.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/analyze_collection_dialog.dart';
import 'package:gui_flutter/widgets/library/collection_actions_menu.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/library_list_message.dart';
import 'package:gui_flutter/widgets/library/library_pane_back_button.dart';
import 'package:gui_flutter/widgets/library/library_pane_toolbar.dart';
import 'package:gui_flutter/widgets/library/library_row_density_button.dart';
import 'package:gui_flutter/widgets/library/track_artwork_thumb.dart';
import 'package:gui_flutter/widgets/library/track_edit_drawer.dart';
import 'package:gui_flutter/widgets/library/track_energy_cell.dart';
import 'package:gui_flutter/widgets/library/track_list_comfortable_row.dart';
import 'package:gui_flutter/widgets/library/track_list_sort_menu.dart';
import 'package:gui_flutter/widgets/library/track_list_view.dart';
import 'package:gui_flutter/widgets/library/track_status_pills.dart';
import 'package:gui_flutter/widgets/library/track_title_line.dart';
import 'package:gui_flutter/widgets/library/trailing_meta.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Progress bar thickness, and the gap that keeps stacked per-job bars apart.
/// The vertical stride is their sum, so changing one stays consistent.
const kStatusBarHeight = 2.0;
const kStatusBarGap = 1.0;

/// Filter + sortable track list.
class TrackListPane extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TrackListPane> createState() => _TrackListPaneState();
}

class _TrackListPaneState extends ConsumerState<TrackListPane> {
  /// Persist a drop in the sortable playlist's manual order.
  ///
  /// The visible list is the filtered one, so a move under an active filter
  /// still maps onto the playlist's full membership.
  Future<void> _reorder(int oldIndex, int newIndex) async {
    final visible = ref.read(filteredTracksProvider).asData?.value;
    if (visible == null) {
      return;
    }
    try {
      await ref
          .read(collectionTracksProvider.notifier)
          .moveVisible(
            visible: visible,
            oldIndex: oldIndex,
            newIndex: newIndex,
          );
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      showMixarToast(
        context: context,
        title: Text('Could not reorder tracks: $error'),
        variant: MixarToastVariant.destructive,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final selectedId = ref.watch(activeCollectionIdProvider);
    final drive = ref.watch(librarySourceTabProvider) == LibrarySourceTab.drive;
    final drivePath = ref.watch(driveCurrentPathProvider);
    // Only read the volume while browsing a drive: in the collections tab the
    // volume list is not needed and would hit the filesystem for nothing.
    final driveVolume = drive ? ref.watch(driveActiveVolumeProvider) : null;
    // The empty state names the folder the way the sidebar does: a volume root
    // by the volume name, anything below it by its last path segment.
    String? driveFolderName;
    if (drivePath != null) {
      driveFolderName = driveVolume != null && driveVolume.path == drivePath
          ? driveVolume.name
          : folderDisplayName(drivePath);
    }
    final tracksAsync = ref.watch(libraryTableTracksProvider);
    final density = ref.watch(libraryRowDensityProvider);
    final canReorder = ref.watch(collectionReorderProvider);
    // Watched (not read): `trackRowInLibrary` reads this to derive each row's
    // payload source and menu enablement, and a drive resolution completing
    // must rebuild the rows — the dependency the old hoisted watch provided.
    final resolved = ref.watch(driveResolvedByPathProvider);
    final hasEnergy = drive
        ? resolved.asData?.value.values.any((track) => track.energy != null) ??
              false
        : ref.watch(
            collectionTracksProvider.select(
              (tracks) =>
                  tracks.asData?.value.any((track) => track.energy != null) ??
                  false,
            ),
          );
    final sortingByEnergy = ref.watch(
      librarySortProvider.select((sort) => sort.$1 == LibrarySortField.energy),
    );
    final showEnergy = hasEnergy || (!canReorder && sortingByEnergy);
    final (keyDisplayMode, keyColorMode, rowFields) = ref.watch(
      appSettingsProvider.select((settings) {
        final value = settings.maybeWhen(
          data: (s) => s,
          orElse: defaultAppSettings,
        );
        return (
          keyModeFromSettings(value.keyDisplayMode),
          keyColorModeFromSettings(value.keyColorMode),
          value.libraryRowFields,
        );
      }),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LibraryPaneToolbar(
          leading: (LibraryLayoutScope.maybeOf(context)?.narrow ?? false)
              ? const LibraryPaneBackButton()
              : null,
          hint: 'Filter tracks…',
          onChanged: (value) =>
              ref.read(trackFilterProvider.notifier).set(value),
          trailing: [
            const TrackListSortMenu(),
            const SizedBox(width: 4),
            LibraryRowDensityButton(density: density),
            // Collection actions in the topbar, mirroring the history session
            // actions menu. Hidden outside the collections tab.
            if (!drive) ...[
              const SizedBox(width: 4),
              const _ActiveCollectionActions(),
            ] else if (drivePath != null) ...[
              // The drive tab's equivalent: actions on the folder being
              // browsed, in the same place the collection menu sits.
              const SizedBox(width: 4),
              _DriveFolderActions(path: drivePath),
            ],
          ],
        ),
        if (showEnergy && (tracksAsync.asData?.value.isNotEmpty ?? false))
          Padding(
            padding: const EdgeInsetsDirectional.only(
              top: 4,
              end: kTrackRowHorizontalPadding + kActionsColumnWidth,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SizedBox(
                width: kTrackEnergyColumnWidth,
                child: Semantics(
                  header: true,
                  child: Text(
                    LibrarySortField.energy.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: !drive && selectedId == null
              ? LibraryListMessage(
                  'Select a collection',
                  color: theme.colors.mutedForeground,
                )
              : drive && drivePath == null
              ? LibraryListMessage(
                  'Select a drive or folder to browse audio files',
                  color: theme.colors.mutedForeground,
                )
              : TrackListView<LibraryTrackSummary>(
                  items: tracksAsync,
                  // Entry ids, not track ids: a sortable playlist may list the
                  // same track twice, and the reorderable list requires one
                  // unique key per row. Folder rows fall back to the track id.
                  idOf: (track) => track.entryId ?? track.id,
                  onReorder: !drive && canReorder ? _reorder : null,
                  payloadOf: _payloadOf,
                  rowBuilder: (context, ref, index, track, density, slot) =>
                      density.isCompact
                      ? _CompactRow(
                          track: track,
                          title: trackTitleLabel(track),
                          keyDisplayMode: keyDisplayMode,
                          keyColorMode: keyColorMode,
                          artSize: density.artSize,
                          actionsSlot: slot,
                          fields: rowFields,
                          showEnergy: showEnergy,
                        )
                      : TrackListComfortableRow(
                          track: track,
                          title: trackTitleLabel(track),
                          keyDisplayMode: keyDisplayMode,
                          keyColorMode: keyColorMode,
                          artSize: density.artSize,
                          actionsSlot: slot,
                          fields: rowFields,
                          showEnergy: showEnergy,
                        ),
                  emptyBuilder: (context) => LibraryListMessage(
                    drive && driveFolderName != null
                        ? 'No audio files in “$driveFolderName”'
                        : 'No tracks',
                    color: theme.colors.mutedForeground,
                  ),
                  errorBuilder: (context, e) => LibraryListMessage(
                    'Tracks error: $e',
                    color: theme.colors.destructive,
                  ),
                  extraMenuItems: trackRowExtraMenuItems,
                  overlayBuilder: (track) =>
                      _TrackStatusOverlay(trackId: track.id),
                  dimmedOf: (ref, track) => ref.watch(
                    sessionTrackDimmedProvider((track.id, track.path)),
                  ),
                  onVisibleRange: _prefetchArtwork,
                ),
        ),
      ],
    );
  }

  /// Drag payload for a track, resolving whether it is a library row or a
  /// filesystem file (drive browse).
  TrackDragPayload _payloadOf(WidgetRef ref, LibraryTrackSummary track) {
    return payloadFromListTrack(
      track,
      inLibrary: trackRowInLibrary(ref, track),
    );
  }

  /// Artwork prefetch for the visible window; row height is constant per
  /// density, so the window is plain offset arithmetic. Visible-range emits
  /// are already coalesced to once per frame in [TrackListView].
  void _prefetchArtwork(int first, int last) {
    final tracks = ref.read(libraryTableTracksProvider).asData?.value;
    if (tracks == null) {
      return;
    }
    final visible = [
      for (var i = first; i < last && i < tracks.length; i++)
        if (trackRowInLibrary(ref, tracks[i])) tracks[i].id,
    ];
    if (visible.isEmpty) {
      return;
    }
    unawaited(ref.read(artworkCacheProvider.notifier).ensureLoaded(visible));
  }
}

/// Topbar collection actions for the active collection (hidden until the
/// collections list resolves, mirroring the history toolbar behaviour of
/// showing session actions only with a session selected).
class _ActiveCollectionActions extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(activeCollectionIdProvider);
    final collections = ref.watch(collectionsProvider).asData?.value;
    LibraryCollectionSummary? active;
    if (id != null && collections != null) {
      for (final collection in collections) {
        if (collection.id == id) {
          active = collection;
          break;
        }
      }
    }
    if (active == null) {
      return const SizedBox.shrink();
    }
    return CollectionActionsMenu(collection: active);
  }
}

/// Topbar folder actions for the folder the drive pane is browsing, mirroring
/// [_ActiveCollectionActions] in the collections tab. The action is only
/// offered for folders that do not back a collection yet: one folder backs at
/// most one, and an empty menu would say nothing.
class _DriveFolderActions extends ConsumerWidget {
  const new({required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collected = ref.watch(collectedFolderPathsProvider);
    if (collected.contains(normalizeFolderPath(path))) {
      return const SizedBox.shrink();
    }
    return MixarMenuAnchor(
      dialogTitle: 'Folder actions',
      menuBuilder: (menuContext, controller) => MixarMenuBody(
        groups: [
          MixarMenuGroup(
            children: [
              MixarMenuItem(
                title: const Text('Create collection'),
                onPress: () {
                  controller.hide();
                  unawaited(createCollectionFromFolder(context, ref, path));
                },
              ),
            ],
          ),
        ],
      ),
      childBuilder: (context, controller) => AppButton.icon(
        variant: .ghost,
        semanticsLabel: 'Folder actions',
        onPress: controller.toggle,
        child: const Icon(LucideIcons.ellipsisVertical),
      ),
    );
  }
}

/// Whether a library-list row is a real library track (vs a filesystem file in
/// the drive tab), which gates its payload source and menu actions.
bool trackRowInLibrary(WidgetRef ref, LibraryTrackSummary track) {
  final tab = ref.read(librarySourceTabProvider);
  final resolved =
      ref.read(driveResolvedByPathProvider).asData?.value ?? const {};
  return trackIsInLibrary(track, tab: tab, driveResolvedByPath: resolved);
}

/// Track-row menu items (Analyze, Generate stems, Refresh, Edit), shared by
/// the library list and tests so both build the same menu.
List<Widget> trackRowExtraMenuItems(
  BuildContext context,
  WidgetRef ref,
  LibraryTrackSummary track,
  VoidCallback dismiss,
) {
  final inLibrary = trackRowInLibrary(ref, track);
  final analyzing = ref.watch(
    analyzingTrackIdsProvider.select((ids) => ids.contains(track.id)),
  );
  final stemsGenerating = ref.watch(
    stemGeneratingTrackIdsProvider.select((ids) => ids.contains(track.id)),
  );
  return [
    MixarMenuItem(
      title: Text(analyzing ? 'Analyzing…' : 'Analyze'),
      enabled: inLibrary && !analyzing,
      onPress: !inLibrary || analyzing
          ? null
          : () {
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              final dialogContext = Navigator.of(context).context;
              dismiss();
              unawaited(() async {
                final force = await showAnalyzeTrackDialog(
                  dialogContext,
                  trackName: track.displayName,
                );
                if (force == null || !dialogContext.mounted) {
                  return;
                }
                await analyzeTrackAction(container, track.id, force: force);
              }());
            },
    ),
    MixarMenuItem(
      title: Text(stemsGenerating ? 'Generating stems…' : 'Generate stems'),
      // Stems are a separate, explicit action: analysis never triggers them.
      // Safe to fire against a track that already has a cache — the worker
      // no-ops when the cache is valid.
      enabled: inLibrary && !stemsGenerating,
      onPress: !inLibrary || stemsGenerating
          ? null
          : () {
              dismiss();
              unawaited(generateStemsAction(ref, track.id));
            },
    ),
    MixarMenuItem(
      title: const Text('Refresh'),
      enabled: inLibrary,
      onPress: inLibrary
          ? () {
              dismiss();
              unawaited(refreshTrackAction(ref, track.id));
            }
          : null,
    ),
    MixarMenuItem(
      title: const Text('Edit…'),
      enabled: inLibrary,
      onPress: inLibrary
          ? () {
              // The menu's context/ref are disposed by `dismiss()`, so start
              // the async open first and hand the drawer the navigator's
              // stable context plus the app-scoped container.
              final navigator = Navigator.of(context);
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              final opening = showTrackEditDrawer(
                navigator.context,
                container,
                trackId: track.id,
              );
              dismiss();
              unawaited(opening);
            }
          : null,
    ),
  ];
}

class _CompactRow extends StatelessWidget {
  const new({
    required this.track,
    required this.title,
    required this.keyDisplayMode,
    required this.keyColorMode,
    required this.artSize,
    required this.actionsSlot,
    required this.fields,
    required this.showEnergy,
  });

  final LibraryTrackSummary track;
  final String title;
  final KeyDisplayMode keyDisplayMode;
  final KeyColorMode keyColorMode;
  final double artSize;
  final Widget actionsSlot;

  /// Visible metadata fields in saved order. Compact rows have no pill row,
  /// so only the trailing toggles (length, rating, colour, BPM, key) apply.
  final List<LibraryRowFieldSetting> fields;
  final bool showEnergy;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final textStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.foreground,
    );
    final durationMs =
        libraryRowFieldShown(fields, LibraryRowFieldSetting.duration)
        ? track.durationMs
        : null;
    final bpm = libraryRowFieldShown(fields, LibraryRowFieldSetting.bpm)
        ? track.bpm
        : null;
    final rawKey = libraryRowFieldShown(fields, LibraryRowFieldSetting.key)
        ? track.key ?? ''
        : '';
    final rating = libraryRowFieldShown(fields, LibraryRowFieldSetting.rating)
        ? track.rating
        : null;
    final colorLabel =
        libraryRowFieldShown(fields, LibraryRowFieldSetting.color)
        ? track.colorLabel
        : null;
    final energyWidth = showEnergy ? kTrackEnergyColumnWidth : 0.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final metaWidth = trailingMetaWidth(
          constraints.maxWidth - energyWidth,
          artSize + kArtworkGap,
          // Compact has no metadata pills, so the trailing group carries
          // the length too and must reserve room for it — but only for the
          // fields the user shows that this track has a value for.
          natural: trailingMetaNaturalWidth(
            duration: formatTrackDuration(durationMs).isNotEmpty,
            rating: trackShowsRating(rating),
            color: trackShowsColorLabel(colorLabel),
            bpm: bpm != null,
            key: rawKey.isNotEmpty,
          ),
        );
        // Status sits immediately left of TrailingMeta (not inside the title
        // Expanded), capped so long labels ellipsize without eating the title.
        final statusMax =
            (constraints.maxWidth -
                    artSize -
                    kArtworkGap -
                    metaWidth -
                    energyWidth -
                    kActionsColumnWidth -
                    kMinTitleWidth)
                .clamp(0.0, double.infinity);
        return Row(
          children: [
            TrackArtworkThumb(trackId: track.id, size: artSize),
            const SizedBox(width: kArtworkGap),
            Expanded(
              // Same identity line as the comfortable row: title, bullet,
              // artist — so both densities name the track the same way.
              child: TrackTitleLine(
                title: title,
                artist: track.artist ?? '',
                titleStyle: textStyle,
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: statusMax),
              child: TrackStatusPills(trackId: track.id),
            ),
            // maxWidth budget only — force-width left a gap before actions.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: metaWidth),
              child: TrailingMeta(
                bpm: bpm,
                rawKey: rawKey,
                keyDisplayMode: keyDisplayMode,
                keyColorMode: keyColorMode,
                durationMs: durationMs,
                rating: rating,
                colorLabel: colorLabel,
              ),
            ),
            if (showEnergy) TrackEnergyCell(energy: track.energy),
            actionsSlot,
          ],
        );
      },
    );
  }
}

/// Progress bars only — pills live in the row via `_TrackStatusPills`.
///
/// Lives as a row overlay so a progress tick rebuilds the bars without the
/// whole list, and so bars can paint flush on the row bottom edge.
class _TrackStatusOverlay extends ConsumerWidget {
  const new({required this.trackId});

  final String trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs =
        ref.watch(trackProgressProvider.select((byId) => byId[trackId])) ??
        const <TrackProgressInfo>[];
    final analyzing = ref.watch(
      analyzingTrackIdsProvider.select((ids) => ids.contains(trackId)),
    );
    final stemsGenerating = ref.watch(
      stemGeneratingTrackIdsProvider.select((ids) => ids.contains(trackId)),
    );
    final infos = trackStatusInfos(
      jobs: jobs,
      analyzing: analyzing,
      stemsGenerating: stemsGenerating,
    );
    if (infos.isEmpty) {
      return const SizedBox.shrink();
    }
    final fractions = [for (final info in infos) ?info.fraction];
    if (fractions.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = context.theme;
    // Decorative only. Without this the bar's ColoredBox is the topmost hit
    // target, so Stack hit testing stops there and the row's pointer-down
    // selection and drag-to-deck never fire.
    return IgnorePointer(
      child: Stack(
        children: [
          // One bar per job that reported a fraction, stacked in pill order.
          // The ordinal counts rendered bars, not entries in `infos`: a lane
          // with no fraction draws nothing, and counting it would leave a
          // spurious stride gap under the first real bar.
          for (var i = 0; i < fractions.length; i++)
            Positioned(
              left: 0,
              right: 0,
              bottom: i * (kStatusBarHeight + kStatusBarGap),
              child: SizedBox(
                height: kStatusBarHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: theme.colors.primaryTint),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: fractions[i].clamp(0.0, 1.0),
                      child: SizedBox.expand(
                        child: ColoredBox(color: theme.colors.primary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
