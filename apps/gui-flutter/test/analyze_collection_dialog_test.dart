import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/analyze_collection_dialog.dart';
import 'package:gui_flutter/widgets/library/collection_actions_menu.dart';
import 'package:gui_flutter/widgets/shell/mixar_checkbox.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

const _folder = LibraryCollectionSummary(
  id: 'folder:1',
  name: 'STEMS FINAL',
  kind: 'folder',
  path: '/music/stems',
  trackCount: 65,
);

const _playlist = LibraryCollectionSummary(
  id: 'playlist:1',
  name: 'Set',
  kind: 'playlist',
  trackCount: 3,
);

Future<void> pumpMenu(
  WidgetTester tester,
  LibraryCollectionSummary collection,
) async {
  final theme = MixarThemeData.dark();
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: Scaffold(
          body: Center(child: CollectionActionsMenu(collection: collection)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('folder menu offers browse, analyze and export', (tester) async {
    await pumpMenu(tester, _folder);
    await tester.tap(find.byIcon(LucideIcons.ellipsisVertical));
    await tester.pumpAndSettle();
    expect(find.text('Browse in Drive'), findsOneWidget);
    expect(find.text('Analyze tracks…'), findsOneWidget);
    expect(find.text('Export to CDJ USB…'), findsOneWidget);
  });

  testWidgets('playlist menu offers analyze and export', (tester) async {
    await pumpMenu(tester, _playlist);
    await tester.tap(find.byIcon(LucideIcons.ellipsisVertical));
    await tester.pumpAndSettle();
    expect(find.text('Browse in Drive'), findsNothing);
    expect(find.text('Analyze tracks…'), findsOneWidget);
    expect(find.text('Export to CDJ USB…'), findsOneWidget);
  });

  testWidgets('analyze opens the options dialog with skip-first copy', (
    tester,
  ) async {
    await pumpMenu(tester, _folder);
    await tester.tap(find.byIcon(LucideIcons.ellipsisVertical));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analyze tracks…'));
    await tester.pumpAndSettle();
    expect(find.text('Analyze STEMS FINAL'), findsOneWidget);
    expect(find.text('Force re-analysis'), findsOneWidget);
    expect(
      find.text('Replaces existing BPM/key and beat grid'),
      findsOneWidget,
    );
    expect(find.text('Also generate stems'), findsOneWidget);
    expect(
      find.text('Queues stems for every track, one at a time'),
      findsOneWidget,
    );
    expect(find.text('Start analysis'), findsOneWidget);
  });

  testWidgets('dialog returns force + stems choices', (tester) async {
    AnalyzeCollectionOptions? result;
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    unawaited(
      showAnalyzeCollectionDialog(
        context,
        collectionName: 'STEMS FINAL',
        trackCount: 65,
      ).then((value) => result = value),
    );
    await tester.pumpAndSettle();
    final checkboxes = find.byType(MixarCheckbox);
    expect(checkboxes, findsNWidgets(2));
    await tester.tap(checkboxes.at(0));
    await tester.pump();
    await tester.tap(checkboxes.at(1));
    await tester.pump();
    await tester.tap(find.text('Start analysis'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.force, isTrue);
    expect(result!.generateStems, isTrue);
  });

  testWidgets('analyze a track: Force re-analysis with its line under it', (
    tester,
  ) async {
    bool? force;
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    unawaited(
      showAnalyzeTrackDialog(
        context,
        trackName: 'Track',
      ).then((value) => force = value),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Existing BPM/key are kept by default; analysis fills missing values only.',
      ),
      findsOneWidget,
    );
    expect(find.text('Force re-analysis'), findsOneWidget);
    expect(
      find.text('Replaces existing BPM/key and beat grid'),
      findsOneWidget,
    );
    expect(find.text('Also generate stems'), findsNothing);
    final checkbox = find.byType(MixarCheckbox);
    expect(checkbox, findsOneWidget);
    await tester.tap(checkbox);
    await tester.pump();
    await tester.tap(find.text('Start analysis'));
    await tester.pumpAndSettle();
    expect(force, isTrue);
  });
}
