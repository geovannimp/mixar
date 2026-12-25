import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations_en.dart';
import 'package:gui_flutter/l10n/app_localizations_pt.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Finder rowLayoutSelect() => find.byWidgetPredicate(
    (widget) =>
        widget is SettingsSelect<LibraryRowDensitySetting> &&
        widget.options.contains(LibraryRowDensitySetting.cards),
  );

  testWidgets('Track row layout offers Cards and emits the cards setting', (
    tester,
  ) async {
    AppSettings? changed;
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsLibraryPanel(
                draft: defaultAppSettings(),
                onChanged: (next) => changed = next,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(rowLayoutSelect());
    await tester.pumpAndSettle();
    final select = tester.widget<SettingsSelect<LibraryRowDensitySetting>>(
      rowLayoutSelect(),
    );
    expect(select.value, LibraryRowDensitySetting.comfortable);
    expect(select.options, const [
      LibraryRowDensitySetting.comfortable,
      LibraryRowDensitySetting.compact,
      LibraryRowDensitySetting.cards,
    ]);

    await tester.tap(rowLayoutSelect());
    await tester.pumpAndSettle();
    expect(find.text('Cards'), findsWidgets);
    await tester.tap(find.text('Cards').last);
    await tester.pumpAndSettle();

    expect(changed?.libraryRowDensity, LibraryRowDensitySetting.cards);
  }, semanticsEnabled: false);

  test('Cards option is translated in English and Brazilian Portuguese', () {
    expect(AppLocalizationsEn().settingsLibraryRowCards, 'Cards');
    expect(AppLocalizationsPt().settingsLibraryRowCards, 'Cartões');
  });
}
