import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/widgets/settings/settings_session_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_switch.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  testWidgets('history fields show when enabled and hide when disabled', (
    tester,
  ) async {
    var draft = defaultAppSettings();
    expect(draft.historyEnabled, isTrue);

    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) {
                return SettingsSessionPanel(
                  draft: draft,
                  onChanged: (next) => setState(() => draft = next),
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('Performance history'), findsOneWidget);
    expect(find.text('Session idle timeout'), findsOneWidget);
    expect(find.text('Minimum play duration'), findsOneWidget);
    expect(find.text('Minimum effective deck volume'), findsOneWidget);

    await tester.tap(find.byType(MixarSwitch));
    await tester.pumpAndSettle();

    expect(draft.historyEnabled, isFalse);
    expect(find.text('Session idle timeout'), findsNothing);
    expect(find.text('Minimum play duration'), findsNothing);
    expect(find.text('Minimum effective deck volume'), findsNothing);

    await tester.tap(find.byType(MixarSwitch));
    await tester.pumpAndSettle();

    expect(draft.historyEnabled, isTrue);
    expect(find.text('Session idle timeout'), findsOneWidget);
    expect(find.text('Minimum play duration'), findsOneWidget);
    expect(find.text('Minimum effective deck volume'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('input controllers follow incoming draft updates after editing', (
    tester,
  ) async {
    var draft = defaultAppSettings();
    late StateSetter rebuild;
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return SettingsSessionPanel(
                  draft: draft,
                  onChanged: (next) => setState(() => draft = next),
                );
              },
            ),
          ),
        ),
      ),
    );

    final idleInput = find.byType(MixarInput).first;
    await tester.enterText(idleInput, '45');
    await tester.pumpAndSettle();
    expect(draft.historySessionIdleMinutes, 45);
    expect(tester.widget<MixarInput>(idleInput).controller!.text, '45');

    // An external/adopted draft change (or Discard) replaces the visible text.
    rebuild(
      () => draft = copyAppSettings(draft, historySessionIdleMinutes: 12),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<MixarInput>(idleInput).controller!.text, '12');
    expect(
      tester.widget<MixarInput>(idleInput).controller!.selection.baseOffset,
      lessThanOrEqualTo(2),
    );
  }, semanticsEnabled: false);
}
