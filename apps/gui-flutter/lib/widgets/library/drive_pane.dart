import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/folder_path.dart';
import 'package:gui_flutter/core/utils/scroll_physics.dart';
import 'package:gui_flutter/core/utils/silky_scroll_glide.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/fs_browser.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/library/library_nav_row.dart';
import 'package:gui_flutter/widgets/library/library_source_header.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silky_scroll/silky_scroll.dart';

/// Drive sidebar: volume list, then browse select + folder tree (Tauri drive pane).
class DrivePane extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<DrivePane> createState() => _DrivePaneState();
}

class _DrivePaneState extends ConsumerState<DrivePane> {
  var _pickerOpen = false;

  /// Let a thumb or row press stop an in-flight wheel glide.
  final _folderScrollKey = GlobalKey();
  final _volumeScrollKey = GlobalKey();

  void _openPath(String path) {
    setState(() => _pickerOpen = false);
    ref.read(driveCurrentPathProvider.notifier).set(path);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final volumes = ref.watch(driveVolumesProvider);
    final currentPath = ref.watch(driveCurrentPathProvider);
    final listing = ref.watch(driveListingProvider);
    final selectedVolume = ref.watch(driveActiveVolumeProvider);
    // The tree row the browse rotary is on, marked only while the sidebar owns
    // focus (the same rule as the other sidebar tabs).
    final focusedPath =
        ref.watch(libraryFocusZoneProvider) == LibraryFocusZone.sidebar
        ? ref.watch(driveTreeFocusedPathProvider)
        : null;
    // Pressing a row moves the cursor onto that row, so the marker follows the
    // pointer here as it does in the other panes, and parks focus on the
    // sidebar. On a narrow surface the press is a page change instead: focus
    // goes to the content page that shows the folder.
    void pressPath(String path) {
      ref.read(driveTreeCursorProvider.notifier).set(path);
      _openPath(path);
      if (LibraryLayoutScope.maybeOf(context)?.narrow ?? false) {
        ref
            .read(libraryFocusZoneProvider.notifier)
            .set(LibraryFocusZone.trackList);
        ref
            .read(libraryNarrowPageProvider.notifier)
            .set(LibraryNarrowPage.content);
      } else {
        ref
            .read(libraryFocusZoneProvider.notifier)
            .set(LibraryFocusZone.sidebar);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LibrarySourceHeader(title: 'Drive'),
        if (currentPath != null)
          SizedBox(
            height: narrow ? 60 : 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: _VolumeSelectButton(
                  volume: selectedVolume,
                  open: _pickerOpen,
                  narrow: narrow,
                  onToggle: () => setState(() => _pickerOpen = !_pickerOpen),
                ),
              ),
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              if (currentPath == null)
                volumes.when(
                  loading: () => const Center(child: MLoader()),
                  error: (e, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'Volumes error: $e',
                      style: theme.typography.body.sm.copyWith(
                        color: colors.destructive,
                      ),
                    ),
                  ),
                  data: (items) => _VolumeList(
                    volumes: items,
                    onSelect: pressPath,
                    focusedPath: focusedPath,
                    emptyColor: colors.mutedForeground,
                    style: theme.typography.body.sm,
                    scrollKey: _volumeScrollKey,
                    narrow: narrow,
                  ),
                )
              else
                listing.when(
                  loading: () => const Center(child: MLoader()),
                  error: (e, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'Browse error: $e',
                      style: theme.typography.body.sm.copyWith(
                        color: colors.destructive,
                      ),
                    ),
                  ),
                  data: (dir) {
                    if (dir == null) {
                      return const SizedBox.shrink();
                    }
                    final currentName = selectedVolume?.path == dir.path
                        ? (selectedVolume?.name ?? dir.path)
                        : folderDisplayName(dir.path);
                    final parentOpenable = driveParentInVolume(
                      dir.parent,
                      selectedVolume,
                    );
                    return _GlideList(
                      key: const ValueKey('drive-folder-list'),
                      scrollKey: _folderScrollKey,
                      children: [
                        LibraryNavRow(
                          title: currentName,
                          icon: LucideIcons.folder,
                          height: narrow ? 60 : 44,
                          selected: true,
                          trailing: parentOpenable
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.arrowUp,
                                      size: 18,
                                      color: colors.selectionForeground,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Up',
                                      style: theme.typography.body.sm.copyWith(
                                        color: colors.selectionForeground,
                                      ),
                                    ),
                                  ],
                                )
                              : null,
                          // The "up" row is the current folder, so it already
                          // carries the selection fill; the cursor adds the
                          // outline, exactly as it does in the other panes.
                          // A volume root has no parent row, and a `null`
                          // focused path must not match one.
                          focused: parentOpenable && focusedPath == dir.parent,
                          onPress: parentOpenable
                              // Same contract as a subfolder press: park focus
                              // on the sidebar and move the cursor onto the
                              // parent row, or the next step starts from a row
                              // the user never pressed.
                              ? () => pressPath(dir.parent!)
                              : null,
                        ),
                        if (dir.directories.isEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(28, 8, 12, 8),
                            child: Text(
                              'No subfolders here.',
                              style: theme.typography.body.sm.copyWith(
                                color: colors.mutedForeground,
                              ),
                            ),
                          )
                        else
                          for (final d in dir.directories)
                            LibraryNavRow(
                              title: d.name,
                              icon: LucideIcons.folder,
                              height: narrow ? 60 : 44,
                              indented: true,
                              focused: focusedPath == d.path,
                              onPress: () => pressPath(d.path),
                            ),
                      ],
                    );
                  },
                ),
              if (_pickerOpen && currentPath != null)
                volumes.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (items) => _VolumeDropdown(
                    volumes: items,
                    selectedPath: selectedVolume?.path,
                    narrow: narrow,
                    onSelect: _openPath,
                    onDismiss: () => setState(() => _pickerOpen = false),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// In-tree dropdown (no Overlay/FPortal — those freeze GTK on Linux).
class _VolumeSelectButton extends StatelessWidget {
  const new({
    required this.volume,
    required this.open,
    required this.narrow,
    required this.onToggle,
  });

  final FsVolumeInfo? volume;
  final bool open;
  final bool narrow;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final visualHeight = narrow ? 44.0 : 36.0;
    return MTappable(
      semanticsLabel: 'Select drive',
      selected: open,
      onPress: onToggle,
      builder: (context, state) {
        final focused = state.focused && !state.disabled;
        return SizedBox(
          height: 48,
          child: Center(
            child: SizedBox(
              width: double.infinity,
              height: visualHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: theme.style.borderRadius.pill,
                  border: Border.all(
                    color: focused ? colors.primary : colors.border,
                    width: focused ? 2 : theme.style.borderWidth,
                  ),
                  color: state.hovered || open
                      ? Color.alphaBlend(theme.hoverWash, colors.background)
                      : colors.background,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Icon(
                        volume?.isRemovable == true
                            ? LucideIcons.usb
                            : LucideIcons.hardDrive,
                        size: narrow ? 20 : 18,
                        color: colors.mutedForeground,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          volume?.name ?? 'Select drive',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (narrow
                                      ? theme.typography.body.md
                                      : theme.typography.body.sm)
                                  .copyWith(color: colors.foreground),
                        ),
                      ),
                      Icon(
                        open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 18,
                        color: colors.mutedForeground,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VolumeDropdown extends StatelessWidget {
  const new({
    required this.volumes,
    required this.selectedPath,
    required this.narrow,
    required this.onSelect,
    required this.onDismiss,
  });

  final List<FsVolumeInfo> volumes;
  final String? selectedPath;
  final bool narrow;
  final ValueChanged<String> onSelect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: theme.style.borderRadius.md,
            border: Border.all(color: colors.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final v in volumes)
                  LibraryNavRow(
                    title: v.name,
                    subtitle: v.path,
                    height: narrow ? 60 : 44,
                    icon: v.isRemovable
                        ? LucideIcons.usb
                        : LucideIcons.hardDrive,
                    selected: v.path == selectedPath,
                    onPress: () => onSelect(v.path),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: MTappable.child(
            semanticsLabel: 'Dismiss drive picker',
            onPress: onDismiss,
            child: const ColoredBox(color: Color(0x00000000)),
          ),
        ),
      ],
    );
  }
}

class _VolumeList extends StatelessWidget {
  const new({
    required this.volumes,
    required this.onSelect,
    required this.focusedPath,
    required this.emptyColor,
    required this.style,
    required this.scrollKey,
    required this.narrow,
  });

  final List<FsVolumeInfo> volumes;
  final ValueChanged<String> onSelect;

  /// Path of the row the browse rotary is on, when the sidebar owns focus.
  final String? focusedPath;
  final Color emptyColor;
  final TextStyle style;
  final bool narrow;

  /// Lets a thumb or row press stop an in-flight wheel glide.
  final GlobalKey scrollKey;

  @override
  Widget build(BuildContext context) {
    if (volumes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Text(
          'No drives found.',
          style: style.copyWith(color: emptyColor),
        ),
      );
    }
    return _GlideList(
      key: const ValueKey('drive-volume-list'),
      scrollKey: scrollKey,
      children: [
        for (final v in volumes)
          LibraryNavRow(
            title: v.name,
            subtitle: v.path,
            height: narrow ? 60 : 44,
            icon: v.isRemovable ? LucideIcons.usb : LucideIcons.hardDrive,
            focused: v.path == focusedPath,
            onPress: () => onSelect(v.path),
          ),
      ],
    );
  }
}

/// The drive pane's two Silky lists share one glide configuration.
class _GlideList extends StatelessWidget {
  const new({required this.scrollKey, required this.children, super.key});

  final GlobalKey scrollKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SilkyGlideHandoff(
      scrollKey: scrollKey,
      child: SilkyListView(
        key: scrollKey,
        physics: mixarScrollPhysics(context),
        decayLogFactor: kMixarSilkyDecayLogFactor,
        blockWebOverscrollBehaviorX: kMixarSilkyBlockWebOverscrollBehaviorX,
        children: children,
      ),
    );
  }
}
