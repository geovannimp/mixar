import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/deck_import_refresh.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

/// Outcome of one Mixxx or Rekordbox import, so a caller can keep its "done"
/// state in sync with what actually happened.
enum LibraryImportOutcome {
  /// The import ran and reported no failed entries.
  completed,

  /// The preview, confirmation or import failed, or the report carried errors.
  failed,

  /// The confirmation was dismissed without importing.
  cancelled,
}

/// Preview loader signature for [mixxxImportPreview], behind a provider so
/// widget tests can drive the confirm/import flow without the Rust bridge.
typedef MixxxImportPreviewLoader = Future<MixxxImportPreview> Function({
  required String dbPath,
});

/// Preview loader signature for [rekordboxImportPreview].
typedef RekordboxImportPreviewLoader = Future<RekordboxImportPreview> Function({
  required String dbPath,
});

final mixxxImportPreviewProvider = Provider<MixxxImportPreviewLoader>(
  (ref) => mixxxImportPreview,
);

final rekordboxImportPreviewProvider = Provider<RekordboxImportPreviewLoader>(
  (ref) => rekordboxImportPreview,
);

/// Folder picker behind a provider so setup's folder step can be exercised
/// without opening the platform picker.
typedef DirectoryPicker = Future<String?> Function({String? dialogTitle});

Future<String?> _pickDirectory({String? dialogTitle}) =>
    FilePicker.getDirectoryPath(dialogTitle: dialogTitle);

final directoryPickerProvider = Provider<DirectoryPicker>(
  (ref) => _pickDirectory,
);

/// Runs one library import: preview, confirmation dialog, transport import,
/// collection refresh and completion toast.
///
/// The settings panels and setup's library step share this path so the
/// confirmation copy, toasts, error handling and deck refresh stay identical.
Future<LibraryImportOutcome> runMixxxLibraryImport({
  required BuildContext context,
  required WidgetRef ref,
  required String dbPath,
  VoidCallback? onImporting,
}) {
  final l10n = AppLocalizations.of(context)!;
  return _runLibraryImport<MixxxImportPreview, MixxxImportReport>(
    context: context,
    ref: ref,
    preview: () => ref.read(mixxxImportPreviewProvider)(dbPath: dbPath),
    confirmTitle: l10n.mixxxImportConfirmTitle,
    confirmBody: (preview) => l10n.mixxxImportConfirmBody(
      dbPath,
      preview.trackCount,
      preview.missingFileCount,
      preview.playlistCount,
      preview.crateCount,
      preview.folderCount,
    ),
    importLibrary: (transport) => transport.importMixxxLibrary(dbPath: dbPath),
    summary: (report) => mixxxImportSummary(l10n, report),
    failedCount: (report) => report.failed,
    errors: (report) => report.errors,
    finishedWithErrorsTitle: l10n.mixxxImportFinishedWithErrors,
    importFailedTitle: l10n.mixxxImportFailed,
    readFailedTitle: l10n.mixxxImportReadFailed,
    onImporting: onImporting,
  );
}

/// Runs the Rekordbox counterpart of [runMixxxLibraryImport].
Future<LibraryImportOutcome> runRekordboxLibraryImport({
  required BuildContext context,
  required WidgetRef ref,
  required String dbPath,
  VoidCallback? onImporting,
}) {
  final l10n = AppLocalizations.of(context)!;
  return _runLibraryImport<RekordboxImportPreview, RekordboxImportReport>(
    context: context,
    ref: ref,
    preview: () => ref.read(rekordboxImportPreviewProvider)(dbPath: dbPath),
    confirmTitle: l10n.rekordboxImportConfirmTitle,
    confirmBody: (preview) => l10n.rekordboxImportConfirmBody(
      dbPath,
      preview.trackCount,
      preview.missingFileCount,
      preview.playlistCount,
      preview.smartPlaylistCount,
      preview.folderCount,
      preview.hotCueCount,
      preview.loopCount,
    ),
    importLibrary: (transport) =>
        transport.importRekordboxLibrary(dbPath: dbPath),
    summary: (report) => rekordboxImportSummary(l10n, report),
    failedCount: (report) => report.failed,
    errors: (report) => report.errors,
    finishedWithErrorsTitle: l10n.rekordboxImportFinishedWithErrors,
    importFailedTitle: l10n.rekordboxImportFailed,
    readFailedTitle: l10n.rekordboxImportReadFailed,
    onImporting: onImporting,
  );
}

