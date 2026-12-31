import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/settings/settings_field.dart';
import 'package:gui_flutter/widgets/settings/settings_storage_panel.dart'
    show formatStorageBytes;
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_checkbox.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_icon_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Collection kind of a folder collection in the collection summary (`kind`).
const _folderKind = 'folder';

/// Native directory picker the dialog opens, kept behind a provider so tests
/// can drive the flow without the platform plugin.
final cdjDirectoryPickerProvider =
    Provider<Future<String?> Function(String? dialogTitle)>(
      (ref) =>
          (dialogTitle) =>
              FilePicker.getDirectoryPath(dialogTitle: dialogTitle),
    );

/// Export one collection to a CDJ/XDJ USB drive.
///
/// Opened from the collection's three-dot menu: the drive is chosen through the
/// platform's own directory picker, and the export runs while the dialog stays
/// up, so a long write reports its progress state and its result where the user
/// started it.
Future<void> showExportCdjUsbDialog(
  BuildContext context, {
  required LibraryCollectionSummary collection,
}) {
  return showMixarDialog<void>(
    context: context,
    builder: (_) => _ExportCdjUsbDialogBody(collection: collection),
  );
}

sealed class _ExportState {
  const new();
}

final class _ExportReady extends _ExportState {
  const new();
}

final class _ExportWorking extends _ExportState {
  const new();
}

final class _ExportDone extends _ExportState {
  const new(this.report);

  final CdjExportReport report;
}

final class _ExportFailed extends _ExportState {
  const new(this.reason);

  final String reason;
}

class _ExportCdjUsbDialogBody extends ConsumerStatefulWidget {
  const new({required this.collection});

  final LibraryCollectionSummary collection;

  @override
  ConsumerState<_ExportCdjUsbDialogBody> createState() =>
      _ExportCdjUsbDialogBodyState();
}

class _ExportCdjUsbDialogBodyState
    extends ConsumerState<_ExportCdjUsbDialogBody> {
  final _destination = TextEditingController();
  var _refreshFiles = false;
  _ExportState _state = const _ExportReady();

  @override
  void dispose() {
    _destination.dispose();
    super.dispose();
  }

  String get _destinationPath => _destination.text.trim();

  bool get _canExport =>
      _state is! _ExportWorking && _destinationPath.isNotEmpty;

  /// Pick the destination through the platform's directory picker.
  Future<void> _browse() async {
    final l10n = AppLocalizations.of(context)!;
    final pickDirectory = ref.read(cdjDirectoryPickerProvider);
    final path = await pickDirectory(l10n.cdjExportTitle);
    if (path == null || !mounted) {
      return;
    }
    setState(() => _destination.text = path);
  }

  Future<void> _export() async {
    if (!_canExport) {
      return;
    }
    final destination = _destinationPath;
    final collection = widget.collection;
    final isFolder = collection.kind == _folderKind;
    final refreshFiles = _refreshFiles;

    setState(() => _state = const _ExportWorking());
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      final report = await transport.exportCdjUsb(
        destination: destination,
        playlists: isFolder ? const [] : [collection.id],
        folders: isFolder ? [collection.id] : const [],
        refreshFiles: refreshFiles,
      );
      if (!mounted) {
        return;
      }
      setState(() => _state = _ExportDone(report));
    } on Object catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _state = _ExportFailed('$e'));
    }
  }

  String _doneTitle(AppLocalizations l10n, CdjExportReport report) {
    if (report.errors.isNotEmpty) {
      return l10n.cdjExportDoneWithErrors(report.errors.length);
    }
    if (report.warnings.isNotEmpty) {
      return l10n.cdjExportDoneWithWarnings(report.warnings.length);
    }
    return l10n.cdjExportDoneTitle;
  }

  Widget _collectionField(
    MixarThemeData theme,
    AppLocalizations l10n,
    LibraryCollectionSummary collection,
    bool isFolder,
    bool working,
  ) {
    return SettingsField(
      label: l10n.cdjExportCollection,
      child: Row(
        spacing: 6,
        children: [
          Icon(
            isFolder ? LucideIcons.folder : LucideIcons.listMusic,
            size: 14,
            color: theme.colors.mutedForeground,
          ),
          Flexible(
            child: Text(
              collection.name,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.sm.copyWith(
                color: working
                    ? theme.colors.mutedForeground
                    : theme.colors.foreground,
              ),
            ),
          ),
          Text(
            '· ${l10n.cdjCountTracks(collection.trackCount)}',
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }

  Widget _destinationField(
    MixarThemeData theme,
    AppLocalizations l10n,
    bool working,
  ) {
    return SettingsField(
      label: l10n.cdjExportDestination,
      hint: _destinationPath.isEmpty ? l10n.cdjExportDestinationMissing : null,
      child: IntrinsicHeight(
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: MixarInput(
                hint: l10n.cdjExportDestinationHint,
                controller: _destination,
                enabled: !working,
                onChanged: (_) => setState(() {}),
              ),
            ),
            AppButton(
              size: MixarSize.sm,
              variant: MixarButtonVariant.outline,
              onPress: working ? null : _browse,
              child: Text(l10n.cdjExportBrowse),
            ),
          ],
        ),
      ),
    );
  }

  Widget _doneBody(
    MixarThemeData theme,
    AppLocalizations l10n,
    CdjExportReport report,
  ) {
    final hasOutcomes = report.errors.isNotEmpty || report.warnings.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text(
          cdjExportSummary(l10n, report),
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.foreground,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (hasOutcomes)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              for (final error in report.errors)
                MixarIconRow(
                  icon: LucideIcons.circleAlert,
                  tone: MixarIconRowTone.destructive,
                  text: error,
                ),
              for (final warning in report.warnings)
                MixarIconRow(
                  icon: LucideIcons.triangleAlert,
                  tone: MixarIconRowTone.warning,
                  heading: warning.subject ?? l10n.cdjExportUsbDrive,
                  text: warning.message,
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final collection = widget.collection;
    final isFolder = collection.kind == _folderKind;
    final state = _state;
    final working = state is _ExportWorking;

    final (title, description) = switch (state) {
      _ExportReady() ||
      _ExportWorking() => (l10n.cdjExportTitle, l10n.cdjExportDescription),
      _ExportDone(:final report) => (_doneTitle(l10n, report), null),
      _ExportFailed() => (l10n.cdjExportFailed, null),
    };

    final actions = switch (state) {
      _ExportReady() || _ExportWorking() => [
        AppButton(
          variant: MixarButtonVariant.outline,
          onPress: working ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.settingsCancel),
        ),
        AppButton(
          onPress: _canExport ? _export : null,
          child: Text(l10n.cdjExportConfirmAction),
        ),
      ],
      _ExportDone() => [
        AppButton(
          onPress: () => Navigator.of(context).pop(),
          child: Text(l10n.cdjExportDoneAction),
        ),
      ],
      _ExportFailed() => [
        AppButton(
          variant: MixarButtonVariant.outline,
          onPress: () => Navigator.of(context).pop(),
          child: Text(l10n.cdjExportClose),
        ),
        AppButton(onPress: _export, child: Text(l10n.cdjExportTryAgain)),
      ],
    };

    final child = switch (state) {
      _ExportReady() || _ExportWorking() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _collectionField(theme, l10n, collection, isFolder, working),
          _destinationField(theme, l10n, working),
          MixarCheckbox(
            value: _refreshFiles,
            enabled: !working,
            onChanged: (value) => setState(() => _refreshFiles = value),
            label: Text(
              l10n.cdjExportOverride,
              style: theme.typography.body.sm.copyWith(
                color: working
                    ? theme.colors.mutedForeground
                    : theme.colors.foreground,
              ),
            ),
          ),
          if (working) const _CdjExportProgressLine(),
        ],
      ),
      _ExportDone(:final report) => _doneBody(theme, l10n, report),
      _ExportFailed(:final reason) => MixarIconRow(
        icon: LucideIcons.circleAlert,
        tone: MixarIconRowTone.destructive,
        text: reason,
      ),
    };

    return MixarDialog(
      title: title,
      description: description,
      closeEnabled: !working,
      onSubmit: switch (state) {
        _ExportReady() => _canExport ? _export : null,
        _ExportWorking() => null,
        _ExportDone() => () => Navigator.of(context).pop(),
        _ExportFailed() => _export,
      },
      actions: actions,
      child: child,
    );
  }
}

