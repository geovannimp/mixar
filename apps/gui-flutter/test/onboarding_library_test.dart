import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/android_media_access.dart';
import 'package:gui_flutter/core/utils/library_import_actions.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_library_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart'
    show mixxxDatabasePathProvider;
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart'
    show rekordboxDatabasePathProvider;
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

const _mixxxPath = '/home/me/.mixxx/mixxxdb.sqlite';
const _rekordboxPath = '/home/me/Library/Pioneer/rekordbox/master.db';
const _genericMissing =
    'No other mixing software library was found on this computer. '
    'You can check this in Settings.';

MixxxImportPreview _mixxxPreview(String dbPath) => MixxxImportPreview(
  dbPath: dbPath,
  trackCount: 3,
  missingFileCount: 1,
  playlistCount: 2,
  crateCount: 1,
  folderCount: 0,
);

RekordboxImportPreview _rekordboxPreview(String dbPath) =>
    RekordboxImportPreview(
      dbPath: dbPath,
      trackCount: 4,
      missingFileCount: 0,
      playlistCount: 1,
      smartPlaylistCount: 1,
      folderCount: 0,
      hotCueCount: 2,
      loopCount: 1,
    );

AddFolderCollectionResult _folderResult(
  String name, {
  int added = 5,
  int updated = 0,
  int skipped = 0,
  int failed = 0,
}) => AddFolderCollectionResult(
  collection: LibraryCollectionSummary(
    id: 'collection-1',
    name: name,
    kind: 'folder',
    path: '/home/me/Music',
    trackCount: added,
  ),
  added: added,
  updated: updated,
  skipped: skipped,
  failed: failed,
);