Future<LibraryImportOutcome> _runLibraryImport<TPreview, TReport>({
  required BuildContext context,
  required WidgetRef ref,
  required Future<TPreview> Function() preview,
  required String confirmTitle,
  required String Function(TPreview preview) confirmBody,
  required Future<TReport> Function(LibraryTransport transport) importLibrary,
  required String Function(TReport report) summary,
  required int Function(TReport report) failedCount,
  required List<String> Function(TReport report) errors,
  required String Function(int count) finishedWithErrorsTitle,
  required String importFailedTitle,
  required String readFailedTitle,
  VoidCallback? onImporting,
}) async {
  final l10n = AppLocalizations.of(context)!;
  try {
    final TPreview previewValue;
    try {
      previewValue = await preview();
    } on Object catch (error) {
      if (context.mounted) {
        _toastError(context, readFailedTitle, error);
      }
      return LibraryImportOutcome.failed;
    }
    if (!context.mounted) {
      return LibraryImportOutcome.cancelled;
    }

    final confirmed = await showMixarConfirm<bool>(
      context: context,
      title: confirmTitle,
      body: confirmBody(previewValue),
      actions: [
        MixarDialogAction(
          label: l10n.settingsCancel,
          value: false,
          variant: MixarButtonVariant.outline,
        ),
        MixarDialogAction(label: l10n.commonImport, value: true),
      ],
    );
    if (confirmed != true || !context.mounted) {
      return LibraryImportOutcome.cancelled;
    }
    onImporting?.call();

    try {
      final transport = await ref.read(libraryTransportProvider.future);
      final report = await importLibrary(transport);
      if (!context.mounted) {
        return LibraryImportOutcome.failed;
      }
      ref
        ..invalidate(collectionsProvider)
        ..invalidate(collectionTracksProvider);
      // The import wrote cues and loops behind any track already on a deck.
      await refreshLoadedDeckTracks(ref);
      if (!context.mounted) {
        return LibraryImportOutcome.failed;
      }
      final failed = failedCount(report);
      final summaryText = summary(report);
      final errorDetails = errors(report);
      if (failed > 0) {
        final details = errorDetails.take(3).join('\n');
        showMixarToast(
          context: context,
          title: Text(finishedWithErrorsTitle(failed)),
          description: Text(details.isEmpty ? summaryText : details),
          variant: MixarToastVariant.destructive,
        );
        return LibraryImportOutcome.failed;
      }
      showMixarToast(
        context: context,
        title: Text(summaryText),
        variant: MixarToastVariant.success,
      );
      return LibraryImportOutcome.completed;
    } on Object catch (error) {
      if (context.mounted) {
        _toastError(context, importFailedTitle, error);
      }
      return LibraryImportOutcome.failed;
    }
  } on Object catch (error) {
    if (context.mounted) {
      _toastError(context, importFailedTitle, error);
    }
    return LibraryImportOutcome.failed;
  }
}

void _toastError(BuildContext context, String title, Object error) {
  showMixarToast(
    context: context,
    title: Text(title),
    description: Text('$error'),
    variant: MixarToastVariant.destructive,
  );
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

/// One-line result of a Rekordbox import, shown in the completion toast.
String rekordboxImportSummary(
  AppLocalizations l10n,
  RekordboxImportReport report,
) {
  final imported = report.tracksAdded + report.playlistsImported;
  final missing = report.tracksMissingFiles > 0
      ? l10n.rekordboxImportMissingSuffix(report.tracksMissingFiles)
      : '';
  final cues = report.hotCuesImported + report.loopsImported;
  if (imported == 0 && cues == 0) {
    if (report.tracksUpdated == 0) {
      return report.collectionsSkipped > 0
          ? l10n.rekordboxImportAlreadyImported
          : l10n.rekordboxImportNothing;
    }
    final updated = l10n.rekordboxCountUpdated(report.tracksUpdated);
    return l10n.rekordboxImportUpdated(updated, missing);
  }
  final parts = [
    if (report.tracksAdded > 0) l10n.rekordboxCountTracks(report.tracksAdded),
    if (report.tracksUpdated > 0)
      l10n.rekordboxCountUpdated(report.tracksUpdated),
    if (report.playlistsImported > 0)
      l10n.rekordboxCountPlaylists(report.playlistsImported),
    if (report.hotCuesImported > 0)
      l10n.rekordboxCountHotCues(report.hotCuesImported),
    if (report.loopsImported > 0)
      l10n.rekordboxCountLoops(report.loopsImported),
  ];
  return l10n.rekordboxImportImported(parts.join(', '), missing);
}
