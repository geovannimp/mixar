import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/settings/settings_slider.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpRow(
    WidgetTester tester,
    Widget row, {
    double width = 760,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((_) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: row),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('panel paints a square card and full-bleed row dividers', (
    tester,
  ) async {
    await pumpRow(
      tester,
      const SettingsPanel(
        children: [
          SettingsRow.raw(titleOverride: 'First', description: 'Help'),
          SettingsRow.raw(titleOverride: 'Second', isTopic: false),
        ],
      ),
      width: 720,
    );

    final panel = find.byType(SettingsPanel);
    final card = tester.widget<DecoratedBox>(
      find.descendant(of: panel, matching: find.byType(DecoratedBox)).first,
    );
    final decoration = card.decoration as BoxDecoration;
    final theme = MixarThemeData.dark();
    expect(decoration.color, theme.colors.card);
    expect(decoration.borderRadius, BorderRadius.zero);
    final border = decoration.border! as Border;
    expect(border.top.width, 1);
    expect(border.bottom.width, 1);
    expect(border.left.width, 1);
    expect(border.right.width, 1);

    final panelRect = tester.getRect(panel);
    final divider = tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == theme.colors.border,
      ),
    );
    expect(divider.width, panelRect.width);
    expect(divider.left, panelRect.left);
    expect(divider.height, 1);

    final first = tester.getRect(find.byType(SettingsRow).at(0));
    final second = tester.getRect(find.byType(SettingsRow).at(1));
    expect(divider.top, first.bottom);
    expect(divider.bottom, second.top);
  }, semanticsEnabled: false);

  testWidgets('rows use the topic and option sizes and typography', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpRow(
      tester,
      SettingsPanel(
        children: [
          SettingsRow(entry: settingsEntry(SettingsIds.uiOnboarding)),
          SettingsRow(
            entry: settingsEntry(SettingsIds.uiLanguage),
            isTopic: false,
          ),
          SettingsRow(
            entry: settingsEntry(SettingsIds.privacyAnalytics),
            isTopic: false,
          ),
        ],
      ),
    );
    final l10n = lookupAppLocalizations(const Locale('en'));
    final panelLeft = tester.getRect(find.byType(SettingsPanel)).left;

    final topicTitle = tester.widget<Text>(
      find.text(l10n.settingsUiOnboardingTitle),
    );
    expect(topicTitle.style?.fontSize, 15);
    expect(topicTitle.style?.fontWeight, FontWeight.w600);
    final topicDescription = tester.widget<Text>(
      find.text(l10n.settingsUiOnboardingDescription),
    );
    expect(topicDescription.style?.fontSize, 13);
    expect(topicDescription.style?.color, theme.colors.mutedForeground);
    expect(tester.getRect(find.byType(SettingsRow).at(0)).height, 64);

    // Option row without a description is at least 52 high.
    expect(tester.getRect(find.byType(SettingsRow).at(1)).height, 52);
    final optionTitle = tester.widget<Text>(
      find.text(l10n.settingsUiLanguageLabel),
    );
    expect(optionTitle.style?.fontSize, 14);
    expect(optionTitle.style?.fontWeight, FontWeight.w500);

    // Option row with a description is at least 52 high.
    final lastHeight = tester.getRect(find.byType(SettingsRow).at(2)).height;
    expect(lastHeight, greaterThanOrEqualTo(52));
    // 16px side inset for row text.
    expect(
      tester.getTopLeft(find.text(l10n.settingsUiOnboardingTitle)).dx -
          panelLeft,
      kSettingsRowSideInset,
    );

    // A topic row without a description is at least 56 high.
    await pumpRow(tester, const SettingsRow.raw(titleOverride: 'Topic'));
    expect(tester.getRect(find.byType(SettingsRow)).height, 56);
  }, semanticsEnabled: false);

  testWidgets(
    'wide control wraps below text under 560 but stays inline at 560',
    (tester) async {
      SettingsRow sliderRow() => SettingsRow(
        entry: settingsEntry(SettingsIds.audioBufferSize),
        control: SettingsSlider(value: 0.5, readout: '512', onChanged: (_) {}),
      );

      await pumpRow(tester, sliderRow(), width: 560);
      final titleAt560 = tester.getRect(find.text('Buffer size'));
      final sliderAt560 = tester.getRect(find.byType(SettingsSlider));
      final rowAt560 = tester.getRect(find.byType(SettingsRow));
      expect(sliderAt560.left, greaterThan(titleAt560.right));
      expect((sliderAt560.center.dy - rowAt560.center.dy).abs(), lessThan(2));
      expect(sliderAt560.width, 300);

      await pumpRow(tester, sliderRow(), width: 559);
      final titleAt559 = tester.getRect(find.text('Buffer size'));
      final sliderAt559 = tester.getRect(find.byType(SettingsSlider));
      expect(sliderAt559.top, greaterThan(titleAt559.bottom));
      // Full width below the text, minus the 16px side insets.
      expect(sliderAt559.width, 559 - 2 * kSettingsRowSideInset);

      // A select wider than half the row wraps only once the column is narrower
      // than 560 and the control exceeds half the row.
      SettingsRow selectRow() => SettingsRow(
        entry: settingsEntry(SettingsIds.uiLanguage),
        control: SettingsSelect<UiLanguageSetting>(
          value: UiLanguageSetting.system,
          options: UiLanguageSetting.values,
          labelBuilder: (_) => 'System',
          onChanged: (_) {},
        ),
      );
      await pumpRow(tester, selectRow(), width: 439);
      final selectRect = tester.getRect(
        find.byType(SettingsSelect<UiLanguageSetting>),
      );
      expect(
        selectRect.top,
        greaterThan(tester.getRect(find.text('Language')).bottom),
      );
      expect(selectRect.width, 439 - 2 * kSettingsRowSideInset);
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'button control reports its actual width and does not wrap early',
    (tester) async {
      await pumpRow(
        tester,
        SettingsRow.raw(
          titleOverride: 'Import from Mixxx',
          control: SettingsButtonControl(
            label: 'Import',
            size: MixarSize.sm,
            onPress: () {},
          ),
        ),
        width: 390,
      );
      final row = tester.getRect(find.byType(SettingsRow));
      final button = find.byType(AppButton);
      final buttonRect = tester.getRect(button);
      final control = tester.widget<SettingsButtonControl>(
        find.byType(SettingsButtonControl),
      );
      final context = tester.element(find.byType(SettingsRow));
      expect(
        control.preferredWidthFor(context),
        closeTo(buttonRect.width, 1.5),
      );
      // The actual label is narrower than half the 390 row, so it stays beside
      // the text instead of taking a full-width line.
      expect(
        buttonRect.left,
        greaterThan(tester.getRect(find.text('Import from Mixxx')).right),
      );
      expect(buttonRect.width, lessThan(row.width / 2));
      expect(
        buttonRect.right,
        lessThanOrEqualTo(row.right - kSettingsRowSideInset + 0.5),
      );
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'wrapped control group fills the row and keeps its buttons right-aligned',
    (tester) async {
      await pumpRow(
        tester,
        SettingsRow.raw(
          titleOverride: 'Stems cache',
          control: SettingsControlGroup(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            preferredWidth: 280,
            children: [
              SettingsButtonControl(
                label: 'Sync',
                size: MixarSize.sm,
                variant: MixarButtonVariant.outline,
                onPress: () {},
              ),
              SettingsButtonControl(
                label: 'Clear',
                size: MixarSize.sm,
                variant: MixarButtonVariant.destructive,
                onPress: () {},
              ),
            ],
          ),
        ),
        width: 390,
      );
      final row = tester.getRect(find.byType(SettingsRow));
      final group = tester.getRect(find.byType(SettingsControlGroup));
      expect(group.width, 390 - 2 * kSettingsRowSideInset);
      expect(group.left, row.left + kSettingsRowSideInset);
      final clear = tester.getRect(
        find.widgetWithText(SettingsButtonControl, 'Clear'),
      );
      expect(clear.right, lessThanOrEqualTo(group.right + 0.5));
      expect(clear.left, greaterThan(group.center.dx));
    },
    semanticsEnabled: false,
  );

  testWidgets('text never overlaps its control and wraps at 1.3 scale', (
    tester,
  ) async {
    await pumpRow(
      tester,
      SettingsRow.raw(
        titleOverride: 'A very long setting name that should wrap safely',
        description: 'A long description that explains the setting and wraps onto several lines at narrow widths without pushing into the control.',
        control: SettingsHeaderSwitch(value: false, onChanged: (_) {}),
      ),
      width: 358,
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    final title = tester.getRect(
      find.text('A very long setting name that should wrap safely'),
    );
    final toggle = tester.getRect(find.byType(SettingsHeaderSwitch));
    expect(title.right, lessThanOrEqualTo(toggle.left));
    expect(toggle.right, lessThanOrEqualTo(358));
    // Switch stays on the right even at narrow widths.
    expect(toggle.right, moreOrLessEquals(358 - kSettingsRowSideInset));

    await pumpRow(
      tester,
      SettingsRow(
        entry: settingsEntry(SettingsIds.uiLanguage),
        control: SettingsSelect<UiLanguageSetting>(
          value: UiLanguageSetting.system,
          options: UiLanguageSetting.values,
          labelBuilder: (_) => 'Português (Brasil)',
          onChanged: (_) {},
        ),
      ),
      width: 390,
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    final select = tester.getRect(
      find.byType(SettingsSelect<UiLanguageSetting>),
    );
    expect(select.width, 390 - 2 * kSettingsRowSideInset);
  }, semanticsEnabled: false);

  testWidgets('touch hosts use 44-high controls', (tester) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    await pumpRow(
      tester,
      SettingsRow(
        entry: settingsEntry(SettingsIds.uiLanguage),
        control: SettingsSelect<UiLanguageSetting>(
          value: UiLanguageSetting.system,
          options: UiLanguageSetting.values,
          labelBuilder: (_) => 'System',
          onChanged: (_) {},
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(SettingsSelect<UiLanguageSetting>)).height,
      44,
    );
    await pumpRow(
      tester,
      SettingsRow(
        entry: settingsEntry(SettingsIds.uiShowTooltips),
        control: SettingsHeaderSwitch(value: false, onChanged: (_) {}),
      ),
    );
    expect(tester.getSize(find.byType(SettingsHeaderSwitch)).height, 44);
  }, semanticsEnabled: false);

  testWidgets('row highlight marks the matching part of the name', (
    tester,
  ) async {
    await pumpRow(
      tester,
      SettingsPanel(
        children: [
          SettingsRow(
            entry: settingsEntry(SettingsIds.uiTheme),
            highlightQuery: 'the',
          ),
        ],
      ),
    );
    final text = tester.widget<Text>(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.textSpan != null,
      ),
    );
    final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
    final match = spans.firstWhere((span) => span.text == 'The');
    expect(match.style?.color, MixarThemeData.dark().colors.primary);
    expect(
      match.style?.backgroundColor,
      MixarThemeData.dark().colors.primaryTint,
    );
  }, semanticsEnabled: false);

  test('catalog ids are unique and cover every shown section', () {
    final ids = <String>{};
    final panels = <String>{};
    for (final entry in settingsCatalog) {
      expect(ids.add(entry.id), isTrue, reason: 'duplicate ${entry.id}');
      expect(entry.panel, isNotEmpty);
      panels.add(entry.panel);
    }
    for (final section in kSettingsSections) {
      expect(
        settingsSectionEntries(section),
        isNotEmpty,
        reason: '${section.name} has no catalog entries',
      );
    }
    for (final panel in panels) {
      expect(settingsPanelEntries(panel), isNotEmpty, reason: panel);
    }
  });

  testWidgets('catalog search matches panel entries, not unrelated panels', (
    tester,
  ) async {
    final themePanel = SettingsPanel(
      entries: settingsPanelEntries('ui.theme'),
      children: [
        SettingsRow(entry: settingsEntry(SettingsIds.uiTheme)),
        SettingsRow(entry: settingsEntry(SettingsIds.uiAccent), isTopic: false),
      ],
    );
    final chromePanel = SettingsPanel(
      entries: settingsPanelEntries('ui.chrome'),
      children: [SettingsRow(entry: settingsEntry(SettingsIds.uiLanguage))],
    );
    await pumpRow(tester, Column(children: [themePanel, chromePanel]));
    final context = tester.element(find.byType(SettingsPanel).first);
    expect(
      themePanel.matchesSettingsSearch(
        context,
        foldSettingsSearchText('theme'),
      ),
      isTrue,
    );
    expect(
      chromePanel.matchesSettingsSearch(
        context,
        foldSettingsSearchText('theme'),
      ),
      isFalse,
    );
  }, semanticsEnabled: false);
}