void main() {
  Future<FakeLibraryTransport> pumpLibrary(
    WidgetTester tester, {
    Future<String?> Function()? mixxxProbe,
    Future<String?> Function()? rekordboxProbe,
    FakeLibraryTransport? transport,
    MixxxImportPreviewLoader? mixxxPreview,
    RekordboxImportPreviewLoader? rekordboxPreview,
    DirectoryPicker? directoryPicker,
    Size size = const Size(1280, 800),
    bool audioAccessGranted = true,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    const mediaChannel = MethodChannel(androidMediaAccessChannel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          mediaChannel,
          (_) async => audioAccessGranted,
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(mediaChannel, null),
    );

    final fake = transport ?? FakeLibraryTransport();
    final overrides = <Override>[
      mixxxDatabasePathProvider.overrideWith(
        (_) => mixxxProbe == null ? Future<String?>.value() : mixxxProbe(),
      ),
      rekordboxDatabasePathProvider.overrideWith(
        (_) =>
            rekordboxProbe == null ? Future<String?>.value() : rekordboxProbe(),
      ),
      libraryTransportProvider.overrideWith((_) async => fake),
      mixxxImportPreviewProvider.overrideWithValue(
        mixxxPreview ?? ({required dbPath}) async => _mixxxPreview(dbPath),
      ),
      rekordboxImportPreviewProvider.overrideWithValue(
        rekordboxPreview ??
            ({required dbPath}) async => _rekordboxPreview(dbPath),
      ),
      directoryPickerProvider.overrideWithValue(
        directoryPicker ?? ({dialogTitle}) async => null,
      ),
    ];
    final container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          locale: locale,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: OnboardingLayoutScope(
                mode: onboardingLayoutModeFor(size),
                child: const OnboardingLibraryStep(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('both libraries found show two import cards and folder pill', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => _rekordboxPath,
    );

    expect(find.text('Bring your library'), findsOneWidget);
    expect(
      find.text(
        'Mixar found music from other DJ apps. Import it to keep your '
        'playlists. No files are moved.',
      ),
      findsOneWidget,
    );
    expect(find.text('Rekordbox'), findsOneWidget);
    expect(find.text('Mixxx'), findsOneWidget);
    expect(
      find.text('Found on this computer. Click to import.'),
      findsNWidgets(2),
    );
    expect(find.byType(OnboardingLibraryPicture), findsNWidgets(2));
    expect(find.text('Music somewhere else?'), findsOneWidget);
    expect(find.text('Choose a music folder'), findsOneWidget);
    expect(find.text(_genericMissing), findsNothing);

    final tiles = tester
        .widgetList<OnboardingChoiceTile>(find.byType(OnboardingChoiceTile))
        .toList();
    expect(tiles, hasLength(2));
    expect(tiles.every((tile) => tile.width == null), isTrue);
    expect(
      tester.getSize(find.byType(OnboardingChoiceTile).first),
      const Size(460, 288),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('one found library gets one card and the generic missing line', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => null,
    );

    expect(find.text('Bring your library'), findsOneWidget);
    expect(find.text('Mixxx'), findsOneWidget);
    expect(find.text('Rekordbox'), findsNothing);
    expect(find.textContaining('Rekordbox'), findsNothing);
    expect(find.text(_genericMissing), findsOneWidget);
    final card = tester.getRect(find.byType(OnboardingChoiceTile));
    expect(card.size, const Size(460, 288));
    expect(card.center.dx, closeTo(640, 0.01));
  });

  testWidgets('one missing Mixxx shows the generic missing line', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      mixxxProbe: () async => null,
      rekordboxProbe: () async => _rekordboxPath,
    );

    expect(find.text('Rekordbox'), findsOneWidget);
    expect(find.text('Mixxx'), findsNothing);
    expect(find.textContaining('Mixxx'), findsNothing);
    expect(find.text(_genericMissing), findsOneWidget);
  });

  testWidgets('nothing found offers only the folder card and generic missing '
      'line', (tester) async {
    await pumpLibrary(tester);

    expect(find.text('Bring your music'), findsOneWidget);
    expect(
      find.text('Choose a folder of tracks. Your files are never moved.'),
      findsOneWidget,
    );
    expect(find.byType(OnboardingLibraryPicture), findsNothing);
    expect(find.byType(OnboardingFolderPicture), findsOneWidget);
    expect(find.textContaining('Mixxx'), findsNothing);
    expect(find.textContaining('Rekordbox'), findsNothing);
    expect(find.text(_genericMissing), findsOneWidget);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.width, isNull);
    expect(tile.title, 'Choose a music folder');
    expect(tile.subtitle, 'Mixar reads the files where they are.');
    expect(tile.leadingIcon, LucideIcons.folderOpen);
    expect(find.byType(OnboardingChoiceTile), findsOneWidget);
    expect(tester.getSize(find.byType(OnboardingChoiceTile)).width, 372);
  });

  testWidgets('loading and failed probes stay looking without a missing line', (
    tester,
  ) async {
    final pending = Completer<String?>();
    await pumpLibrary(
      tester,
      mixxxProbe: () => pending.future,
      rekordboxProbe: () => pending.future,
    );
    expect(find.text('Bring your music'), findsOneWidget);
    expect(
      find.text('Choose a folder of tracks. Your files are never moved.'),
      findsOneWidget,
    );
    expect(find.byType(OnboardingChoiceTile), findsOneWidget);
    expect(find.text(_genericMissing), findsNothing);

    await pumpLibrary(
      tester,
      mixxxProbe: () async => throw StateError('bridge unavailable'),
      rekordboxProbe: () async => throw StateError('bridge unavailable'),
    );
    expect(find.text('Bring your music'), findsOneWidget);
    expect(find.byType(OnboardingChoiceTile), findsOneWidget);
    expect(find.text(_genericMissing), findsNothing);
  });

  testWidgets(
    'one found library shows while the other probe still looks or errors',
    (tester) async {
      final pending = Completer<String?>();
      await pumpLibrary(
        tester,
        mixxxProbe: () async => _mixxxPath,
        rekordboxProbe: () => pending.future,
      );
      expect(find.text('Bring your library'), findsOneWidget);
      expect(find.text('Mixxx'), findsOneWidget);
      expect(find.text('Rekordbox'), findsNothing);
      expect(find.byType(OnboardingLibraryPicture), findsOneWidget);
      expect(find.text(_genericMissing), findsNothing);
      expect(find.text('Choose a music folder'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpLibrary(
        tester,
        mixxxProbe: () async => _mixxxPath,
        rekordboxProbe: () async => throw StateError('bridge unavailable'),
      );
      expect(find.text('Bring your library'), findsOneWidget);
      expect(find.text('Mixxx'), findsOneWidget);
      expect(find.text('Rekordbox'), findsNothing);
      expect(find.byType(OnboardingLibraryPicture), findsOneWidget);
      expect(find.text(_genericMissing), findsNothing);
      expect(find.text('Choose a music folder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wide import cards stay side by side and shrink to fit', (
    tester,
  ) async {
    for (final (size, expectedWidth) in [
      (const Size(1280, 800), 460.0),
      (const Size(1024, 768), 420.0),
    ]) {
      await pumpLibrary(
        tester,
        size: size,
        mixxxProbe: () async => _mixxxPath,
        rekordboxProbe: () async => _rekordboxPath,
      );

      final tiles = find.byType(OnboardingChoiceTile);
      expect(tiles, findsNWidgets(2));
      final first = tester.getRect(tiles.at(0));
      final second = tester.getRect(tiles.at(1));
      expect(first.top, second.top);
      expect(first.width, closeTo(expectedWidth, 0.01));
      expect(second.width, closeTo(expectedWidth, 0.01));
      expect(first.height, 288);
      expect(second.height, 288);
      expect(second.left - first.right, closeTo(24, 0.01));
      expect(first.left, closeTo(size.width - second.right, 0.01));
      expect(
        tester.getTopLeft(find.text('Rekordbox')).dx,
        lessThan(tester.getTopLeft(find.text('Mixxx')).dx),
      );
      expect(tester.takeException(), isNull);
    }

    await pumpLibrary(
      tester,
      size: const Size(1024, 768),
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => null,
    );
    final single = tester.getRect(find.byType(OnboardingChoiceTile));
    expect(single.size, const Size(460, 288));
    expect(single.center.dx, closeTo(512, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow library stacks rows and the folder action vertically', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      size: const Size(390, 844),
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => _rekordboxPath,
    );

    final tiles = find.byType(OnboardingChoiceTile);
    expect(tiles, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      expect(tester.getSize(tiles.at(index)), const Size(342, 88));
    }
    expect(
      tester.getTopLeft(find.text('Music somewhere else?')).dy,
      lessThan(tester.getTopLeft(find.text('Choose a music folder')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow library rows fill width minus padding at 600 wide', (
    tester,
  ) async {
    await pumpLibrary(tester, size: const Size(600, 844));
    var tile = find.byType(OnboardingChoiceTile);
    expect(tile, findsOneWidget);
    expect(tester.getSize(tile), const Size(552, 88));
    expect(tester.getTopLeft(tile).dx, 24);
    expect(tester.widget<OnboardingChoiceTile>(tile).width, isNull);

    await pumpLibrary(
      tester,
      size: const Size(600, 844),
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => null,
    );
    tile = find.byType(OnboardingChoiceTile);
    expect(tile, findsOneWidget);
    expect(tester.getSize(tile), const Size(552, 88));
    expect(tester.getTopLeft(tile).dx, 24);
    expect(tester.widget<OnboardingChoiceTile>(tile).width, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short library rows fill available width without fixed 460', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      size: const Size(932, 430),
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => _rekordboxPath,
    );
    var tiles = find.byType(OnboardingChoiceTile);
    expect(tiles, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      expect(tester.getSize(tiles.at(index)), const Size(436, 88));
      expect(
        tester.widget<OnboardingChoiceTile>(tiles.at(index)).width,
        isNull,
      );
    }
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpLibrary(
      tester,
      size: const Size(932, 430),
      mixxxProbe: () async => _mixxxPath,
      rekordboxProbe: () async => null,
    );
    tiles = find.byType(OnboardingChoiceTile);
    expect(tiles, findsOneWidget);
    expect(tester.getSize(tiles.first), const Size(460, 88));
    expect(tester.widget<OnboardingChoiceTile>(tiles.first).width, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'importing a found library confirms, shows busy and marks it done',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final import = Completer<MixxxImportReport>();
      var pickerCalls = 0;
      final transport = FakeLibraryTransport(
        importMixxxLibraryHandler: ({required dbPath}) => import.future,
      );
      await pumpLibrary(
        tester,
        mixxxProbe: () async => _mixxxPath,
        rekordboxProbe: () async => null,
        transport: transport,
        directoryPicker: ({dialogTitle}) async {
          pickerCalls++;
          return null;
        },
      );

      await tester.tap(find.byType(OnboardingChoiceTile));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Import from Mixxx?'), findsOneWidget);
      expect(
        find.textContaining('3 tracks (1 missing), 2 playlists, 1 crate'),
        findsOneWidget,
      );
      expect(find.byType(MLoader), findsOneWidget);

      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(transport.importMixxxCalls, [_mixxxPath]);
      expect(find.byType(MLoader), findsOneWidget);
      expect(find.bySemanticsLabel('Mixxx. Importing…'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Mixxx. Found on this computer. Click to import.',
        ),
        findsNothing,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Mixxx. Importing…')),
        isSemantics(
          label: 'Mixxx. Importing…',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          isLiveRegion: true,
        ),
      );

      // Only one library/folder action at a time: tapping the folder pill while
      // the import is running must not open the picker or start a dialog.
      await tester.tap(find.text('Choose a music folder'), warnIfMissed: false);
      await tester.pump();
      expect(pickerCalls, 0);
      expect(find.text('Import from Mixxx?'), findsNothing);

      import.complete(
        const MixxxImportReport(
          tracksAdded: 3,
          tracksUpdated: 0,
          tracksMissingFiles: 1,
          foldersImported: 0,
          playlistsImported: 2,
          cratesImported: 1,
          collectionsSkipped: 0,
          failed: 0,
          errors: [],
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(MLoader), findsNothing);
      expect(
        find.descendant(
          of: find.byType(OnboardingChoiceTile),
          matching: find.byIcon(LucideIcons.check),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Imported 3 tracks, 2 playlists, 1 crate from Mixxx (1 missing)',
        ),
        findsOneWidget,
      );
      final tile = tester.widget<OnboardingChoiceTile>(
        find.byType(OnboardingChoiceTile),
      );
      expect(tile.selected, isTrue);
      expect(tile.busy, isFalse);
      semantics.dispose();
    },
  );

  testWidgets('Rekordbox import uses the Rekordbox confirmation and copy', (
    tester,
  ) async {
    final transport = FakeLibraryTransport(
      importRekordboxLibraryHandler: ({required dbPath}) async =>
          const RekordboxImportReport(
            tracksAdded: 4,
            tracksUpdated: 0,
            tracksMissingFiles: 0,
            playlistsImported: 1,
            collectionsSkipped: 0,
            hotCuesImported: 2,
            loopsImported: 1,
            failed: 0,
            errors: [],
          ),
    );
    await pumpLibrary(
      tester,
      mixxxProbe: () async => null,
      rekordboxProbe: () async => _rekordboxPath,
      transport: transport,
    );

    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Import from Rekordbox?'), findsOneWidget);
    await tester.tap(find.text('Import'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(transport.importRekordboxCalls, [_rekordboxPath]);
    expect(
      find.textContaining(
        'Imported 4 tracks, 1 playlist, 2 hot cues, 1 loop from Rekordbox',
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsOneWidget,
    );
  });

  testWidgets('cancelling the import confirmation reverts to idle', (
    tester,
  ) async {
    final transport = FakeLibraryTransport();
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      transport: transport,
    );

    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(transport.importMixxxCalls, isEmpty);
    expect(find.byType(MLoader), findsNothing);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
    expect(tile.busy, isFalse);
  });

  testWidgets('import preview failure keeps an error toast and reverts', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      mixxxPreview: ({required dbPath}) async =>
          throw StateError('preview failed'),
    );

    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pumpAndSettle();

    expect(find.text('Could not read Mixxx library'), findsOneWidget);
    expect(find.textContaining('preview failed'), findsOneWidget);
    expect(find.byType(MLoader), findsNothing);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsNothing,
    );
  });

  testWidgets('import transport failure keeps an error toast and reverts', (
    tester,
  ) async {
    final transport = FakeLibraryTransport(
      importMixxxLibraryHandler: ({required dbPath}) async =>
          throw Exception('disk error'),
    );
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      transport: transport,
    );

    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Import'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Mixxx import failed'), findsOneWidget);
    expect(find.textContaining('disk error'), findsOneWidget);
    expect(find.byType(MLoader), findsNothing);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsNothing,
    );
  });

  testWidgets('an import report with failed entries keeps errors and reverts', (
    tester,
  ) async {
    final transport = FakeLibraryTransport(
      importMixxxLibraryHandler: ({required dbPath}) async =>
          const MixxxImportReport(
            tracksAdded: 1,
            tracksUpdated: 0,
            tracksMissingFiles: 0,
            foldersImported: 0,
            playlistsImported: 0,
            cratesImported: 0,
            collectionsSkipped: 0,
            failed: 1,
            errors: ['track 2 failed'],
          ),
    );
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      transport: transport,
    );

    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Import'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Mixxx import finished with 1 error(s)'), findsOneWidget);
    expect(find.text('track 2 failed'), findsOneWidget);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsNothing,
    );
  });

  testWidgets('choosing a folder shows busy, names it and marks it done', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final add = Completer<AddFolderCollectionResult>();
    var title = '';
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) => add.future,
    );
    await pumpLibrary(
      tester,
      transport: transport,
      directoryPicker: ({dialogTitle}) async {
        title = dialogTitle ?? '';
        return '/home/me/Music';
      },
    );

    await tester.tap(find.text('Choose a music folder'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(MLoader), findsOneWidget);
    expect(find.bySemanticsLabel('Adding folder…'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Choose a music folder. Mixar reads the files where they are.',
      ),
      findsNothing,
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Adding folder…')),
      isSemantics(
        label: 'Adding folder…',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        isLiveRegion: true,
      ),
    );
    expect(title, 'Choose a music folder');
    expect(transport.addFolderCollectionCalls, hasLength(1));
    expect(
      transport.addFolderCollectionCalls.single.folderPath,
      '/home/me/Music',
    );
    expect(transport.addFolderCollectionCalls.single.scanFolderTree, isTrue);

    // A second tap while the folder is being added is ignored.
    await tester.tap(find.text('Choose a music folder'), warnIfMissed: false);
    await tester.pump();
    expect(transport.addFolderCollectionCalls, hasLength(1));

    add.complete(_folderResult('Summer Mix'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byType(MLoader), findsNothing);
    expect(
      find.text('Added “Summer Mix”. Pick another folder if you want more.'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsOneWidget,
    );
    expect(find.text('Folder added'), findsOneWidget);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isTrue);
    semantics.dispose();
  });

  testWidgets('folder busy semantics are localized in Portuguese', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final add = Completer<AddFolderCollectionResult>();
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) => add.future,
    );
    await pumpLibrary(
      tester,
      locale: const Locale('pt', 'BR'),
      transport: transport,
      directoryPicker: ({dialogTitle}) async => '/home/me/Música',
    );

    await tester.tap(find.text('Escolher uma pasta de música'));
    await tester.pump();
    await tester.pump();

    expect(find.bySemanticsLabel('Adicionando pasta…'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading…'), findsNothing);
    expect(find.bySemanticsLabel('Carregando…'), findsNothing);

    add.complete(_folderResult('Música'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(MLoader), findsNothing);
    semantics.dispose();
  });

  testWidgets('folder success in found state names the added folder', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final add = Completer<AddFolderCollectionResult>();
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) => add.future,
    );
    await pumpLibrary(
      tester,
      mixxxProbe: () async => _mixxxPath,
      transport: transport,
      directoryPicker: ({dialogTitle}) async => '/home/me/Club',
    );

    await tester.tap(find.text('Choose a music folder'));
    await tester.pump();
    await tester.pump();

    expect(find.bySemanticsLabel('Adding folder…'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Choose a music folder'),
      findsNothing,
      reason: 'the busy button drops the idle action label',
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Adding folder…')),
      isSemantics(
        label: 'Adding folder…',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        isLiveRegion: true,
      ),
    );

    add.complete(_folderResult('Club'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.text('Added “Club”. Pick another folder if you want more.'),
      findsOneWidget,
    );
    expect(find.text('Folder added'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('skipped-only folder scan counts as added', (tester) async {
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) async => _folderResult('Duplicates', added: 0, skipped: 2),
    );
    await pumpLibrary(
      tester,
      transport: transport,
      directoryPicker: ({dialogTitle}) async => '/home/me/Duplicates',
    );
    await tester.tap(find.text('Choose a music folder'));
    await tester.pumpAndSettle();

    expect(find.text('Folder added'), findsOneWidget);
    expect(find.text('Could not add that folder'), findsNothing);
    expect(
      find.text('Added “Duplicates”. Pick another folder if you want more.'),
      findsOneWidget,
    );
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isTrue);
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsOneWidget,
    );
  });

  testWidgets('empty folder reverts with an error toast', (tester) async {
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) async => _folderResult('Empty', added: 0),
    );
    await pumpLibrary(
      tester,
      transport: transport,
      directoryPicker: ({dialogTitle}) async => '/home/me/Empty',
    );
    await tester.tap(find.text('Choose a music folder'));
    await tester.pumpAndSettle();
    expect(find.text('Could not add that folder'), findsOneWidget);
    expect(find.text('No audio files found in “Empty”.'), findsOneWidget);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsNothing,
    );
  });

  testWidgets('a picker exception reverts with an error toast', (tester) async {
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) async => throw Exception('boom'),
    );
    await pumpLibrary(
      tester,
      transport: transport,
      directoryPicker: ({dialogTitle}) async => '/home/me/Broken',
    );
    await tester.tap(find.text('Choose a music folder'));
    await tester.pumpAndSettle();
    expect(find.text('Could not add that folder'), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
  });

  testWidgets('cancelling the folder picker leaves the tile idle', (
    tester,
  ) async {
    final transport = FakeLibraryTransport();
    await pumpLibrary(
      tester,
      transport: transport,
      directoryPicker: ({dialogTitle}) async => null,
    );

    await tester.tap(find.text('Choose a music folder'));
    await tester.pumpAndSettle();

    expect(transport.addFolderCollectionCalls, isEmpty);
    expect(find.byType(MLoader), findsNothing);
    expect(find.text('Folder added'), findsNothing);
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isFalse);
    expect(tile.busy, isFalse);
  });

  testWidgets('Android media permission refusal stops before the picker', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      var pickerCalls = 0;
      final transport = FakeLibraryTransport();
      await pumpLibrary(
        tester,
        transport: transport,
        audioAccessGranted: false,
        directoryPicker: ({dialogTitle}) async {
          pickerCalls++;
          return '/home/me/Music';
        },
      );

      await tester.tap(find.text('Choose a music folder'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(pickerCalls, 0);
      expect(transport.addFolderCollectionCalls, isEmpty);
      expect(find.text('Could not add that folder'), findsOneWidget);
      expect(
        find.text(
          'Mixar needs access to your audio files to read a folder. Allow '
          'music access for Mixar in system settings, then try again.',
        ),
        findsOneWidget,
      );
      final tile = tester.widget<OnboardingChoiceTile>(
        find.byType(OnboardingChoiceTile),
      );
      expect(tile.selected, isFalse);
      expect(find.byType(MLoader), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'Android media permission refusal toast is localized in Portuguese',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await pumpLibrary(
          tester,
          locale: const Locale('pt', 'BR'),
          audioAccessGranted: false,
          directoryPicker: ({dialogTitle}) async => '/home/me/Música',
        );

        await tester.tap(find.text('Escolher uma pasta de música'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(
          find.text('Não foi possível adicionar essa pasta'),
          findsOneWidget,
        );
        expect(
          find.text(
            'O Mixar precisa de acesso aos seus arquivos de áudio para '
            'ler uma pasta. Permita o acesso à música para o Mixar nas '
            'configurações do sistema e tente novamente.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Mixar needs access to your audio files'),
          findsNothing,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('empty folder notice is localized in Portuguese', (tester) async {
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler: ({
        required folderPath,
        required scanFolderTree,
        name,
      }) async => _folderResult('Vazia', added: 0),
    );
    await pumpLibrary(
      tester,
      locale: const Locale('pt', 'BR'),
      transport: transport,
      directoryPicker: ({dialogTitle}) async => '/home/me/Vazia',
    );

    await tester.tap(find.text('Escolher uma pasta de música'));
    await tester.pumpAndSettle();

    expect(find.text('Não foi possível adicionar essa pasta'), findsOneWidget);
    expect(
      find.text('Nenhum arquivo de áudio encontrado em “Vazia”.'),
      findsOneWidget,
    );
    expect(find.text('No audio files found in “Vazia”.'), findsNothing);
  });

  testWidgets(
    'unreadable folder notice is localized in Portuguese with plural',
    (tester) async {
      final transport = FakeLibraryTransport(
        addFolderCollectionHandler: ({
          required folderPath,
          required scanFolderTree,
          name,
        }) async => _folderResult('Música', added: 0, failed: 2),
      );
      await pumpLibrary(
        tester,
        locale: const Locale('pt', 'BR'),
        transport: transport,
        directoryPicker: ({dialogTitle}) async => '/home/me/Música',
      );

      await tester.tap(find.text('Escolher uma pasta de música'));
      await tester.pumpAndSettle();

      expect(
        find.text('Não foi possível adicionar essa pasta'),
        findsOneWidget,
      );
      expect(
        find.text('Não foi possível ler 2 arquivos em “Música”.'),
        findsOneWidget,
      );
      expect(find.text('Could not read 2 files in “Música”.'), findsNothing);
    },
  );
}
