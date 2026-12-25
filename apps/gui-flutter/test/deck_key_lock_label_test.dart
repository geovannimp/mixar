import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/widgets/mixer/deck_key_lock_label.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpLabel(WidgetTester tester, {required bool keyLock}) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: Scaffold(
          body: Center(
            child: DeckKeyLockLabel(keyLabel: 'F#m', keyLock: keyLock),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('inline key lock semantics announce key and lock state once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpLabel(tester, keyLock: true);
      expect(find.bySemanticsLabel('F#m, Key lock on'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('F#m')), findsOneWidget);
      expect(find.text('F#m'), findsOneWidget);

      await pumpLabel(tester, keyLock: false);
      expect(find.bySemanticsLabel('F#m, Key lock off'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('F#m')), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });
}
