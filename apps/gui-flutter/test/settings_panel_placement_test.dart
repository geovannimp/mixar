import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_integrations_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_section_sticky_header.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/shell/m_card.dart';
import 'package:gui_flutter/widgets/shell/m_divider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  /// Pumps one settings panel inside the page's scroll surface.
  Future<void> pumpPanel(
    WidgetTester tester,
    Widget panel, {
    List<Override> overrides = const [],
    bool settle = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(body: SingleChildScrollView(child: panel)),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  Future<void> pumpLibrary(WidgetTester tester) => pumpPanel(
    tester,
    SettingsLibraryPanel(draft: defaultAppSettings(), onChanged: (_) {}),
  );

  Future<void> pumpIntegrations(WidgetTester tester) => pumpPanel(
    tester,
    SettingsIntegrationsPanel(draft: defaultAppSettings(), onChanged: (_) {}),
    overrides: [
      mixxxDatabasePathProvider.overrideWith((ref) async => null),
      rekordboxDatabasePathProvider.overrideWith((ref) async => null),
    ],
  );

  Future<void> pumpUi(WidgetTester tester) => pumpPanel(
    tester,
    SettingsUiPanel(draft: defaultAppSettings(), onChanged: (_) {}),
    // The UI panel's own tests drive animations frame by frame.
    settle: false,
  );

  testWidgets('Integrations panel hosts library and curve imports', (
    tester,
  ) async {
    await pumpIntegrations(tester);
    // The section title and description live in the page's pinned header, not
    // in the panel: the panel is only its cards.
    expect(find.byType(SettingsSectionStickyHeaderBody), findsNothing);
    expect(find.text('Import from Mixxx'), findsOneWidget);
    expect(find.text('Import from Rekordbox'), findsOneWidget);
    expect(find.text('Import & export'), findsOneWidget);
    expect(find.text('Import VirtualDJ'), findsOneWidget);
    expect(find.text('Export to VirtualDJ'), findsOneWidget);
    expect(
      find.byType(MixxxImportPanel),
      findsOneWidget,
      reason: 'the Mixxx card lives in Integrations, not Library',
    );
    expect(find.byType(RekordboxImportPanel), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('Library panel no longer hosts the library imports', (
    tester,
  ) async {
    await pumpLibrary(tester);
    expect(find.text('Import from Mixxx'), findsNothing);
    expect(find.text('Import from Rekordbox'), findsNothing);
    expect(find.byType(MixxxImportPanel), findsNothing);
    expect(find.byType(RekordboxImportPanel), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('Library panel hosts list appearance controls', (tester) async {
    await pumpLibrary(tester);
    expect(find.text('Library list'), findsOneWidget);
    expect(find.text('Dim played tracks'), findsOneWidget);
    expect(find.text('Track row layout'), findsOneWidget);
    expect(find.widgetWithText(SettingsPanel, 'Visible fields'), findsOne);
  }, semanticsEnabled: false);

  testWidgets('UI panel keeps language, theme, and accent only', (
    tester,
  ) async {
    await pumpUi(tester);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Show tooltips'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Accent color'), findsOneWidget);
    // The language panel is the first panel in the UI section.
    expect(
      find.descendant(
        of: find.byType(SettingsPanel).first,
        matching: find.text('Language'),
      ),
      findsOneWidget,
    );
    // Select style moved to Layout.
    expect(find.text('Select style'), findsNothing);
    expect(find.text('Menu style'), findsNothing);
    // The meters' on/off lives in Layout → Mixer strip; the width lives in
    // the Mixer panel.
    expect(find.text('Meters'), findsNothing);
    expect(find.text('METER MODE'), findsNothing);
    // Panel visibility and the library drawer moved to Layout.
    expect(find.text('Library drawer'), findsNothing);
    expect(find.text('Library list'), findsNothing);
    expect(find.text('Dim played tracks'), findsNothing);
    expect(find.text('Track row layout'), findsNothing);
    expect(find.text('Analytics'), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('panels are centred square cards with 12 between them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpLibrary(tester);

    final panels = find.byType(SettingsPanel);
    final rects = [
      for (var i = 0; i < panels.evaluate().length; i++)
        tester.getRect(panels.at(i)),
    ];
    expect(rects.length, greaterThan(1));
    for (final rect in rects) {
      // Centred column, at most 760 wide and at least 24 from the sides.
      expect(rect.width, 760);
      expect(rect.left, (1200 - 760) / 2);
    }
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].top - rects[i - 1].bottom, 12);
    }
    // Each panel is a card fill with a 1px border on all four sides.
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(of: panels.first, matching: find.byType(DecoratedBox))
          .first,
    );
    final decoration = box.decoration as BoxDecoration;
    final border = decoration.border! as Border;
    expect(border.top.width, 1);
    expect(border.bottom.width, 1);
    expect(border.left.width, 1);
    expect(border.right.width, 1);
    expect(decoration.borderRadius, BorderRadius.zero);
    // The panel inserts full-bleed dividers between rows, not between panels.
    final strayDividers = [
      for (final element
          in find
              .descendant(
                of: find.byType(SettingsLibraryPanel),
                matching: find.byType(MDivider),
              )
              .evaluate())
        if (!_insideSegmentedChoice(element)) element,
    ];
    expect(
      strayDividers,
      isEmpty,
      reason: 'panels use hairlines, not MDivider',
    );
    expect(
      find.descendant(of: panels.first, matching: find.byType(MCard)),
      findsNothing,
      reason: 'settings panels are square cards, not MCard',
    );
  }, semanticsEnabled: false);

  testWidgets(
    'settings page centres its panel column between the menu and edge',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              (ref) async => defaultAppSettings(),
            ),
          ],
          child: mixarTestMaterialApp(
            theme: MixarThemeData.dark(),
            home: const Scaffold(body: SettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final panel = tester.getRect(find.byType(SettingsPanel).first);
      final sidebar = tester.getRect(find.byType(SettingsSidebar));
      final paneWidth = 1600 - sidebar.right;
      expect(panel.width, 760);
      expect(panel.left, sidebar.right + (paneWidth - 760) / 2);
      expect(panel.right, lessThan(1600));

      // The section title/subtitle stay in the pinned header above the column.
      final scroll = tester.getRect(find.byKey(kSettingsContentScrollKey));
      final header = tester.getRect(
        find.byType(SettingsSectionStickyHeaderBody),
      );
      expect(header.top, scroll.top);
      expect(panel.top, greaterThanOrEqualTo(header.bottom));

      // Rows keep their 16px side inset inside the panel.
      expect(
        tester.getTopLeft(find.text('Theme')).dx - panel.left,
        kSettingsRowSideInset,
      );
    },
    semanticsEnabled: false,
  );

  testWidgets('section body renders the before slot above the cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: const Scaffold(
          body: SettingsSectionBody(
            before: Text('usage unavailable'),
            cards: [
              SettingsPanel(children: [SizedBox(height: 20)]),
              SettingsPanel(children: [SizedBox(height: 20)]),
            ],
          ),
        ),
      ),
    );

    final error = tester.getRect(find.text('usage unavailable'));
    final cards = find.byType(SettingsPanel);
    expect(error.bottom, lessThan(tester.getRect(cards.first).top));
    // The error does not break the panel rhythm.
    expect(
      tester.getRect(cards.at(1)).top - tester.getRect(cards.at(0)).bottom,
      12,
    );
  }, semanticsEnabled: false);

  testWidgets('UI panel groups theme and accent in one panel', (tester) async {
    await pumpUi(tester);

    final panels = find.byType(SettingsPanel);
    expect(panels, findsNWidgets(3));
    final chromePanel = panels.at(0);
    expect(
      find.descendant(of: chromePanel, matching: find.text('Language')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chromePanel, matching: find.text('Show tooltips')),
      findsOneWidget,
    );

    final lookPanel = panels.at(1);
    expect(
      find.descendant(of: lookPanel, matching: find.text('Theme')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lookPanel, matching: find.text('Accent color')),
      findsOneWidget,
    );
  }, semanticsEnabled: false);
}

/// Whether [element] sits inside a segmented settings control, whose own
/// hairlines are not card separators.
bool _insideSegmentedChoice(Element element) {
  var inside = false;
  element.visitAncestorElements((ancestor) {
    if (ancestor.widget is SettingsSegmentedChoice) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}
