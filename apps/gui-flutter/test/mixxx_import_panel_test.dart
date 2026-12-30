import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/library_import_actions.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_card.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

Future<void> _pump(
  WidgetTester tester, {
  required Future<String?> Function() path,
  bool decorated = true,
}) async {
  final theme = MixarThemeData.dark();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [mixxxDatabasePathProvider.overrideWith((ref) => path())],
      child: mixarTestMaterialApp(
        theme: theme,
        home: Scaffold(body: MixxxImportPanel(decorated: decorated)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets('disables the action when no Mixxx database is found', (
    tester,
  ) async {
    await _pump(tester, path: () async => null);
    expect(find.text(l10n.mixxxImportTitle), findsOneWidget);
    expect(find.text(l10n.mixxxImportNotFound), findsOneWidget);
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPress, isNull);
    expect(
      tester.getTopLeft(find.text(l10n.mixxxImportNotFound)).dx,
      tester.getTopLeft(find.text(l10n.mixxxImportTitle)).dx,
      reason: 'the status line sits under the title, not centered in the card',
    );
  }, semanticsEnabled: false);

  testWidgets('enables the action when a Mixxx database is found', (
    tester,
  ) async {
    await _pump(tester, path: () async => '/home/me/.mixxx/mixxxdb.sqlite');
    expect(find.textContaining('Found:'), findsOneWidget);
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPress, isNotNull);
  }, semanticsEnabled: false);

  testWidgets('reports a probe failure distinctly and keeps the action off', (
    tester,
  ) async {
    await _pump(
      tester,
      path: () async => throw StateError('bridge unavailable'),
    );
    expect(find.text(l10n.mixxxImportCheckFailed), findsOneWidget);
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPress, isNull);
  }, semanticsEnabled: false);

  testWidgets(
    'setup wizard uses undecorated rows with a trailing small button',
    (tester) async {
      await _pump(tester, path: () async => null, decorated: false);
      expect(find.byType(SettingsSectionCard), findsNothing);
      final panel = tester.widget<SettingsPanel>(find.byType(SettingsPanel));
      expect(panel.decorated, isFalse);
      expect(panel.showDividers, isFalse);
      expect(find.byType(SettingsRow), findsNWidgets(2));
      expect(find.byType(SettingsButtonControl), findsOneWidget);
      final button = tester.widget<AppButton>(find.byType(AppButton));
      expect(button.size, MixarSize.sm);
      expect(tester.getTopLeft(find.byType(SettingsPanel)).dy, 16);
      expect(
        tester.getTopLeft(find.text(l10n.mixxxImportNotFound)).dx,
        tester.getTopLeft(find.text(l10n.mixxxImportTitle)).dx,
      );
      expect(
        tester.getTopLeft(find.text(l10n.mixxxImportNotFound)).dy,
        greaterThan(
          tester.getRect(find.text(l10n.mixxxImportDescription)).bottom,
        ),
      );
      expect(find.text(l10n.mixxxImportButton), findsOneWidget);
    },
    semanticsEnabled: false,
  );

  testWidgets('an error in onImporting is toasted as an import failure', (
    tester,
  ) async {
    final transport = FakeLibraryTransport();
    addTearDown(transport.dispose);
    LibraryImportOutcome? outcome;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryTransportProvider.overrideWith((_) async => transport),
          mixxxImportPreviewProvider.overrideWithValue(
            ({required dbPath}) async => MixxxImportPreview(
              dbPath: dbPath,
              trackCount: 1,
              missingFileCount: 0,
              playlistCount: 0,
              crateCount: 0,
              folderCount: 0,
            ),
          ),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => AppButton(
                onPress: () async {
                  outcome = await runMixxxLibraryImport(
                    context: context,
                    ref: ref,
                    dbPath: '/home/me/.mixxx/mixxxdb.sqlite',
                    onImporting: () => throw StateError('callback failed'),
                  );
                },
                child: const Text('Start import'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start import'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.mixxxImportConfirmTitle), findsOneWidget);
    await tester.tap(find.text(l10n.commonImport));
    await tester.pumpAndSettle();

    expect(outcome, LibraryImportOutcome.failed);
    expect(find.text(l10n.mixxxImportFailed), findsOneWidget);
    expect(find.textContaining('callback failed'), findsOneWidget);
    expect(transport.importMixxxCalls, isEmpty);
  }, semanticsEnabled: false);

  test('summary lists added, updated, and collections', () {
    const report = MixxxImportReport(
      tracksAdded: 3,
      tracksUpdated: 2,
      tracksMissingFiles: 1,
      foldersImported: 1,
      playlistsImported: 1,
      cratesImported: 0,
      collectionsSkipped: 0,
      failed: 0,
      errors: [],
    );
    final summary = mixxxImportSummary(l10n, report);
    expect(summary, contains('3 tracks'));
    expect(summary, contains('2 updated'));
    expect(summary, contains('1 playlist'));
    expect(summary, contains('1 folder'));
    expect(summary, contains('1 missing'));
  });

  test('summary reports already-imported when only updates/skips', () {
    const skipped = MixxxImportReport(
      tracksAdded: 0,
      tracksUpdated: 0,
      tracksMissingFiles: 0,
      foldersImported: 0,
      playlistsImported: 0,
      cratesImported: 0,
      collectionsSkipped: 2,
      failed: 0,
      errors: [],
    );
    expect(mixxxImportSummary(l10n, skipped), l10n.mixxxImportAlreadyImported);

    const updated = MixxxImportReport(
      tracksAdded: 0,
      tracksUpdated: 5,
      tracksMissingFiles: 0,
      foldersImported: 0,
      playlistsImported: 0,
      cratesImported: 0,
      collectionsSkipped: 0,
      failed: 0,
      errors: [],
    );
    expect(
      mixxxImportSummary(l10n, updated),
      l10n.mixxxImportUpdated(l10n.mixxxCountTracks(5), ''),
    );
  });
}
