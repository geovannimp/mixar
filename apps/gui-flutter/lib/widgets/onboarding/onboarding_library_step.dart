import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/android_media_access.dart';
import 'package:gui_flutter/core/utils/collection_actions.dart';
import 'package:gui_flutter/core/utils/library_import_actions.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/onboarding/onboarding_providers.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _LibraryTarget { mixxx, rekordbox, folder }

/// Step 4: point Mixar at music, or import a library another DJ app already
/// built. Everything goes through the library transport, so it works before
/// the engine exists — first run and a replay both.
class OnboardingLibraryStep extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OnboardingLibraryStep> createState() =>
      _OnboardingLibraryStepState();
}

class _OnboardingLibraryStepState extends ConsumerState<OnboardingLibraryStep> {
  _LibraryTarget? _busyTarget;

  bool get _busy => _busyTarget != null;

  Future<void> _runImport(_LibraryTarget target, String dbPath) async {
    if (_busy) {
      return;
    }
    setState(() => _busyTarget = target);
    try {
      if (!mounted) {
        return;
      }
      final LibraryImportOutcome outcome;
      if (target == _LibraryTarget.mixxx) {
        outcome = await runMixxxLibraryImport(
          context: context,
          ref: ref,
          dbPath: dbPath,
        );
      } else if (target == _LibraryTarget.rekordbox) {
        outcome = await runRekordboxLibraryImport(
          context: context,
          ref: ref,
          dbPath: dbPath,
        );
      } else {
        outcome = LibraryImportOutcome.failed;
      }
      if (!mounted) {
        return;
      }
      if (outcome == LibraryImportOutcome.completed) {
        ref
            .read(onboardingLibraryProgressProvider.notifier)
            .markImported(
              target == _LibraryTarget.mixxx
                  ? OnboardingLibraryImport.mixxx
                  : OnboardingLibraryImport.rekordbox,
            );
      }
    } finally {
      if (mounted) {
        setState(() => _busyTarget = null);
      }
    }
  }

  Future<void> _chooseFolder() async {
    // One import at a time: permission prompt and picker are both async, and a
    // second tap would open a second permission request the host rejects.
    if (_busy) {
      return;
    }
    setState(() => _busyTarget = _LibraryTarget.folder);
    final l10n = AppLocalizations.of(context)!;
    try {
      // Ask before the picker: without the Android media permission the host
      // scan cannot see the files, so the folder would import as empty.
      if (!await ensureAudioReadAccess()) {
        _showAddFolderFailure(Text(l10n.libraryAudioAccessDenied));
        return;
      }
      final picker = ref.read(directoryPickerProvider);
      final path = await picker(
        dialogTitle: l10n.onboardingLibraryChooseFolder,
      );
      if (path == null || !mounted) {
        return;
      }
      final library = await ref.read(libraryTransportProvider.future);
      // No name: the host derives the collection name from the folder.
      final result = await library.addFolderCollection(
        folderPath: path,
        scanFolderTree: true,
      );
      // The import can outlive the step (skip, back, or finish mid-scan), and
      // `ref` throws once the state is disposed.
      if (!mounted) {
        return;
      }
      // On a replay the mixer's providers are already alive, so the sidebar
      // would keep showing the old counts without this.
      refreshCollectionViews(ref);
      // A folder scan that matched tracks counts as added, including one whose
      // files were all skipped as duplicates; only a truly empty or unreadable
      // scan is a failure.
      final currentL10n = AppLocalizations.of(context)!;
      final notice = folderImportNotice(currentL10n, result);
      final imported = folderImportFoundTracks(result);
      if (imported) {
        ref
            .read(onboardingLibraryProgressProvider.notifier)
            .markAddedFolder(result.collection.name);
      }
      showMixarToast(
        context: context,
        title: Text(
          imported
              ? currentL10n.onboardingLibraryFolderAdded
              : currentL10n.onboardingLibraryFolderFailed,
        ),
        description: notice == null ? null : Text(notice.message),
        // Unreadable files are an error even when the rest of the folder
        // imported; an empty folder is a failure, not an error.
        variant: (notice?.isError ?? false)
            ? MixarToastVariant.destructive
            : imported
            ? MixarToastVariant.success
            : MixarToastVariant.destructive,
      );
    } on Object catch (e) {
      _showAddFolderFailure(Text('$e'));
    } finally {
      if (mounted) {
        setState(() => _busyTarget = null);
      }
    }
  }

