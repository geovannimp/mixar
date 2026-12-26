import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/deck_import_refresh.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

/// Path to the user's Mixxx database, or `null` when none is found.
///
/// The adapter probes the platform's default Mixxx location. A failed probe
/// (e.g. no host bridge) surfaces as an error so the UI can distinguish it from
/// "not installed".
final mixxxDatabasePathProvider = FutureProvider<String?>((ref) async {
  return await mixxxDefaultDatabasePath();
});

/// Settings → Library: import tracks, playlists, and crates from Mixxx.
///
/// The database is auto-detected; the action stays disabled until one is found.
class MixxxImportPanel extends ConsumerStatefulWidget
    implements SettingsSearchableCard, SettingsCatalogCard {
  const new({this.decorated = true, super.key});

  /// Band chrome; setup steps turn it off.
  final bool decorated;

  @override
  List<String> get searchEntryIds => const [SettingsIds.integrationsMixxx];

  @override
  bool matchesSettingsSearch(BuildContext context, String foldedQuery) {
    final l10n = AppLocalizations.of(context)!;
    return settingsSearchMatches(
      settingsEntry(SettingsIds.integrationsMixxx).searchText(l10n),
      foldedQuery,
    );
  }

  @override
  ConsumerState<MixxxImportPanel> createState() => _MixxxImportPanelState();
}

class _MixxxImportPanelState extends ConsumerState<MixxxImportPanel> {
  var _busy = false;
  var _importing = false;

  Future<void> _run(String path) async {
    setState(() => _busy = true);
    try {
      final MixxxImportPreview preview;
      try {
        preview = await mixxxImportPreview(dbPath: path);
      } on Object catch (e) {
        if (mounted) {
          _toastError(AppLocalizations.of(context)!.mixxxImportReadFailed, e);
        }
        return;
      }
      if (!mounted) {
        return;
      }

      final l10n = AppLocalizations.of(context)!;
      final confirmed = await showMixarConfirm<bool>(
        context: context,
        title: l10n.mixxxImportConfirmTitle,
        body: l10n.mixxxImportConfirmBody(
          path,
          preview.trackCount,
          preview.missingFileCount,
          preview.playlistCount,
          preview.crateCount,
          preview.folderCount,
        ),
        actions: [
          MixarDialogAction(
            label: l10n.settingsCancel,
            value: false,
            variant: MixarButtonVariant.outline,
          ),
          MixarDialogAction(label: l10n.commonImport, value: true),
        ],
      );
      if (confirmed != true || !mounted) {
        return;
      }
      setState(() => _importing = true);

      final transport = await ref.read(libraryTransportProvider.future);
      final report = await transport.importMixxxLibrary(dbPath: path);
      if (!mounted) {
        return;
      }
      ref
        ..invalidate(collectionsProvider)
        ..invalidate(collectionTracksProvider);
      // The import wrote cues and loops behind any track already on a deck.
      await refreshLoadedDeckTracks(ref);
      if (!mounted) {
        return;
      }
      _toastReport(report);
    } on Object catch (e) {
      if (mounted) {
        _toastError(AppLocalizations.of(context)!.mixxxImportFailed, e);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _importing = false;
        });
      }
    }
  }

  void _toastReport(MixxxImportReport report) {
    final l10n = AppLocalizations.of(context)!;
    if (report.failed > 0) {
      final details = report.errors.take(3).join('\n');
      showMixarToast(
        context: context,
        title: Text(l10n.mixxxImportFinishedWithErrors(report.failed)),
        description: Text(
          details.isEmpty ? mixxxImportSummary(l10n, report) : details,
        ),
        variant: MixarToastVariant.destructive,
      );
      return;
    }
    showMixarToast(
      context: context,
      title: Text(mixxxImportSummary(l10n, report)),
      variant: MixarToastVariant.success,
    );
  }

  void _toastError(String title, Object error) {
    showMixarToast(
      context: context,
      title: Text(title),
      description: Text('$error'),
      variant: MixarToastVariant.destructive,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final database = ref.watch(mixxxDatabasePathProvider);
    final dbPath = database.asData?.value;
    final status = dbPath != null
        ? l10n.mixxxImportFound(dbPath)
        : database.hasError
        ? l10n.mixxxImportCheckFailed
        : database.isLoading
        ? l10n.mixxxImportLooking
        : l10n.mixxxImportNotFound;
    final onPress = !_busy && dbPath != null ? () => _run(dbPath) : null;

    if (!widget.decorated) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: SettingsPanel(
          decorated: false,
          showDividers: false,
          entries: settingsPanelEntries('integrations.mixxx'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.integrationsMixxx),
              trailing: SettingsButtonControl(
                label: _importing
                    ? l10n.mixxxImporting
                    : l10n.mixxxImportButton,
                size: MixarSize.sm,
                onPress: onPress,
              ),
              paddingOverride: EdgeInsets.zero,
              minHeightOverride: 0,
              textSpacingOverride: 4,
              crossAxisAlignmentOverride: CrossAxisAlignment.start,
              titleStyleOverride: theme.typography.body.md.copyWith(
                fontWeight: FontWeight.w600,
              ),
              descriptionStyleOverride: theme.typography.body.sm.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
            SettingsRow.raw(
              titleOverride: status,
              paddingOverride: const EdgeInsets.only(top: 16),
              minHeightOverride: 0,
              titleStyleOverride: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      );
    }

    return SettingsPanel(
      entries: settingsPanelEntries('integrations.mixxx'),
      children: [
        SettingsRow(
          entry: settingsEntry(SettingsIds.integrationsMixxx),
          control: SettingsButtonControl(
            label: _importing ? l10n.mixxxImporting : l10n.mixxxImportButton,
            size: settingsButtonSize(),
            onPress: onPress,
          ),
        ),
        SettingsRow.raw(
          titleOverride: status,
          paddingOverride: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          minHeightOverride: 0,
          titleStyleOverride: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      ],
    );
  }
}

/// One-line result of a Mixxx import, shown in the completion toast.
String mixxxImportSummary(AppLocalizations l10n, MixxxImportReport report) {
  final imported =
      report.tracksAdded +
      report.playlistsImported +
      report.cratesImported +
      report.foldersImported;
  final missing = report.tracksMissingFiles > 0
      ? l10n.mixxxImportMissingSuffix(report.tracksMissingFiles)
      : '';
  if (imported == 0) {
    if (report.tracksUpdated == 0) {
      return report.collectionsSkipped > 0
          ? l10n.mixxxImportAlreadyImported
          : l10n.mixxxImportNothing;
    }
    final updated = l10n.mixxxCountTracks(report.tracksUpdated);
    return l10n.mixxxImportUpdated(updated, missing);
  }
  final parts = [
    if (report.tracksAdded > 0) l10n.mixxxCountTracks(report.tracksAdded),
    if (report.tracksUpdated > 0) l10n.mixxxCountUpdated(report.tracksUpdated),
    if (report.playlistsImported > 0)
      l10n.mixxxCountPlaylists(report.playlistsImported),
    if (report.cratesImported > 0) l10n.mixxxCountCrates(report.cratesImported),
    if (report.foldersImported > 0)
      l10n.mixxxCountFolders(report.foldersImported),
  ];
  return l10n.mixxxImportImported(parts.join(', '), missing);
}
