import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/collection_actions_menu.dart';
import 'package:gui_flutter/widgets/library/export_cdj_usb_dialog.dart';
import 'package:gui_flutter/widgets/settings/settings_field.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_checkbox.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

const _playlist = LibraryCollectionSummary(
  id: 'pl-warmup',
  name: 'Warmup',
  kind: 'playlist',
  trackCount: 3,
);

const _folder = LibraryCollectionSummary(
  id: 'fo-sets',
  name: 'Sets',
  kind: 'folder',
  path: '/music/sets',
  trackCount: 2,
);

/// Directory picker double: records the dialog titles it was asked with.
class _FakeDirectoryPicker {
  new({this.directory});

  /// Returned path, or `null` for a cancelled pick.
  final String? directory;

  final List<String?> dialogTitles = [];

  Future<String?> call(String? dialogTitle) async {
    dialogTitles.add(dialogTitle);
    return directory;
  }
}

CdjExportReport _report({
  int tracks = 3,
  int tracksReused = 1,
  int playlists = 1,
  int folders = 0,
  int bytesCopied = 2048,
  List<String> errors = const [],
  List<CdjExportWarning> warnings = const [],
}) => CdjExportReport(
  tracks: tracks,
  tracksReused: tracksReused,
  playlists: playlists,
  folders: folders,
  bytesCopied: BigInt.from(bytesCopied),
  errors: errors,
  warnings: warnings,
);

