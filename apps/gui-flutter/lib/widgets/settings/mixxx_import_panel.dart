import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/library_import_actions.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_searchable_card.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

export 'package:gui_flutter/core/utils/library_import_actions.dart'
    show mixxxImportSummary;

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
    implements SettingsCatalogCard {
  const new({this.decorated = true, super.key});

  /// Band chrome; setup steps turn it off.
  final bool decorated;

  @override
  List<String> get searchEntryIds => const [SettingsIds.integrationsMixxx];

  @override
  ConsumerState<MixxxImportPanel> createState() => _MixxxImportPanelState();
}

class _MixxxImportPanelState extends ConsumerState<MixxxImportPanel> {
  var _busy = false;
  var _importing = false;

  Future<void> _run(String path) async {
    setState(() => _busy = true);
    try {
      await runMixxxLibraryImport(
        context: context,
        ref: ref,
        dbPath: path,
        onImporting: () {
          if (mounted) {
            setState(() => _importing = true);
          }
        },
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _importing = false;
        });
      }
    }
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
          entries: settingsPanelEntries(SettingsPanelIds.integrationsMixxx),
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
      entries: settingsPanelEntries(SettingsPanelIds.integrationsMixxx),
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
          paddingOverride: const EdgeInsets.fromLTRB(
            kSettingsRowSideInset,
            12,
            kSettingsRowSideInset,
            14,
          ),
          minHeightOverride: 0,
          titleStyleOverride: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      ],
    );
  }
}
