import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  testWidgets(
    'MLoader uses loaderCircle at md body size; color override wins',
    (tester) async {
      final base = MixarThemeData.dark();
      final theme = base;
      const override = Color(0xFF00FF00);
      await tester.pumpWidget(
        MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(base),
          home: const Scaffold(
            body: IconTheme(
              data: IconThemeData(color: Color(0xFFFF0000), size: 99),
              child: MLoader(color: override),
            ),
          ),
        ),
      );
      await tester.pump();

      final icon = tester.widget<Icon>(find.byIcon(LucideIcons.loaderCircle));
      expect(icon.color, override);
      expect(icon.size, theme.typography.body.md.fontSize);
    },
  );

  testWidgets(
    'stays still under reduced motion and resumes when motion returns',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final base = MixarThemeData.dark();
      Widget host({required bool disableAnimations}) => MaterialApp(
        theme: materialUiThemeFromMixar(base),
        builder: mixarMaterialAppBuilder(base),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: const Scaffold(
            body: Center(child: MLoader(semanticsLabel: 'Loading…')),
          ),
        ),
      );

      await tester.pumpWidget(host(disableAnimations: true));
      await tester.pump();
      expect(find.byIcon(LucideIcons.loaderCircle), findsOneWidget);
      expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
      final turns = tester
          .widget<RotationTransition>(
            find.descendant(
              of: find.byType(MLoader),
              matching: find.byType(RotationTransition),
            ),
          )
          .turns;
      expect(turns.value, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(turns.value, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(host(disableAnimations: false));
      await tester.pump(const Duration(milliseconds: 250));
      expect(turns.value, greaterThan(0));
      expect(tester.binding.hasScheduledFrame, isTrue);

      await tester.pumpWidget(host(disableAnimations: true));
      await tester.pump();
      expect(turns.value, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byIcon(LucideIcons.loaderCircle), findsOneWidget);
      expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
      semantics.dispose();
    },
  );
}