/// Mount an app that opens the export dialog for [collection] on first tap.
Future<void> _pump(
  WidgetTester tester, {
  required FakeLibraryTransport transport,
  LibraryCollectionSummary collection = _playlist,
  _FakeDirectoryPicker? picker,
}) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryTransportProvider.overrideWith((ref) async => transport),
        if (picker != null)
          cdjDirectoryPickerProvider.overrideWithValue(picker.call),
      ],
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => AppButton(
              onPress: () =>
                  showExportCdjUsbDialog(context, collection: collection),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _exportButton(AppLocalizations l10n) =>
    find.widgetWithText(AppButton, l10n.cdjExportConfirmAction);

Finder get _closeButtonFinder => find.ancestor(
  of: find.byIcon(LucideIcons.x),
  matching: find.byType(AppButton),
);

/// Enter a destination and start an export whose future stays pending.
Future<Completer<CdjExportReport>> _startWorking(
  WidgetTester tester,
  FakeLibraryTransport transport,
  AppLocalizations l10n,
) async {
  final completer = Completer<CdjExportReport>();
  transport.exportCdjUsbHandler = (_) => completer.future;
  await tester.enterText(find.byType(MixarInput), '/media/usb');
  await tester.pumpAndSettle();
  await tester.tap(_exportButton(l10n));
  await tester.pump();
  await tester.pump();
  return completer;
}

Future<void> _finishWorking(
  WidgetTester tester,
  Completer<CdjExportReport> completer,
  CdjExportReport report,
) async {
  completer.complete(report);
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final theme = MixarThemeData.dark();

  _menuEntryPointTests(l10n);

  testWidgets('export stays disabled until a destination is set', (
    tester,
  ) async {
    final transport = FakeLibraryTransport();
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);

    expect(find.text(l10n.cdjExportTitle), findsOneWidget);
    expect(find.text('Warmup'), findsOneWidget);
    expect(tester.widget<AppButton>(_exportButton(l10n)).onPress, isNull);

    // The "choose a destination" hint belongs to the destination field itself
    // (directly under the input), not to the dialog body.
    final destinationField = find.ancestor(
      of: find.byType(MixarInput),
      matching: find.byType(SettingsField),
    );
    expect(destinationField, findsOneWidget);
    expect(
      find.descendant(
        of: destinationField,
        matching: find.text(l10n.cdjExportDestinationMissing),
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    expect(tester.widget<AppButton>(_exportButton(l10n)).onPress, isNotNull);
    expect(transport.exportCdjUsbCalls, isEmpty);
  }, semanticsEnabled: false);

  testWidgets('Browse asks the platform directory picker', (tester) async {
    final picker = _FakeDirectoryPicker(directory: '/media/usb');
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => _report(),
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport, picker: picker);

    await _press(tester, find.widgetWithText(AppButton, l10n.cdjExportBrowse));

    expect(picker.dialogTitles, [l10n.cdjExportTitle]);
    expect(find.text('/media/usb'), findsOneWidget);
    expect(tester.widget<AppButton>(_exportButton(l10n)).onPress, isNotNull);
  }, semanticsEnabled: false);

  testWidgets('a cancelled pick leaves the destination empty', (tester) async {
    final transport = FakeLibraryTransport();
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport, picker: _FakeDirectoryPicker());

    await _press(tester, find.widgetWithText(AppButton, l10n.cdjExportBrowse));

    expect(find.text(l10n.cdjExportDestinationMissing), findsOneWidget);
    expect(tester.widget<AppButton>(_exportButton(l10n)).onPress, isNull);
  }, semanticsEnabled: false);

  testWidgets('cancelling the dialog does not export', (tester) async {
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => _report(),
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    await _press(tester, find.text(l10n.settingsCancel));

    expect(transport.exportCdjUsbCalls, isEmpty);
    expect(find.text(l10n.cdjExportTitle), findsNothing);
  }, semanticsEnabled: false);

  testWidgets(
    'a playlist export sends the playlist and keeps the result open',
    (tester) async {
      final transport = FakeLibraryTransport(
        exportCdjUsbHandler: (_) async => _report(),
      );
      addTearDown(transport.dispose);
      await _pump(tester, transport: transport);
      await tester.enterText(find.byType(MixarInput), '/media/usb');
      await tester.pumpAndSettle();

      await _press(tester, _exportButton(l10n));

      expect(transport.exportCdjUsbCalls, hasLength(1));
      final request = transport.exportCdjUsbCalls.single;
      expect(request.destination, '/media/usb');
      expect(request.playlists, ['pl-warmup']);
      expect(request.folders, isEmpty);
      expect(request.refreshFiles, isFalse);
      expect(find.text('Exported'), findsOneWidget);
      expect(find.text(cdjExportSummary(l10n, _report())), findsOneWidget);
      expect(find.widgetWithText(AppButton, 'Done'), findsOneWidget);
      expect(find.text(l10n.cdjExportTitle), findsNothing);
      expect(find.text(l10n.settingsCancel), findsNothing);
      expect(find.text(l10n.cdjExportConfirmAction), findsNothing);
    },
    semanticsEnabled: false,
  );

  testWidgets('a folder export sends the folder collection', (tester) async {
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => _report(folders: 1, bytesCopied: 4096),
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport, collection: _folder);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    await _press(tester, _exportButton(l10n));

    final request = transport.exportCdjUsbCalls.single;
    expect(request.folders, ['fo-sets']);
    expect(request.playlists, isEmpty);
  }, semanticsEnabled: false);

  testWidgets('the Override checkbox reaches the request', (tester) async {
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => _report(),
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    // A checkbox next to its label, with no explanatory hint line.
    expect(find.byType(MixarCheckbox), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MixarCheckbox),
        matching: find.text(l10n.cdjExportOverride),
      ),
      findsOneWidget,
    );

    await _press(tester, find.text(l10n.cdjExportOverride));

    await _press(tester, _exportButton(l10n));

    expect(transport.exportCdjUsbCalls.single.refreshFiles, isTrue);
  }, semanticsEnabled: false);

  testWidgets(
    'working: fields, Cancel, close and Export are off; one "Exporting…"',
    (tester) async {
      final transport = FakeLibraryTransport();
      addTearDown(transport.dispose);
      await _pump(tester, transport: transport);
      final completer = await _startWorking(tester, transport, l10n);

      expect(find.text(l10n.cdjExporting), findsOneWidget);
      expect(find.text(l10n.cdjExportConfirmAction), findsOneWidget);

      expect(
        tester.widget<MixarInput>(find.byType(MixarInput)).enabled,
        isFalse,
      );
      expect(
        tester.widget<MixarCheckbox>(find.byType(MixarCheckbox)).enabled,
        isFalse,
      );
      expect(
        tester
            .widget<AppButton>(
              find.widgetWithText(AppButton, l10n.cdjExportBrowse),
            )
            .onPress,
        isNull,
      );
      expect(
        tester
            .widget<AppButton>(
              find.widgetWithText(AppButton, l10n.settingsCancel),
            )
            .onPress,
        isNull,
      );
      expect(tester.widget<AppButton>(_exportButton(l10n)).onPress, isNull);
      expect(tester.widget<AppButton>(_closeButtonFinder).onPress, isNull);
      expect(
        tester.widget<Text>(find.text('Warmup')).style?.color,
        theme.colors.mutedForeground,
      );

      await _finishWorking(tester, completer, _report());
    },
    semanticsEnabled: false,
  );

  testWidgets('working: progress line stands still under reduced motion', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final transport = FakeLibraryTransport();
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    final completer = await _startWorking(tester, transport, l10n);

    expect(find.text(l10n.cdjExporting), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    final loader = tester.widget<RotationTransition>(
      find.descendant(
        of: find.byType(MLoader),
        matching: find.byType(RotationTransition),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(loader.turns.value, 0);

    await _finishWorking(tester, completer, _report());
  }, semanticsEnabled: false);

  testWidgets(
    'working: Esc, the close button and a press outside do not close it',
    (tester) async {
      final transport = FakeLibraryTransport();
      addTearDown(transport.dispose);
      await _pump(tester, transport: transport);
      final completer = await _startWorking(tester, transport, l10n);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(MixarDialog), findsOneWidget);

      await tester.tap(find.byIcon(LucideIcons.x));
      await tester.pump();
      expect(find.byType(MixarDialog), findsOneWidget);

      final barrier = tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .firstWhere((barrier) => barrier.color == kMixarDialogScrimColor);
      final barrierRect = tester.getRect(find.byWidget(barrier));
      await tester.tapAt(Offset(barrierRect.center.dx, barrierRect.top + 8));
      await tester.pump();
      expect(find.byType(MixarDialog), findsOneWidget);
      expect(find.text(l10n.cdjExporting), findsOneWidget);

      await _finishWorking(tester, completer, _report());
    },
    semanticsEnabled: false,
  );

  testWidgets('working ends: it can be closed again', (tester) async {
    final transport = FakeLibraryTransport();
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    final completer = await _startWorking(tester, transport, l10n);

    expect(tester.widget<AppButton>(_closeButtonFinder).onPress, isNull);
    await _finishWorking(tester, completer, _report());

    expect(find.text('Exported'), findsOneWidget);
    expect(tester.widget<AppButton>(_closeButtonFinder).onPress, isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsNothing);
  }, semanticsEnabled: false);

  testWidgets(
    'done: summary, warnings with headings, one Done button, no toast',
    (tester) async {
      const warningWithSubject = CdjExportWarning(
        subject: 'drop.mp3',
        message: 'No analysis data. The player analyzes it on first load',
      );
      const warningWithoutSubject = CdjExportWarning(
        message:
            'No Mixar export record was found, so its database was rebuilt '
            'from this export',
      );
      final report = _report(
        warnings: const [warningWithSubject, warningWithoutSubject],
      );
      final transport = FakeLibraryTransport(
        exportCdjUsbHandler: (_) async => report,
      );
      addTearDown(transport.dispose);
      await _pump(tester, transport: transport);
      await tester.enterText(find.byType(MixarInput), '/media/usb');
      await tester.pumpAndSettle();

      await _press(tester, _exportButton(l10n));

      expect(find.text('Exported with 2 warnings'), findsOneWidget);
      expect(find.text(cdjExportSummary(l10n, report)), findsOneWidget);
      expect(find.text('drop.mp3'), findsOneWidget);
      expect(
        find.text('No analysis data. The player analyzes it on first load'),
        findsOneWidget,
      );
      expect(find.text('USB drive'), findsOneWidget);
      expect(
        find.text(
          'No Mixar export record was found, so its database was rebuilt '
          'from this export',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(AppButton, 'Done'), findsOneWidget);
      expect(find.text(l10n.settingsCancel), findsNothing);
      expect(find.text(l10n.cdjExportConfirmAction), findsNothing);
      expect(find.text(cdjExportSummary(l10n, report)), findsOneWidget);
      expect(
        find.text('CDJ USB export finished with 2 warning(s)'),
        findsNothing,
      );
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'done: errors come first in the destructive tone, with an errors title',
    (tester) async {
      final report = _report(
        errors: const ['Could not copy track A'],
        warnings: const [
          CdjExportWarning(subject: 'track.mp3', message: 'No analysis data'),
        ],
      );
      final transport = FakeLibraryTransport(
        exportCdjUsbHandler: (_) async => report,
      );
      addTearDown(transport.dispose);
      await _pump(tester, transport: transport);
      await tester.enterText(find.byType(MixarInput), '/media/usb');
      await tester.pumpAndSettle();

      await _press(tester, _exportButton(l10n));

      expect(find.text('Exported with 1 error'), findsOneWidget);
      expect(find.text('Could not copy track A'), findsOneWidget);
      expect(find.text('No analysis data'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Could not copy track A')).dy,
        lessThan(tester.getTopLeft(find.text('No analysis data')).dy),
      );
      expect(
        tester.widget<Icon>(find.byIcon(LucideIcons.circleAlert)).color,
        theme.colors.destructive,
      );
      expect(
        tester.widget<Icon>(find.byIcon(LucideIcons.triangleAlert)).color,
        theme.colors.cueOn,
      );
    },
    semanticsEnabled: false,
  );

  testWidgets('done: 40 warnings scroll and Done stays visible', (
    tester,
  ) async {
    final warnings = List.generate(
      40,
      (i) => CdjExportWarning(
        subject: 'track-$i.mp3',
        message: 'Warning number $i',
      ),
    );
    final report = _report(warnings: warnings);
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => report,
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    await _press(tester, _exportButton(l10n));

    final doneButton = find.widgetWithText(AppButton, 'Done');
    expect(find.text('Exported with 40 warnings'), findsOneWidget);
    expect(doneButton.hitTestable(), findsOneWidget);
    expect(find.text('Warning number 39').hitTestable(), findsNothing);
    final doneRect = tester.getRect(doneButton);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -3000),
    );
    await tester.pumpAndSettle();

    expect(find.text('Warning number 39').hitTestable(), findsOneWidget);
    expect(doneButton.hitTestable(), findsOneWidget);
    expect(tester.getRect(doneButton), doneRect);
  }, semanticsEnabled: false);

  testWidgets('one warning reads "Exported with 1 warning"', (tester) async {
    const warning = CdjExportWarning(message: 'No analysis data');
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => _report(warnings: const [warning]),
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    await _press(tester, _exportButton(l10n));

    expect(find.text('Exported with 1 warning'), findsOneWidget);
    expect(find.text('Exported with 1 warnings'), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('failed: reason, Close and Try again; '
      'Try again exports with the same fields', (tester) async {
    var calls = 0;
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async {
        calls++;
        if (calls == 1) {
          throw StateError('drive unplugged');
        }
        return _report();
      },
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();
    await _press(tester, find.text(l10n.cdjExportOverride));
    await _press(tester, _exportButton(l10n));

    expect(find.text(l10n.cdjExportFailed), findsOneWidget);
    expect(find.textContaining('drive unplugged'), findsOneWidget);
    expect(find.byType(MixarInput), findsNothing);
    expect(find.widgetWithText(AppButton, 'Close'), findsOneWidget);
    expect(find.widgetWithText(AppButton, 'Try again'), findsOneWidget);
    expect(find.text(l10n.settingsCancel), findsNothing);
    expect(find.text(l10n.cdjExportConfirmAction), findsNothing);

    await _press(tester, find.widgetWithText(AppButton, 'Try again'));

    expect(transport.exportCdjUsbCalls, hasLength(2));
    for (final request in transport.exportCdjUsbCalls) {
      expect(request.destination, '/media/usb');
      expect(request.playlists, ['pl-warmup']);
      expect(request.folders, isEmpty);
      expect(request.refreshFiles, isTrue);
    }
    expect(find.text('Exported'), findsOneWidget);
    expect(find.text(cdjExportSummary(l10n, _report())), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('failed: Close dismisses the dialog without retrying', (
    tester,
  ) async {
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => throw StateError('drive unplugged'),
    );
    addTearDown(transport.dispose);
    await _pump(tester, transport: transport);
    await tester.enterText(find.byType(MixarInput), '/media/usb');
    await tester.pumpAndSettle();

    await _press(tester, _exportButton(l10n));
    expect(find.text(l10n.cdjExportFailed), findsOneWidget);

    await _press(tester, find.widgetWithText(AppButton, 'Close'));

    expect(transport.exportCdjUsbCalls, hasLength(1));
    expect(find.byType(MixarDialog), findsNothing);
  }, semanticsEnabled: false);

  test('summary lists tracks, reused files, collections, and bytes', () {
    final summary = cdjExportSummary(l10n, _report(folders: 1));
    expect(summary, contains('3 tracks'));
    expect(summary, contains('1 reused'));
    expect(summary, contains('1 playlist'));
    expect(summary, contains('1 folder'));
    expect(summary, contains('2.0 KB copied'));
  });

  test('summary reports nothing when the export wrote nothing', () {
    final summary = cdjExportSummary(
      l10n,
      _report(tracks: 0, tracksReused: 0, playlists: 0, bytesCopied: 0),
    );
    expect(summary, l10n.cdjExportNothing);
  });
}

/// The entry point itself: the collection's three-dot menu opens the dialog.
void _menuEntryPointTests(AppLocalizations l10n) {
  testWidgets('the collection menu opens the export dialog', (tester) async {
    final transport = FakeLibraryTransport(
      exportCdjUsbHandler: (_) async => _report(),
    );
    addTearDown(transport.dispose);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryTransportProvider.overrideWith((ref) async => transport),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: const Scaffold(
            body: Center(child: CollectionActionsMenu(collection: _playlist)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _press(tester, find.byIcon(LucideIcons.ellipsisVertical));
    expect(find.text('Export to CDJ USB…'), findsOneWidget);

    await _press(tester, find.text('Export to CDJ USB…'));

    expect(find.text(l10n.cdjExportTitle), findsOneWidget);
    expect(find.text('Warmup'), findsOneWidget);
    expect(find.text(l10n.cdjExportDestinationMissing), findsOneWidget);
  }, semanticsEnabled: false);
}
