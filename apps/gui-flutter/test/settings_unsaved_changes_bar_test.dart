import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_unsaved_changes_bar.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_transport.dart';
import 'support/mixar_material_app.dart';

class _GatedSettingsTransport extends FakeSettingsTransport {
  new(super.stored);

  final gate = Completer<void>();

  @override
  Future<AppSettings> saveSettings({required AppSettings settings}) async {
    await gate.future;
    final saved = await super.saveSettings(settings: settings);
    return saved;
  }
}

Future<void> _pumpBarPage(
  WidgetTester tester, {
  required FakeSettingsTransport settings,
  Size size = const Size(1280, 900),
  MixarThemeData? theme,
  Locale locale = const Locale('en'),
  double textScale = 1,
  bool openSectionOnNarrow = false,
  bool disableAnimations = false,
  bool desktop = true,
  SettingsSection section = SettingsSection.ui,
  List<Override> extraOverrides = const [],
}) async {
  debugOverrideDesktopWindow = desktop;
  addTearDown(() => debugOverrideDesktopWindow = null);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        audioDevicesProvider.overrideWith((_) async => const []),
        samplerBanksProvider.overrideWith((_) async => const []),
        ...extraOverrides,
      ],
      child: mixarTestMaterialApp(
        theme: theme ?? MixarThemeData.dark(),
        locale: locale,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: SettingsPage(
              initialSection: section,
              openInitialSectionOnNarrow: openSectionOnNarrow,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _bar() => find.byKey(kSettingsUnsavedChangesBarKey);

Finder _barButtons() =>
    find.descendant(of: _bar(), matching: find.byType(AppButton));

Finder _barButton(String label) => find.descendant(
  of: _bar(),
  matching: find.widgetWithText(AppButton, label),
);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets('bar shows count, restart warning, style and clears end', (
    tester,
  ) async {
    final baseline = defaultAppSettings();
    final settings = FakeSettingsTransport(baseline);
    await _pumpBarPage(tester, settings: settings);
    final draft = tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .draft;
    final theme = MixarThemeData.dark();

    expect(_bar(), findsNothing);

    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(draft, theme: ThemeSetting.light));
    await tester.pumpAndSettle();

    expect(_bar(), findsOneWidget);
    expect(find.text(l10n.settingsUnsavedChangesCount(1)), findsOneWidget);
    expect(find.text(l10n.settingsSavingRestartsEngine), findsNothing);
    expect(_barButton(l10n.settingsSave), findsOneWidget);
    expect(_barButton(l10n.settingsDiscard), findsOneWidget);
    expect(tester.getSize(_barButton(l10n.settingsSave)).height, 36);
    expect(tester.getSize(_barButton(l10n.settingsDiscard)).height, 36);
    expect(
      appSettingsSaveRestartsEngine(
        copyAppSettings(baseline, theme: ThemeSetting.light),
        baseline,
      ),
      isFalse,
    );

    final rect = tester.getRect(_bar());
    final page = tester.getRect(find.byType(SettingsPage));
    expect(rect.height, moreOrLessEquals(60));
    expect(rect.bottom, moreOrLessEquals(page.bottom - 20));
    expect(rect.width, moreOrLessEquals(760));

    final decoration = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: _bar(), matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .first;
    expect(decoration.color, MixarZinc.s800);
    expect(decoration.border!.top.width, 1);
    expect(decoration.borderRadius, theme.style.borderRadius.pill);
    expect(
      tester.widget<Semantics>(_bar()).properties.liveRegion,
      isTrue,
      reason: 'the bar is announced when it appears',
    );

    final bothChanged = copyAppSettings(
      draft,
      theme: ThemeSetting.light,
      showTooltips: false,
    );
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(bothChanged);
    await tester.pumpAndSettle();

    expect(find.text(l10n.settingsUnsavedChangesCount(2)), findsOneWidget);
    final restartNote = find.text(l10n.settingsSavingRestartsEngine);
    expect(restartNote, findsOneWidget);
    expect(tester.widget<Text>(restartNote).style!.color, theme.colors.cueOn);
    expect(_barButton(l10n.settingsSaveAndRestart), findsOneWidget);
    expect(appSettingsSaveRestartsEngine(bothChanged, baseline), isTrue);

    await tester.drag(
      find.byKey(kSettingsContentScrollKey),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    final lastPanel = tester.getRect(find.byType(SettingsPanel).last);
    expect(
      lastPanel.bottom,
      lessThanOrEqualTo(rect.top),
      reason: 'extra bottom space keeps the last panel above the bar',
    );

    await tester.tap(_barButton(l10n.settingsDiscard));
    await tester.pumpAndSettle();
    expect(_bar(), findsNothing);
    final cleanDraft = tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .draft;
    expect(cleanDraft.showTooltips, baseline.showTooltips);
    expect(cleanDraft.theme, baseline.theme);
  });

  testWidgets('bar uses card fill in the light theme', (tester) async {
    final baseline = defaultAppSettings();
    final settings = FakeSettingsTransport(baseline);
    final theme = MixarThemeData.light();
    await _pumpBarPage(tester, settings: settings, theme: theme);
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(baseline, theme: ThemeSetting.dark));
    await tester.pumpAndSettle();

    final decoration = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: _bar(), matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .first;
    expect(decoration.color, theme.colors.card);
  });

  testWidgets('bar disables both buttons and shows Saving while saving', (
    tester,
  ) async {
    final baseline = defaultAppSettings();
    final settings = _GatedSettingsTransport(baseline);
    await _pumpBarPage(tester, settings: settings);
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(baseline, theme: ThemeSetting.light));
    await tester.pumpAndSettle();

    await tester.tap(_barButton(l10n.settingsSave));
    await tester.pump();
    expect(find.text(l10n.settingsSaving), findsOneWidget);
    expect(_barButtons(), findsNWidgets(2));
    for (final button in tester.widgetList<AppButton>(_barButtons())) {
      expect(button.onPress, isNull, reason: 'both actions are disabled');
    }

    settings.gate.complete();
    await tester.pumpAndSettle();
    expect(_bar(), findsNothing);
    expect(settings.stored.theme, ThemeSetting.light);
  });

  testWidgets('under 560 the bar stacks text above two equal buttons', (
    tester,
  ) async {
    final baseline = defaultAppSettings();
    final settings = FakeSettingsTransport(baseline);
    await _pumpBarPage(
      tester,
      settings: settings,
      size: const Size(390, 844),
      openSectionOnNarrow: true,
      desktop: false,
    );
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(
          copyAppSettings(
            baseline,
            theme: ThemeSetting.light,
            showTooltips: false,
          ),
        );
    await tester.pumpAndSettle();

    final countRect = tester.getRect(
      find.text(l10n.settingsUnsavedChangesCount(2)),
    );
    final discardRect = tester.getRect(_barButton(l10n.settingsDiscard));
    final saveRect = tester.getRect(_barButton(l10n.settingsSaveAndRestart));
    expect(discardRect.top, greaterThan(countRect.bottom));
    expect(saveRect.top, moreOrLessEquals(discardRect.top));
    expect(discardRect.width, moreOrLessEquals(saveRect.width));
    expect(discardRect.height, 44);
    expect(saveRect.height, 44);
    expect(tester.takeException(), isNull);
  });

  testWidgets('touch bar uses 44-high buttons and stays 60 high in one row', (
    tester,
  ) async {
    final baseline = defaultAppSettings();
    final settings = FakeSettingsTransport(baseline);
    await _pumpBarPage(
      tester,
      settings: settings,
      size: const Size(932, 700),
      desktop: false,
    );
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(baseline, theme: ThemeSetting.light));
    await tester.pumpAndSettle();

    expect(tester.getRect(_bar()).height, moreOrLessEquals(60));
    expect(tester.getSize(_barButton(l10n.settingsSave)).height, 44);
    expect(tester.getSize(_barButton(l10n.settingsDiscard)).height, 44);
  });

  testWidgets(
    'stacked restart bar clears the last panel at 390 x1.3 in en and pt',
    (tester) async {
      for (final locale in const [Locale('en'), Locale('pt', 'BR')]) {
        final baseline = copyAppSettings(
          defaultAppSettings(),
          previewEnabled: true,
        );
        final settings = FakeSettingsTransport(baseline);
        await _pumpBarPage(
          tester,
          settings: settings,
          size: const Size(390, 844),
          locale: locale,
          textScale: 1.3,
          openSectionOnNarrow: true,
          desktop: false,
          section: SettingsSection.audio,
        );
        final audioPanel = tester.widget<SettingsAudioPanel>(
          find.byType(SettingsAudioPanel),
        );
        audioPanel.onChanged(
          copyAppSettings(
            audioPanel.draft,
            theme: ThemeSetting.light,
            showTooltips: false,
          ),
        );
        await tester.pumpAndSettle();

        final barRect = tester.getRect(_bar());
        expect(
          barRect.height,
          greaterThan(kSettingsUnsavedBarContentInset),
          reason: 'the stacked restart bar is taller than the default inset',
        );
        expect(
          find.text(
            lookupAppLocalizations(locale).settingsSavingRestartsEngine,
          ),
          findsOneWidget,
        );

        final scrollable = find
            .descendant(
              of: find.byKey(kSettingsContentScrollKey),
              matching: find.byType(Scrollable),
            )
            .first;
        final position = tester.state<ScrollableState>(scrollable).position;
        expect(position.maxScrollExtent, greaterThan(0));
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();

        final lastPanel = tester.getRect(find.byType(SettingsPanel).last);
        expect(
          lastPanel.bottom,
          lessThanOrEqualTo(barRect.top - kSettingsUnsavedBarContentGap + 0.5),
          reason: '${locale.languageCode} bar must keep a gap above it',
        );
        expect(
          barRect.top - lastPanel.bottom,
          greaterThanOrEqualTo(kSettingsUnsavedBarContentGap - 0.5),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'bar fits long copy at 1.3 text scale in English and Portuguese',
    (tester) async {
      for (final entry in [
        (const Locale('en'), const Size(390, 844), false),
        (const Locale('pt', 'BR'), const Size(390, 844), false),
        (const Locale('en'), const Size(932, 700), true),
        (const Locale('pt', 'BR'), const Size(932, 700), true),
      ]) {
        final locale = entry.$1;
        final size = entry.$2;
        final desktop = entry.$3;
        final baseline = defaultAppSettings();
        final settings = FakeSettingsTransport(baseline);
        await _pumpBarPage(
          tester,
          settings: settings,
          size: size,
          locale: locale,
          textScale: 1.3,
          openSectionOnNarrow: true,
          desktop: desktop,
        );
        tester
            .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
            .onChanged(
              copyAppSettings(
                baseline,
                theme: ThemeSetting.light,
                showTooltips: false,
              ),
            );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'no overflow for $locale at $size',
        );
      }
    },
  );

  testWidgets('bar slides 200ms and respects reduced motion', (tester) async {
    final baseline = defaultAppSettings();
    var settings = FakeSettingsTransport(baseline);
    await _pumpBarPage(tester, settings: settings);
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(baseline, theme: ThemeSetting.light));
    await tester.pump();
    final slide = find
        .ancestor(of: _bar(), matching: find.byType(SlideTransition))
        .first;
    expect(tester.widget<SlideTransition>(slide).position.value.dy, 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.widget<SlideTransition>(slide).position.value.dy,
      inExclusiveRange(0, 1),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SlideTransition>(slide).position.value, Offset.zero);

    settings = FakeSettingsTransport(baseline);
    await _pumpBarPage(tester, settings: settings, disableAnimations: true);
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(baseline, theme: ThemeSetting.light));
    await tester.pump();
    final reducedSlide = find
        .ancestor(of: _bar(), matching: find.byType(SlideTransition))
        .first;
    expect(
      tester.widget<SlideTransition>(reducedSlide).position.value,
      Offset.zero,
    );
  });
}
