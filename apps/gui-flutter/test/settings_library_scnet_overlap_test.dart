import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    AppSettings? draft,
    ValueChanged<AppSettings>? onChanged,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsLibraryPanel(
                draft: draft ?? defaultAppSettings(),
                onChanged: onChanged ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder overlapSelect() => find.byWidgetPredicate(
    (widget) =>
        widget is SettingsSelect<String> && widget.options.contains('50'),
  );

  testWidgets('SCNet overlap is shown only when SCNet is selected', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      draft: copyAppSettings(defaultAppSettings(), stemsModel: 'scnet_int8_v1'),
    );

    expect(find.text('SCNET OVERLAP'), findsOneWidget);
    final select = tester.widget<SettingsSelect<String>>(overlapSelect());
    expect(select.value, '50');
    expect(select.options, kStemsScnetOverlaps);
    expect(find.text('Fast (50%)'), findsOneWidget);

    await pumpPanel(
      tester,
      draft: copyAppSettings(
        defaultAppSettings(),
        stemsModel: 'htdemucs_mixxx_v1',
      ),
    );

    expect(find.text('SCNET OVERLAP'), findsNothing);
    expect(find.text('Fast (50%)'), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('selecting Fast emits the 50% overlap draft', (tester) async {
    AppSettings? changed;
    await pumpPanel(
      tester,
      draft: copyAppSettings(
        defaultAppSettings(),
        stemsModel: 'scnet_int8_v1',
        stemsScnetOverlap: '75',
      ),
      onChanged: (next) => changed = next,
    );

    await tester.ensureVisible(overlapSelect());
    await tester.pumpAndSettle();
    await tester.tap(overlapSelect());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fast (50%)').last);
    await tester.pumpAndSettle();

    expect(changed?.stemsScnetOverlap, '50');
  }, semanticsEnabled: false);
}
