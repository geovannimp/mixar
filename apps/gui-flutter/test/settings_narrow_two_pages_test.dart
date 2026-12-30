import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/bus_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/screens/app_shell.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/bus.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_menu_row.dart';
import 'package:gui_flutter/widgets/settings/settings_narrow_menu.dart';
import 'package:gui_flutter/widgets/settings/settings_search_field.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_unsaved_changes_bar.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/collection_tracks_override.dart';
import 'support/fake_settings_transport.dart';
import 'support/mixar_dialog_scrim.dart';
import 'support/mixar_material_app.dart';

const _phone = Size(390, 844);

Future<FakeSettingsTransport> _pumpNarrowShell(
  WidgetTester tester, {
  AppSettings? settings,
  Locale locale = const Locale('en'),
  double textScale = 1,
}) async {
  debugOverrideDesktopWindow = false;
  addTearDown(() => debugOverrideDesktopWindow = null);
  await tester.binding.setSurfaceSize(const Size(1280, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final stored = settings ?? defaultAppSettings();
  final transport = FakeSettingsTransport(stored);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // No Rust library in widget tests; keep the bus pending so its
        // bootstrap does not raise a startup error toast over the phone
        // bottom sheet.
        busTransportProvider.overrideWith(
          (_) => Completer<BusTransport>().future,
        ),
        settingsTransportProvider.overrideWith((_) async => transport),
        audioDevicesProvider.overrideWith((_) async => const []),
        samplerBanksProvider.overrideWith((_) async => const []),
        controllerTransportProvider.overrideWith((_) async => null),
        collectionsProvider.overrideWith((_) async => const []),
        overrideCollectionTracks((_) async => const []),
        historySessionsProvider.overrideWith((_) async => const []),
        historyCanResumeProvider.overrideWith((_) async => false),
        mixxxDatabasePathProvider.overrideWith((_) async => null),
        rekordboxDatabasePathProvider.overrideWith((_) async => null),
      ],
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        locale: locale,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: const AppShell(appTitle: 'Mixar'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return transport;
}

Finder _pagesButton() => find.descendant(
  of: find.byType(AppHeader),
  matching: find.byWidgetPredicate(
    (w) => w is AppButton && (w.semanticsLabel?.startsWith('Pages') ?? false),
  ),
);

Finder _headerBack(String semanticsLabel) => find.descendant(
  of: find.byType(AppHeader),
  matching: find.byWidgetPredicate(
    (w) => w is AppButton && w.semanticsLabel == semanticsLabel,
  ),
);

Finder _headerBackText(String semanticsLabel, String label) => find.descendant(
  of: _headerBack(semanticsLabel),
  matching: find.text(label),
);

Finder _menuRow(String label) => find.descendant(
  of: find.byType(SettingsNarrowMenu),
  matching: find.widgetWithText(SettingsMenuRow, label),
);

Future<void> _resizeToPhone(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(_phone);
  await tester.pumpAndSettle();
}

Future<void> _openSettingsFromMenu(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppHeader),
      matching: find.byWidgetPredicate(
        (w) =>
            w is AppButton && (w.semanticsLabel?.startsWith('Pages') ?? false),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(MixarMenuPanel),
      matching: find.text('Settings'),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(SettingsPage), findsOneWidget);
}

Future<void> _tapDialogButton(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(MixarDialog),
      matching: find.widgetWithText(AppButton, label),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectBackClear(WidgetTester tester, String backSemanticsLabel) {
  final back = _headerBack(backSemanticsLabel);
  expect(back, findsOneWidget);
  final backRect = tester.getRect(back);
  final pagesRect = tester.getRect(_pagesButton());
  expect(backRect.width, greaterThan(0));
  expect(backRect.height, greaterThan(0));
  expect(pagesRect.width, greaterThan(0));
  expect(pagesRect.height, greaterThan(0));
  expect(backRect.left, greaterThanOrEqualTo(0));
  expect(pagesRect.right, lessThanOrEqualTo(_phone.width));
  expect(
    backRect.right,
    lessThanOrEqualTo(pagesRect.left),
    reason: 'back $backRect must clear the centred pages menu $pagesRect',
  );
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets('narrow is two pages: list, section, search and guard', (
    tester,
  ) async {
    await _pumpNarrowShell(tester);
    await _openSettingsFromMenu(tester);
    await _resizeToPhone(tester);

    // List page: search field 44 high with 12 margins, grouped 48-high menu
    // rows, no selected section, Booth back label.
    expect(find.byType(SettingsSidebar), findsNothing);
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);
    final field = find.byType(SettingsSearchField);
    expect(field, findsOneWidget);
    expect(tester.getSize(field).height, 44);
    final pageRect = tester.getRect(find.byType(SettingsPage));
    final fieldRect = tester.getRect(field);
    expect(fieldRect.top - pageRect.top, moreOrLessEquals(12));
    expect(fieldRect.left - pageRect.left, moreOrLessEquals(12));
    expect(fieldRect.right, moreOrLessEquals(pageRect.right - 12));

    final rows = find.byType(SettingsMenuRow);
    expect(rows, findsNWidgets(kSettingsSections.length));
    for (final row in tester.widgetList<SettingsMenuRow>(rows)) {
      expect(row.height, 48);
      expect(row.selected, isFalse);
    }
    expect(_headerBackText('Back to Booth', 'Booth'), findsOneWidget);
    expect(_headerBack('Back to Booth'), findsOneWidget);
    String? lastGroup;
    double? lastTop;
    for (final label in [
      l10n.settingsMenuGroupGeneral,
      l10n.settingsMenuGroupPlaying,
      l10n.settingsMenuGroupSoundDevices,
      l10n.settingsMenuGroupMusic,
    ]) {
      final finder = find.text(label);
      expect(finder, findsOneWidget);
      final top = tester.getRect(finder).top;
      expect(lastTop == null || top > lastTop, isTrue);
      lastGroup = label;
      lastTop = top;
    }
    expect(lastGroup, l10n.settingsMenuGroupMusic);
    expect(
      find.descendant(
        of: find.byType(SettingsNarrowMenu),
        matching: find.byWidgetPredicate(
          (w) => w is MTappable && w.semanticsLabel == 'Audio',
        ),
      ),
      findsOneWidget,
      reason: 'menu rows keep their section semantics',
    );

    // Searching from the list replaces the list under the field.
    await tester.enterText(find.byType(MixarInput), 'theme');
    await tester.pumpAndSettle();
    expect(find.byType(SettingsNarrowMenu), findsNothing);
    final expectedCount = searchSettings('theme', l10n).count;
    expect(
      find.text(l10n.settingsSearchResultsCount(expectedCount)),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(SettingsSearchField)).height, 44);
    expect(_headerBackText('Back to Booth', 'Booth'), findsOneWidget);

    await tester.enterText(find.byType(MixarInput), '');
    await tester.pumpAndSettle();
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);

    // Selecting a section opens the full-width section page with 16 margins.
    await tester.tap(_menuRow(l10n.settingsSectionAudio));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsNarrowMenu), findsNothing);
    expect(find.byType(SettingsAudioPanel), findsOneWidget);
    expect(find.byType(SettingsSearchField), findsNothing);
    expect(_headerBackText('Back to Settings', 'Settings'), findsOneWidget);
    expect(_headerBack('Back to Settings'), findsOneWidget);
    final panelRect = tester.getRect(find.byType(SettingsAudioPanel));
    expect(panelRect.left - pageRect.left, moreOrLessEquals(16));
    expect(pageRect.right - panelRect.right, moreOrLessEquals(16));

    // Leaving the section with unsaved edits asks, as today.
    final panel = tester.widget<SettingsAudioPanel>(
      find.byType(SettingsAudioPanel),
    );
    panel.onChanged(copyAppSettings(panel.draft, bufferSize: 1024));
    await tester.pumpAndSettle();
    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsOneWidget);

    await tester.tap(_headerBack('Back to Settings'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsUnsavedTitle), findsOneWidget);
    expect(find.text(l10n.settingsSectionUnsavedBody), findsOneWidget);
    await dismissMixarDialogScrim(tester);
    expect(find.byType(SettingsAudioPanel), findsOneWidget);
    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsOneWidget);

    await tester.tap(_headerBack('Back to Settings'));
    await tester.pumpAndSettle();
    await _tapDialogButton(tester, l10n.settingsDiscard);
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);
    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsNothing);
    expect(_headerBackText('Back to Booth', 'Booth'), findsOneWidget);
  });

  testWidgets('narrow system back matches the back button', (tester) async {
    await _pumpNarrowShell(tester);
    await _openSettingsFromMenu(tester);
    await _resizeToPhone(tester);

    await tester.tap(_menuRow(l10n.settingsSectionAudio));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsAudioPanel), findsOneWidget);

    // Section -> list.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);
    expect(_headerBackText('Back to Booth', 'Booth'), findsOneWidget);

    // Dirty section asks before system back leaves it.
    await tester.tap(_menuRow(l10n.settingsSectionAudio));
    await tester.pumpAndSettle();
    final panel = tester.widget<SettingsAudioPanel>(
      find.byType(SettingsAudioPanel),
    );
    panel.onChanged(copyAppSettings(panel.draft, bufferSize: 1024));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsUnsavedTitle), findsOneWidget);
    await dismissMixarDialogScrim(tester);
    expect(find.byType(SettingsAudioPanel), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tapDialogButton(tester, l10n.settingsDiscard);
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);

    // List -> booth, like the Booth back button.
    await tester.binding.handlePopRoute();
    await tester.binding.setSurfaceSize(const Size(1280, 844));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsNothing);
  });

  testWidgets('narrow deep link opens its section and back returns to list', (
    tester,
  ) async {
    await _pumpNarrowShell(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    container
        .read(pendingSettingsDeepLinkProvider.notifier)
        .request(const SettingsDeepLink(section: SettingsSection.audio));
    await tester.pumpAndSettle();
    await _resizeToPhone(tester);

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(SettingsAudioPanel), findsOneWidget);
    expect(find.byType(SettingsNarrowMenu), findsNothing);
    expect(_headerBack('Back to Settings'), findsOneWidget);

    await tester.tap(_headerBack('Back to Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);
    expect(_headerBackText('Back to Booth', 'Booth'), findsOneWidget);
    expect(_headerBack('Back to Booth'), findsOneWidget);
  });

  testWidgets('narrow list back leaves for the booth', (tester) async {
    await _pumpNarrowShell(tester);
    await _openSettingsFromMenu(tester);
    await _resizeToPhone(tester);

    await tester.tap(_headerBack('Back to Booth'));
    await tester.binding.setSurfaceSize(const Size(1280, 844));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsNothing);
  });

  testWidgets('narrow list edit survives section visit after discard', (
    tester,
  ) async {
    await _pumpNarrowShell(tester);
    await _openSettingsFromMenu(tester);
    await _resizeToPhone(tester);

    // A section is clean on entry; its draft edit resets after discard.
    await tester.tap(_menuRow(l10n.settingsSectionUi));
    await tester.pumpAndSettle();
    final panel = tester.widget<SettingsUiPanel>(find.byType(SettingsUiPanel));
    panel.onChanged(copyAppSettings(panel.draft, theme: ThemeSetting.light));
    await tester.pumpAndSettle();
    await tester.tap(_headerBack('Back to Settings'));
    await tester.pumpAndSettle();
    await _tapDialogButton(tester, l10n.settingsDiscard);

    await tester.tap(_menuRow(l10n.settingsSectionUi));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SettingsUiPanel>(find.byType(SettingsUiPanel)).draft.theme,
      defaultAppSettings().theme,
    );
  });

  testWidgets('narrow settings back stays clear of pages menu in all locales', (
    tester,
  ) async {
    const cases = [
      (Locale('en'), 1.0),
      (Locale('en'), 1.3),
      (Locale('pt', 'BR'), 1.0),
      (Locale('pt', 'BR'), 1.3),
    ];
    for (final (locale, textScale) in cases) {
      final localizations = lookupAppLocalizations(locale);
      await _pumpNarrowShell(tester, locale: locale, textScale: textScale);
      await _openSettingsFromMenu(tester);
      await _resizeToPhone(tester);

      // List page: Booth back clears the pages menu; pages menus opens and
      // closes, and every section's localized Settings back stays clear too.
      _expectBackClear(tester, localizations.settingsBackToBoothSemantics);
      await tester.tap(_pagesButton());
      await tester.pumpAndSettle();
      expect(find.byType(MixarMenuPanel), findsOneWidget);
      await tester.tapAt(const Offset(10, 400));
      await tester.pumpAndSettle();
      expect(find.byType(MixarMenuPanel), findsNothing);

      for (var i = 0; i < kSettingsSections.length; i++) {
        final row = find.byType(SettingsMenuRow).at(i);
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsNarrowMenu), findsNothing);
        _expectBackClear(tester, localizations.settingsBackToSettingsSemantics);
        if (i == 0) {
          await tester.tap(_pagesButton());
          await tester.pumpAndSettle();
          expect(find.byType(MixarMenuPanel), findsOneWidget);
          await tester.tapAt(const Offset(10, 400));
          await tester.pumpAndSettle();
          expect(find.byType(MixarMenuPanel), findsNothing);
        }
        await tester.tap(
          _headerBack(localizations.settingsBackToSettingsSemantics),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SettingsNarrowMenu), findsOneWidget);
        _expectBackClear(tester, localizations.settingsBackToBoothSemantics);
      }
    }
  });
}
