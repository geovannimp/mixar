import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/app_typography.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_heading.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_unsaved_changes_bar.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  /// Pumps the page in a window short enough that the section scrolls.
  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
          audioDevicesProvider.overrideWith(
            (ref) async => const <OutputDevice>[],
          ),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: const Scaffold(body: SettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollToEnd(WidgetTester tester) async {
    final scrollable = find.descendant(
      of: find.byKey(kSettingsContentScrollKey),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable.first).position;
    expect(
      position.maxScrollExtent,
      greaterThan(0),
      reason: 'the panel must be scrollable for the header to scroll',
    );
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
  }

  testWidgets('section title and description scroll with the content', (
    tester,
  ) async {
    await pumpSettings(tester);

    final pane = tester.getRect(find.byKey(kSettingsContentScrollKey));
    final scroll = find.descendant(
      of: find.byKey(kSettingsContentScrollKey),
      matching: find.byType(Scrollable),
    );
    expect(
      tester
          .widget<Scrollable>(scroll.first)
          .controller
          ?.position
          .maxScrollExtent,
      greaterThan(0),
    );
    expect(find.byType(SliverPersistentHeader), findsNothing);

    final title = find.descendant(
      of: find.byType(SettingsSectionHeading),
      matching: find.text(l10n.settingsSectionUi),
    );
    expect(title, findsOneWidget);
    final titleStyle = tester.widget<Text>(title).style!;
    final description = find.descendant(
      of: find.byType(SettingsSectionHeading),
      matching: find.text(l10n.settingsUiDescription),
    );
    expect(description, findsOneWidget);
    final descriptionStyle = tester.widget<Text>(description).style!;
    expect(titleStyle.fontSize, 24);
    expect(titleStyle.fontWeight, FontWeight.w700);
    expect(titleStyle.fontFamily, MixarFonts.spaceGrotesk);
    expect(descriptionStyle.fontSize, 14);
    expect(
      tester.getRect(title).top - pane.top,
      moreOrLessEquals(kSettingsHeadingTopInset),
    );
    final panel = find.byType(SettingsPanel).first;
    expect(
      tester.getRect(panel).top - tester.getRect(description).bottom,
      moreOrLessEquals(24),
    );

    final restTitleTop = tester.getRect(title).top;
    await scrollToEnd(tester);

    expect(tester.getRect(title).top, lessThan(restTitleTop));
    expect(tester.getRect(title).bottom, lessThanOrEqualTo(pane.top));
    expect(find.byType(SettingsSectionHeading), findsWidgets);
    expect(find.byType(SliverPersistentHeader), findsNothing);
  });

  testWidgets('the unsaved changes bar floats while the heading scrolls', (
    tester,
  ) async {
    await pumpSettings(tester);

    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(
          copyAppSettings(defaultAppSettings(), theme: ThemeSetting.light),
        );
    await tester.pumpAndSettle();

    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsSectionHeading).first,
        matching: find.byType(AppButton),
      ),
      findsNothing,
      reason: 'Save moved from the heading to the floating bar',
    );
    final bar = tester.getRect(find.byKey(kSettingsUnsavedChangesBarKey));
    expect(bar.height, moreOrLessEquals(60));
    final pane = tester.getRect(find.byKey(kSettingsContentScrollKey));
    expect(bar.bottom, moreOrLessEquals(pane.bottom - 20));

    await scrollToEnd(tester);
    expect(
      tester.getRect(find.byKey(kSettingsUnsavedChangesBarKey)),
      bar,
      reason: 'the bar floats independently of the scroll',
    );
    final lastPanel = tester.getRect(find.byType(SettingsPanel).last);
    expect(
      lastPanel.bottom,
      lessThanOrEqualTo(bar.top),
      reason: 'the extra bottom space keeps the last panel clear of the bar',
    );
  });
}