  /// Destructive toast for anything that kept a folder from being added.
  void _showAddFolderFailure(Widget description) {
    if (!mounted) {
      return;
    }
    showMixarToast(
      context: context,
      title: Text(AppLocalizations.of(context)!.onboardingLibraryFolderFailed),
      description: description,
      variant: MixarToastVariant.destructive,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.theme;
    final layout = context.onboardingLayout;
    final libraryProgress = ref.watch(onboardingLibraryProgressProvider);
    // Probe both libraries as settings does. Evaluate each independently so one
    // found library is usable while the other probe is still running or failed;
    // a probe that is still running or failed knows nothing yet, so never claim
    // a library is missing then.
    final mixxxProbe = ref.watch(mixxxDatabasePathProvider);
    final rekordboxProbe = ref.watch(rekordboxDatabasePathProvider);
    final mixxxResolved =
        mixxxProbe.hasValue && !mixxxProbe.isLoading && !mixxxProbe.hasError;
    final rekordboxResolved =
        rekordboxProbe.hasValue &&
        !rekordboxProbe.isLoading &&
        !rekordboxProbe.hasError;
    final mixxx = mixxxResolved ? mixxxProbe.asData?.value : null;
    final rekordbox = rekordboxResolved ? rekordboxProbe.asData?.value : null;
    final found = mixxx != null || rekordbox != null;
    final busy = _busy;

    // Only show the generic "not found" line once both probes settled cleanly
    // and at least one of them found nothing.
    final bothResolved = mixxxResolved && rekordboxResolved;
    final missingCopy = bothResolved && (mixxx == null || rekordbox == null)
        ? l10n.onboardingLibraryNotFound
        : null;
    final missingNote = missingCopy == null
        ? null
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Text(
              missingCopy,
              textAlign: TextAlign.center,
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.mutedForeground,
                height: 1.5,
              ),
            ),
          );

    final title = found
        ? l10n.onboardingLibraryTitleFound
        : l10n.onboardingLibraryTitle;
    final description = found
        ? l10n.onboardingLibraryBodyFound
        : l10n.onboardingLibraryBody;

