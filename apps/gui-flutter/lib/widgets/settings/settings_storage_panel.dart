import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

/// Category colors for the storage overview bar (readable on light + dark).
const _kStemCacheColor = Color(0xFF0EA5E9);
const _kStemModelColor = Color(0xFFF59E0B);
const _kWaveformColor = Color(0xFF22C55E);
const _kMetadataColor = Color(0xFFF43F5E);

class SettingsStoragePanel extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SettingsStoragePanel> createState() =>
      _SettingsStoragePanelState();
}

class _SettingsStoragePanelState extends ConsumerState<SettingsStoragePanel> {
  StorageUsage? _usage;
  var _loading = true;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      final usage = await transport.storageUsage();
      if (!mounted) {
        return;
      }
      setState(() {
        _usage = usage;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _confirmSyncStems() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showMixarConfirm<bool>(
      context: context,
      title: l10n.settingsStorageSyncStemTitle,
      body: l10n.settingsStorageSyncStemBody,
      actions: [
        MixarDialogAction(
          label: l10n.settingsCancel,
          value: false,
          variant: MixarButtonVariant.outline,
        ),
        MixarDialogAction(
          label: l10n.settingsStorageSyncStemConfirm,
          value: true,
        ),
      ],
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      final removed = await transport.syncStemCache();
      if (!mounted) {
        return;
      }
      final toastL10n = AppLocalizations.of(context)!;
      showMixarToast(
        context: context,
        title: Text(
          removed == 0
              ? toastL10n.settingsStorageStemAlreadyInSync
              : toastL10n.settingsStorageRemovedOrphans(removed),
        ),
        variant: MixarToastVariant.success,
      );
      await _refresh();
    } on Object catch (e) {
      if (!mounted) {
        return;
      }
      showMixarToast(
        context: context,
        title: Text(AppLocalizations.of(context)!.settingsStorageSyncFailed),
        description: Text('$e'),
        variant: MixarToastVariant.destructive,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _confirmClear({
    required String title,
    required String body,
    required String confirmLabel,
    required Future<void> Function(LibraryTransport) clear,
    required String okTitle,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showMixarConfirm<bool>(
      context: context,
      title: title,
      body: body,
      actions: [
        MixarDialogAction(
          label: l10n.settingsCancel,
          value: false,
          variant: MixarButtonVariant.outline,
        ),
        MixarDialogAction(
          label: confirmLabel,
          value: true,
          variant: MixarButtonVariant.destructive,
        ),
      ],
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await _runClear(clear, okTitle);
  }

  Future<void> _runClear(
    Future<void> Function(LibraryTransport) clear,
    String okTitle,
  ) async {
    setState(() => _busy = true);
    try {
      final transport = await ref.read(libraryTransportProvider.future);
      await clear(transport);
      if (!mounted) {
        return;
      }
      showMixarToast(context: context, title: Text(okTitle));
      await _refresh();
    } on Object catch (e) {
      if (!mounted) {
        return;
      }
      showMixarToast(
        context: context,
        title: Text(AppLocalizations.of(context)!.settingsStorageClearFailed),
        description: Text('$e'),
        variant: MixarToastVariant.destructive,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final usage = _usage;
    final stems = usage?.stemsBytes ?? BigInt.zero;
    final models = usage?.modelsBytes ?? BigInt.zero;
    final waveforms = usage?.waveformBytes ?? BigInt.zero;
    final metadata = usage?.metadataBytes ?? BigInt.zero;
    final total = stems + models + waveforms + metadata;
    final ready = !_loading && usage != null;
    final clearEnabled = ready && !_busy;

    Widget cacheRow({
      required SettingsCatalogEntry entry,
      required Color color,
      required String sizeLabel,
      VoidCallback? onSync,
      VoidCallback? onClear,
    }) {
      final sizeStyle = theme.typography.body.sm.copyWith(
        color: theme.colors.mutedForeground,
        fontWeight: FontWeight.w600,
      );
      final buttons = <Widget>[
        Text(sizeLabel, style: sizeStyle),
        if (onSync != null)
          AppButton(
            variant: MixarButtonVariant.outline,
            size: settingsButtonSize(),
            mainAxisSize: MainAxisSize.min,
            shrinkContent: true,
            onPress: onSync,
            child: Text(
              l10n.commonSync,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (onClear != null)
          AppButton(
            variant: MixarButtonVariant.destructive,
            size: settingsButtonSize(),
            mainAxisSize: MainAxisSize.min,
            shrinkContent: true,
            onPress: onClear,
            child: Text(
              l10n.commonClear,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ];
      return SettingsRow(
        entry: entry,
        isTopic: false,
        leading: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.all(Radius.circular(3)),
          ),
          child: const SizedBox(width: 10, height: 10),
        ),
        control: SettingsControlGroup(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          preferredWidthBuilder: (builderContext) {
            var total = settingsTextWidth(builderContext, sizeLabel, sizeStyle);
            if (onSync != null) {
              total +=
                  8 +
                  settingsButtonWidth(
                    builderContext,
                    label: l10n.commonSync,
                    size: settingsButtonSize(),
                  );
            }
            if (onClear != null) {
              total +=
                  8 +
                  settingsButtonWidth(
                    builderContext,
                    label: l10n.commonClear,
                    size: settingsButtonSize(),
                  );
            }
            return total;
          },
          children: buttons,
        ),
      );
    }

    return SettingsSectionBody(
      before: _error == null
          ? null
          : Text(
              _error!,
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.destructive,
              ),
            ),
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.storageOverview),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.storageOverview),
              control: SettingsTextControl(
                text: ready
                    ? l10n.settingsStorageUsed(formatStorageBytes(total))
                    : '…',
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                  fontWeight: FontWeight.w600,
                ),
                maxWidth: 200,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kSettingsRowSideInset,
                12,
                kSettingsRowSideInset,
                8,
              ),
              child: _StorageUsageBar(
                segments: [
                  (stems, _kStemCacheColor),
                  (models, _kStemModelColor),
                  (waveforms, _kWaveformColor),
                  (metadata, _kMetadataColor),
                ],
                loading: !ready,
              ),
            ),
            cacheRow(
              entry: settingsEntry(SettingsIds.storageStemCache),
              color: _kStemCacheColor,
              sizeLabel: ready ? formatStorageBytes(stems) : '…',
              onSync: !clearEnabled ? null : _confirmSyncStems,
              onClear: !clearEnabled
                  ? null
                  : () => _confirmClear(
                      title: l10n.settingsStorageClearStemTitle,
                      body: l10n.settingsStorageClearStemBody,
                      confirmLabel: l10n.settingsStorageClearStemConfirm,
                      clear: (t) => t.clearStemCache(),
                      okTitle: l10n.settingsStorageClearStemOk,
                    ),
            ),
            cacheRow(
              entry: settingsEntry(SettingsIds.storageStemModel),
              color: _kStemModelColor,
              sizeLabel: ready ? formatStorageBytes(models) : '…',
              onClear: !clearEnabled
                  ? null
                  : () => _confirmClear(
                      title: l10n.settingsStorageClearModelTitle,
                      body: l10n.settingsStorageClearModelBody,
                      confirmLabel: l10n.settingsStorageClearModelConfirm,
                      clear: (t) => t.clearModelCache(),
                      okTitle: l10n.settingsStorageClearModelOk,
                    ),
            ),
            cacheRow(
              entry: settingsEntry(SettingsIds.storageWaveform),
              color: _kWaveformColor,
              sizeLabel: ready ? formatStorageBytes(waveforms) : '…',
              onClear: !clearEnabled
                  ? null
                  : () => _confirmClear(
                      title: l10n.settingsStorageClearWaveformTitle,
                      body: l10n.settingsStorageClearWaveformBody,
                      confirmLabel: l10n.settingsStorageClearWaveformConfirm,
                      clear: (t) => t.clearWaveformCache(),
                      okTitle: l10n.settingsStorageClearWaveformOk,
                    ),
            ),
            cacheRow(
              entry: settingsEntry(SettingsIds.storageTrackMetadata),
              color: _kMetadataColor,
              sizeLabel: ready ? formatStorageBytes(metadata) : '…',
            ),
          ],
        ),
      ],
    );
  }
}

class _StorageUsageBar extends StatelessWidget {
  const new({required this.segments, required this.loading});

  final List<(BigInt bytes, Color color)> segments;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final total = segments.fold<BigInt>(BigInt.zero, (sum, s) => sum + s.$1);

    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(6)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colors.muted,
          border: Border.all(color: theme.colors.border),
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        child: SizedBox(
          height: 22,
          child: loading || total == BigInt.zero
              ? const SizedBox.expand()
              : Row(
                  children: [
                    for (final (bytes, color) in segments)
                      if (bytes > BigInt.zero)
                        Expanded(
                          flex: _flex(storageShare(bytes, total)),
                          child: ColoredBox(
                            color: color,
                            child: const SizedBox.expand(),
                          ),
                        ),
                  ],
                ),
        ),
      ),
    );
  }

  static int _flex(double fraction) => (fraction * 1000).round().clamp(1, 1000);
}

/// Share of [part] within [total], or 0 when total is zero.
double storageShare(BigInt part, BigInt total) {
  if (total == BigInt.zero) {
    return 0;
  }
  return part.toDouble() / total.toDouble();
}

/// Human-readable byte size for Storage settings.
String formatStorageBytes(BigInt bytes) {
  final n = bytes.toUnsigned(64).toInt();
  if (n < 1024) {
    return '$n B';
  }
  if (n < 1024 * 1024) {
    return '${(n / 1024).toStringAsFixed(1)} KB';
  }
  if (n < 1024 * 1024 * 1024) {
    return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(n / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
