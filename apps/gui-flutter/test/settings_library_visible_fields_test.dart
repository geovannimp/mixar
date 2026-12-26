import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox_grid.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  testWidgets('library settings hosts the visible fields card', (tester) async {
    AppSettings? changed;

    Future<void> pumpPanel(AppSettings draft) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mixxxDatabasePathProvider.overrideWith((ref) async => null),
          ],
          child: mixarTestMaterialApp(
            theme: MixarThemeData.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SettingsLibraryPanel(
                  draft: draft,
                  onChanged: (next) => changed = next,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpPanel(defaultAppSettings());

    // Its own card in the Library section, title-only.
    expect(
      find.widgetWithText(SettingsPanel, 'Visible fields'),
      findsOneWidget,
    );
    final card = find.ancestor(
      of: find.text('Visible fields'),
      matching: find.byType(SettingsPanel),
    );
    expect(
      find.descendant(of: card, matching: find.byType(Text)),
      findsNWidgets(13),
      reason: 'panel title plus one label per field, no description line',
    );
    // Every track field is offered, including the drawer-only ones.
    for (final label in ['Album', 'Genre', 'Year', 'Track #', 'Disc #']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }

    // Turning one on appends it, so it gives up its space first when the pane
    // is narrow.
    await tester.ensureVisible(find.text('ISRC'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ISRC'));
    await tester.pumpAndSettle();
    expect(changed?.libraryRowFields, [
      ...kDefaultLibraryRowFields,
      LibraryRowFieldSetting.isrc,
    ]);

    // Turning one off removes it and keeps the rest of the order.
    await pumpPanel(
      copyAppSettings(
        defaultAppSettings(),
        libraryRowFields: const [
          ...kDefaultLibraryRowFields,
          LibraryRowFieldSetting.isrc,
        ],
      ),
    );
    await tester.ensureVisible(find.text('Album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Album'));
    await tester.pumpAndSettle();
    expect(
      changed?.libraryRowFields,
      isNot(contains(LibraryRowFieldSetting.album)),
    );
    expect(changed?.libraryRowFields.first, LibraryRowFieldSetting.genre);
  }, semanticsEnabled: false);

  testWidgets('visible fields grid is 3 columns at 560 and 2 below', (
    tester,
  ) async {
    Future<void> pumpAt(double width) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mixxxDatabasePathProvider.overrideWith((ref) async => null),
          ],
          child: mixarTestMaterialApp(
            theme: MixarThemeData.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: width,
                  child: SettingsLibraryPanel(
                    draft: defaultAppSettings(),
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // SettingsSectionBody keeps 16px side margins under 640, so a 592 window
    // gives the panel itself the 560 column width where 3 columns begin.
    await pumpAt(592);
    expect(
      tester
          .widget<SettingsCheckboxGrid>(find.byType(SettingsCheckboxGrid))
          .columns,
      3,
    );
    final wide = find.byType(SettingsCheckbox);
    expect(wide, findsNWidgets(12));
    expect(
      tester.getTopLeft(wide.at(0)).dy,
      closeTo(tester.getTopLeft(wide.at(2)).dy, 0.5),
    );
    expect(
      tester.getTopLeft(wide.at(3)).dy,
      greaterThan(tester.getTopLeft(wide.at(0)).dy),
    );

    await pumpAt(591);
    expect(tester.takeException(), isNull);
    expect(
      tester
          .widget<SettingsCheckboxGrid>(find.byType(SettingsCheckboxGrid))
          .columns,
      2,
    );
    final narrow = find.byType(SettingsCheckbox);
    expect(
      tester.getTopLeft(narrow.at(0)).dy,
      closeTo(tester.getTopLeft(narrow.at(1)).dy, 0.5),
    );
    expect(
      tester.getTopLeft(narrow.at(2)).dy,
      greaterThan(tester.getTopLeft(narrow.at(0)).dy),
    );
  }, semanticsEnabled: false);
}
