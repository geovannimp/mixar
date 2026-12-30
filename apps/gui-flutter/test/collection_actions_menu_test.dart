import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/library/collection_actions_menu.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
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

FakeLibraryTransport _newTransport({Exception? deleteCollectionError}) {
  final transport = FakeLibraryTransport(
    collections: const [_playlist],
    deleteCollectionError: deleteCollectionError,
  );
  addTearDown(transport.dispose);
  return transport;
}

/// Mount the collection's three-dot menu with [_playlist] active.
Future<ProviderContainer> _pumpMenu(
  WidgetTester tester, {
  required FakeLibraryTransport transport,
}) async {
  tester.view.physicalSize = const Size(1000, 1200);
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
  return ProviderScope.containerOf(
    tester.element(find.byType(CollectionActionsMenu)),
  );
}

Future<void> _openDeleteConfirm(WidgetTester tester) async {
  await tester.tap(find.byIcon(LucideIcons.ellipsisVertical));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Delete'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('rename sends the new collection name through the transport', (
    tester,
  ) async {
    final transport = _newTransport();
    final container = await _pumpMenu(tester, transport: transport);

    await tester.tap(find.byIcon(LucideIcons.ellipsisVertical));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue);
    expect(editable.controller.text, 'Warmup');
    expect(editable.controller.selection.baseOffset, 0);
    expect(editable.controller.selection.extentOffset, 'Warmup'.length);
    await tester.enterText(find.byType(EditableText), 'Warmup 2');
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    expect(transport.renameCollectionCalls, [
      (collectionId: _playlist.id, name: 'Warmup 2'),
    ]);
    final collections = await container.read(collectionsProvider.future);
    expect(collections.single.name, 'Warmup 2');
  }, semanticsEnabled: false);

  testWidgets('deleting a collection names it and says Delete collection', (
    tester,
  ) async {
    final transport = _newTransport();
    final container = await _pumpMenu(tester, transport: transport);
    container.read(selectedCollectionIdProvider.notifier).set(_playlist.id);

    await _openDeleteConfirm(tester);
    expect(find.text('Delete this collection?'), findsOneWidget);
    expect(find.text('Removed'), findsOneWidget);
    expect(find.text('Warmup and tracks only it uses'), findsOneWidget);
    expect(find.text('Stays'), findsOneWidget);
    expect(
      find.text('Other collections and original audio files on disk'),
      findsOneWidget,
    );
    expect(find.widgetWithText(AppButton, 'Delete collection'), findsOneWidget);
    expect(transport.deleteCollectionCalls, isEmpty);

    await tester.tap(find.text('Delete collection'));
    await tester.pumpAndSettle();

    expect(find.text('Delete this collection?'), findsNothing);
    expect(transport.deleteCollectionCalls, [_playlist.id]);
    expect(container.read(selectedCollectionIdProvider), isNull);
  }, semanticsEnabled: false);

  testWidgets('a failed cleanup still refreshes the collection state', (
    tester,
  ) async {
    final transport = _newTransport(
      deleteCollectionError: Exception('cleanup failed'),
    );
    final container = await _pumpMenu(tester, transport: transport);
    container.read(selectedCollectionIdProvider.notifier).set(_playlist.id);
    await container.read(collectionsProvider.future);
    final loadsBeforeDelete = transport.listCollectionsCalls;

    await _openDeleteConfirm(tester);
    await tester.tap(find.text('Delete collection'));
    await tester.pumpAndSettle();

    expect(transport.deleteCollectionCalls, [_playlist.id]);
    expect(transport.collections, isEmpty);
    expect(container.read(selectedCollectionIdProvider), isNull);
    expect(container.read(appNoticeProvider)?.kind, AppNoticeKind.error);
    // Invalidation drops the cached list; the next read must re-query.
    await container.read(collectionsProvider.future);
    expect(transport.listCollectionsCalls, greaterThan(loadsBeforeDelete));
  }, semanticsEnabled: false);

  testWidgets('cancelling the confirmation keeps the collection', (
    tester,
  ) async {
    final transport = _newTransport();
    await _pumpMenu(tester, transport: transport);

    await _openDeleteConfirm(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Delete this collection?'), findsNothing);
    expect(transport.deleteCollectionCalls, isEmpty);
  }, semanticsEnabled: false);
}