/// Indeterminate progress line for an export that reports no numeric progress.
///
/// The segment moves until the dialog leaves the working state; with reduced
/// motion it stands at the start of the track.
class _CdjExportProgressLine extends StatefulWidget {
  const new();

  @override
  State<_CdjExportProgressLine> createState() => _CdjExportProgressLineState();
}

class _CdjExportProgressLineState extends State<_CdjExportProgressLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final pill = theme.style.borderRadius.pill;
    const segmentWidth = 112.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            ExcludeSemantics(
              child: MLoader(
                color: theme.colors.primary,
                semanticsLabel: l10n.cdjExporting,
              ),
            ),
            Text(
              l10n.cdjExporting,
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        SizedBox(
          height: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.secondary,
              borderRadius: pill,
            ),
            child: ClipRRect(
              borderRadius: pill,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxOffset = constraints.maxWidth > segmentWidth
                      ? constraints.maxWidth - segmentWidth
                      : 0.0;
                  return AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(maxOffset * _controller.value, 0),
                      child: child,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: segmentWidth,
                        height: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colors.primary,
                            borderRadius: pill,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Summary line for a finished run: what it wrote, or that it wrote nothing.
String cdjExportSummary(AppLocalizations l10n, CdjExportReport report) {
  final parts = [
    if (report.tracks > 0) l10n.cdjCountTracks(report.tracks),
    if (report.tracksReused > 0) l10n.cdjCountReused(report.tracksReused),
    if (report.playlists > 0) l10n.cdjCountPlaylists(report.playlists),
    if (report.folders > 0) l10n.cdjCountFolders(report.folders),
    if (report.bytesCopied > BigInt.zero)
      l10n.cdjCountCopied(formatStorageBytes(report.bytesCopied)),
  ];
  if (parts.isEmpty) {
    return l10n.cdjExportNothing;
  }
  return l10n.cdjExportExported(parts.join(', '));
}
