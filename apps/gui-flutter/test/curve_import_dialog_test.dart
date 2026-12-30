import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/curve_editor.dart';
import 'package:gui_flutter/src/rust/api/curve_editor.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart';
import 'package:gui_flutter/widgets/curves/curve_import_export_dialog.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_icon_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

class _ImportError implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}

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

  Future<void> openImportWithError(WidgetTester tester, String message) async {
    await pumpOpener(tester, (context) {
      unawaited(
        showImportVirtualDjCurveDialog(
          context,
          importer: ({
            required String crossfaderCurve,
            required String crossfaderCustom,
          }) async => throw _ImportError(message),
        ),
      );
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, 'Import curve'));
    await tester.pumpAndSettle();
  }

  testWidgets('an error that names crossfaderCurve is under that field', (
    tester,
  ) async {
    const message =
        'VirtualDJ `crossfaderCurve` value `wavy` is not a preset name, '
        'a 0..=1 amount, or `custom`';
    await openImportWithError(tester, message);

    final inputs = tester
        .widgetList<MixarInput>(find.byType(MixarInput))
        .toList();
    expect(inputs, hasLength(2));
    expect(inputs[0].errorText, message);
    expect(inputs[1].errorText, isNull);

    final errorRect = tester.getRect(find.text(message));
    final secondFieldTop = tester.getRect(find.byType(MixarInput).at(1)).top;
    expect(errorRect.bottom, lessThanOrEqualTo(secondFieldTop));
  });

  testWidgets('an error that names crossfaderCustom is under that field', (
    tester,
  ) async {
    const message =
        'VirtualDJ `crossfaderCustom` needs at least two points, got 1';
    await openImportWithError(tester, message);

    final inputs = tester
        .widgetList<MixarInput>(find.byType(MixarInput))
        .toList();
    expect(inputs, hasLength(2));
    expect(inputs[0].errorText, isNull);
    expect(inputs[1].errorText, message);
  });

  testWidgets('an error that names both is under crossfaderCustom', (
    tester,
  ) async {
    const message =
        'VirtualDJ `crossfaderCurve` is `custom` but `crossfaderCustom` is empty';
    await openImportWithError(tester, message);

    final inputs = tester
        .widgetList<MixarInput>(find.byType(MixarInput))
        .toList();
    expect(inputs, hasLength(2));
    expect(inputs[0].errorText, isNull);
    expect(inputs[1].errorText, message);
  });

  testWidgets('any other error is above the buttons', (tester) async {
    const message = 'VirtualDJ crossfader fade length 0 must be in (0, 1]';
    await openImportWithError(tester, message);

    final inputs = tester
        .widgetList<MixarInput>(find.byType(MixarInput))
        .toList();
    expect(inputs.every((input) => input.errorText == null), isTrue);
    expect(find.byType(MixarIconRow), findsOneWidget);
    expect(find.text(message), findsOneWidget);

    final errorRect = tester.getRect(find.byType(MixarIconRow));
    final buttonRect = tester.getRect(
      find.widgetWithText(AppButton, 'Import curve'),
    );
    expect(errorRect.bottom, lessThanOrEqualTo(buttonRect.top));
  });

  testWidgets('export Copy says Copied for two seconds', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final group = newCurveGroup(id: 'mine', displayName: 'Mine', channels: 2);
    await pumpOpener(tester, (context) {
      unawaited(
        showExportVirtualDjCurveDialog(
          context,
          group: group,
          exporter: ({required CurveGroupSpec group}) async =>
              const VirtualDjCurveExport(
                crossfaderCurve: 'Custom',
                crossfaderCustom: '0=[1,0]/1=[0,1]',
              ),
        ),
      );
    });
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(MixarDialog), findsOneWidget);
    expect(find.text('0=[1,0]/1=[0,1]'), findsOneWidget);
    expect(find.widgetWithText(AppButton, 'Copy'), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, 'Copy'));
    await tester.pump();
    expect(find.widgetWithText(AppButton, 'Copied'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.widgetWithText(AppButton, 'Copied'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.widgetWithText(AppButton, 'Copy'), findsOneWidget);
  });
}