    if (!found) {
      final addedFolder = libraryProgress.addedFolder;
      final folderTile = OnboardingChoiceTile(
        title: l10n.onboardingLibraryChooseFolder,
        subtitle: addedFolder == null
            ? l10n.onboardingLibraryFolderHint
            : l10n.onboardingLibraryFolderReady(addedFolder),
        leadingIcon: LucideIcons.folderOpen,
        preview: const OnboardingFolderPicture(),
        selected: addedFolder != null,
        busy: _busyTarget == _LibraryTarget.folder,
        busySemanticsLabel: l10n.onboardingLibraryAddingFolder,
        onPress: busy ? null : _chooseFolder,
      );
      final child = switch (layout) {
        OnboardingLayoutMode.wide => Center(child: folderTile),
        OnboardingLayoutMode.narrow => folderTile,
        OnboardingLayoutMode.short => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 372),
            child: folderTile,
          ),
        ),
      };
      return OnboardingBody(
        title: title,
        description: description,
        footnote: missingNote,
        child: child,
      );
    }

    final importTiles = <Widget>[
      if (rekordbox != null)
        _importTile(
          _LibraryTarget.rekordbox,
          'Rekordbox',
          rekordbox,
          l10n,
          busy,
          selected: libraryProgress.imported.contains(
            OnboardingLibraryImport.rekordbox,
          ),
        ),
      if (mixxx != null)
        _importTile(
          _LibraryTarget.mixxx,
          'Mixxx',
          mixxx,
          l10n,
          busy,
          selected: libraryProgress.imported.contains(
            OnboardingLibraryImport.mixxx,
          ),
        ),
    ];
    final choices = switch (layout) {
      OnboardingLayoutMode.wide => OnboardingChoiceCardRow(
        maxCardWidth: 460,
        maxPerRow: 2,
        children: importTiles,
      ),
      OnboardingLayoutMode.narrow => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: importTiles,
      ),
      OnboardingLayoutMode.short =>
        importTiles.length == 1
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: importTiles.single,
                ),
              )
            : Row(
                spacing: 12,
                children: [
                  for (final tile in importTiles) Expanded(child: tile),
                ],
              ),
    };

    final folderButton = _FolderActionButton(
      busy: _busyTarget == _LibraryTarget.folder,
      onPress: busy ? null : _chooseFolder,
    );
    final folderPrompt = Text(
      l10n.onboardingLibraryFolderAlternative,
      style: theme.typography.body.sm.copyWith(
        color: theme.colors.mutedForeground,
        height: 1.4,
      ),
    );
    final folderRow = layout == OnboardingLayoutMode.narrow
        ? Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [folderPrompt, folderButton],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [folderPrompt, folderButton],
          );
    final folderBlock = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        folderRow,
        if (libraryProgress.addedFolder case final name?)
          Text(
            l10n.onboardingLibraryFolderReady(name),
            textAlign: TextAlign.center,
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
              height: 1.4,
            ),
          ),
      ],
    );
    final gap = switch (layout) {
      OnboardingLayoutMode.wide => 40.0,
      OnboardingLayoutMode.narrow => 28.0,
      OnboardingLayoutMode.short => 16.0,
    };
    return OnboardingBody(
      title: title,
      description: description,
      footnote: missingNote,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: gap,
        children: [choices, folderBlock],
      ),
    );
  }

  Widget _importTile(
    _LibraryTarget target,
    String name,
    String dbPath,
    AppLocalizations l10n,
    bool busy, {
    required bool selected,
  }) {
    final importing = target == _LibraryTarget.mixxx
        ? l10n.mixxxImporting
        : l10n.rekordboxImporting;
    return OnboardingChoiceTile(
      title: name,
      subtitle: l10n.onboardingLibraryImportSubtitle,
      leadingIcon: LucideIcons.library,
      preview: const OnboardingLibraryPicture(),
      selected: selected,
      busy: _busyTarget == target,
      busySemanticsLabel: '$name. $importing',
      onPress: busy ? null : () => _runImport(target, dbPath),
    );
  }
}

/// Outlined pill under the import cards: the folder alternative.
class _FolderActionButton extends StatelessWidget {
  const new({required this.busy, required this.onPress});

  final bool busy;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final l10n = AppLocalizations.of(context)!;
    return MTappable(
      onPress: onPress,
      liveRegion: busy,
      // While busy the loader's label describes the disabled button; the
      // idle label would still say "Choose a music folder".
      semanticsLabel: busy ? null : l10n.onboardingLibraryChooseFolder,
      builder: (context, state) {
        final focused = state.focused && onPress != null;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: theme.style.borderRadius.pill,
            border: Border.all(
              color: focused ? colors.primary : colors.border,
              width: focused ? 2 : theme.style.borderWidth,
            ),
          ),
          child: SizedBox(
            height: theme.style.sizes.height(MixarSize.lg),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    if (busy)
                      MLoader(
                        size: MLoaderSize.lg,
                        color: colors.foreground,
                        semanticsLabel: l10n.onboardingLibraryAddingFolder,
                      )
                    else
                      ExcludeSemantics(
                        child: Icon(
                          LucideIcons.folderOpen,
                          size: 18,
                          color: colors.foreground,
                        ),
                      ),
                    Flexible(
                      child: ExcludeSemantics(
                        child: Text(
                          l10n.onboardingLibraryChooseFolder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.sm.copyWith(
                            color: colors.foreground,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
