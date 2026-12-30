import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/widgets/library/create_collection_dialog.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_choice_tiles.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpOpener(
    WidgetTester tester,
    void Function(BuildContext context) onOpen,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => GestureDetector(
              onTap: () => onOpen(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('type is chosen with tiles Folder and Playlist', (tester) async {
    await pumpOpener(tester, (context) {
      unawaited(showCreateCollectionDialog(context));
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(MixarChoiceTiles<CreateCollectionType>), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);
    expect(find.text('Playlist'), findsOneWidget);
    expect(find.text('Smart playlist'), findsNothing);
  });

  testWidgets('changing type keeps the name', (tester) async {
    await pumpOpener(tester, (context) {
      unawaited(showCreateCollectionDialog(context));
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(MixarInput).first, 'Peak time');
    await tester.pump();
    await tester.tap(find.text('Playlist'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(MixarInput, 'Peak time'), findsOneWidget);
  });

  testWidgets('from a history session there is no type', (tester) async {
    await pumpOpener(tester, (context) {
      unawaited(
        showCreateCollectionDialog(
          context,
          input: const CreateCollectionInput(
            initialName: 'Friday set',
            historySessionId: 'session-1',
          ),
        ),
      );
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(MixarChoiceTiles<CreateCollectionType>), findsNothing);
    expect(find.text('Folder'), findsNothing);
    expect(find.text('Playlist'), findsNothing);
    expect(find.text('Sortable'), findsOneWidget);
  });

  testWidgets('main button says Create collection and is off without a name', (
    tester,
  ) async {
    await pumpOpener(tester, (context) {
      unawaited(showCreateCollectionDialog(context));
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final findCreate = find.widgetWithText(AppButton, 'Create collection');
    expect(findCreate, findsOneWidget);
    expect(tester.widget<AppButton>(findCreate).onPress, isNull);

    await tester.enterText(find.byType(MixarInput).first, 'Peak time');
    await tester.pump();
    expect(
      tester.widget<AppButton>(findCreate).onPress,
      isNull,
      reason: 'a folder collection still needs a folder path',
    );

    await tester.tap(find.text('Playlist'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppButton>(findCreate).onPress, isNotNull);
  });

  testWidgets('the first field has focus, and Enter presses the main button', (
    tester,
  ) async {
    late Future<CreateCollectionResult?> pending;
    await pumpOpener(tester, (context) {
      pending = showCreateCollectionDialog(
        context,
        input: const CreateCollectionInput(
          initialName: 'Peak time',
          initialType: CreateCollectionType.playlist,
        ),
      );
    });

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final result = await pending;
    expect(result, isNotNull);
    expect(result!.name, 'Peak time');
    expect(result.type, CreateCollectionType.playlist);
    expect(result.folderPath, isNull);
  });
}
