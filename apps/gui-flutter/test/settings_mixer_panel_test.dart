import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart'
    show CrossfaderBehaviorSetting;
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_mixer_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_card.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

/// A session measurement with the margin the host applies.
RealtimeStemsCapability _capability(
  double realtime, {
  String model = kDefaultRealtimeStemsModel,
}) {
  return RealtimeStemsCapability(
    model: model,
    ep: model == 'htdemucs_mixxx_v1' ? 'webgpu' : 'cpu',
    avgUnitMs: 2.9 / realtime,
    realtime: realtime,
    units: 100,
    modelSha: 'model-sha',
    allowed: realtime >= 1.1,
  );
}

Finder _inRealtimeSection(Finder matching) => find.descendant(
  of: find.widgetWithText(SettingsSectionCard, 'Realtime Stems'),
  matching: matching,
);

Finder _realtimeSwitch() =>
    _inRealtimeSection(find.byType(SettingsHeaderSwitch));

Finder _crossfaderCardSwitch() => find.descendant(
  of: find.widgetWithText(SettingsSectionCard, 'Crossfader'),
  matching: find.byType(SettingsHeaderSwitch),
);

Finder _benchmarkButton() => _inRealtimeSection(find.byType(AppButton));

Future<void> _pumpPanel(
  WidgetTester tester, {
  required List<AppSettings> changed,
  AppSettings? draft,
  RealtimeStemsCapability? capability,
  List<String>? realtimeModels,
  bool running = false,
  double? fraction,
  String? benchmarkError,
  VoidCallback? onRunBenchmark,
}) async {
  final settings = draft ?? defaultAppSettings();
  await tester.pumpWidget(
    ProviderScope(
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SettingsMixerPanel(
              draft: settings,
              onChanged: changed.add,
              benchmark: RealtimeStemsBenchmarkRun(
                model: capability?.model ?? settings.realtimeStemsModel,
                running: running,
                completed: ((fraction ?? 0) * 100).round(),
                total: fraction == null ? 0 : 100,
                error: benchmarkError,
                capabilities: capability == null
                    ? const {}
                    : {capability.model: capability},
              ),
              realtimeModels:
                  realtimeModels ?? const [kDefaultRealtimeStemsModel],
              onRunBenchmark: onRunBenchmark,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Taps a row in the mixer meters card, scrolling it into view first.
Future<void> _tapMeterOption(WidgetTester tester, String label) async {
  final option = find.descendant(
    of: find.byType(SettingsSegmentedChoice<MixerMetersSetting>),
    matching: find.text(label),
  );
  await tester.ensureVisible(option);
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mixer settings exposes the realtime stems opt-in', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    await _pumpPanel(tester, changed: changed);

    expect(find.text('Realtime Stems'), findsOneWidget);
    final description = find.textContaining(
      'Tracks with offline stems always take priority.',
    );
    expect(description, findsOneWidget);

    // Offline stems are prioritized, and the warning to prefer them is bold.
    final text = tester.widget<Text>(description);
    final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
    final warning = spans.firstWhere(
      (span) => span.text?.contains('Not recommended.') ?? false,
    );
    expect(warning.style?.fontWeight, FontWeight.w700);
    expect(text.textSpan!.toPlainText(), isNot(contains('StemgenRT')));
    expect(text.textSpan!.toPlainText(), isNot(contains('default')));

    expect(defaultAppSettings().realtimeStems, isFalse);
    final realtimeSwitch = _realtimeSwitch();
    expect(realtimeSwitch, findsOneWidget);
    expect(tester.widget<SettingsHeaderSwitch>(realtimeSwitch).value, isFalse);

    await tester.ensureVisible(realtimeSwitch);
    await tester.pumpAndSettle();
    await tester.tap(realtimeSwitch);
    await tester.pumpAndSettle();
    expect(changed.single.realtimeStems, isTrue);
  }, semanticsEnabled: false);

  testWidgets('the benchmark action replaces the switch until it passes', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    final l10n = lookupAppLocalizations(const Locale('en'));
    var runs = 0;
    await _pumpPanel(tester, changed: changed, onRunBenchmark: () => runs++);

    expect(_realtimeSwitch(), findsNothing);
    expect(_benchmarkButton(), findsOneWidget);
    expect(
      find.text(l10n.settingsMixerRealtimeStemsRunBenchmark),
      findsOneWidget,
    );

    await tester.ensureVisible(_benchmarkButton());
    await tester.pumpAndSettle();
    await tester.tap(_benchmarkButton());
    expect(runs, 1);
  }, semanticsEnabled: false);

  testWidgets('a below-margin result keeps the switch hidden and shows why', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    var reruns = 0;
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpPanel(
      tester,
      changed: changed,
      capability: _capability(0.97),
      onRunBenchmark: () => reruns++,
    );

    expect(_realtimeSwitch(), findsNothing);
    expect(
      find.text(l10n.settingsMixerRealtimeStemsDeviceTooSlow),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons.ban), findsOneWidget);
    expect(
      find.text(l10n.settingsMixerRealtimeStemsRerunBenchmark),
      findsOneWidget,
    );

    await tester.ensureVisible(_benchmarkButton());
    await tester.pumpAndSettle();
    await tester.tap(_benchmarkButton());
    await tester.pumpAndSettle();
    expect(reruns, 1);
    expect(
      changed,
      isEmpty,
      reason: 'only a passing run may enable the switch',
    );
  }, semanticsEnabled: false);

  testWidgets('a passing result swaps the action for an enabled switch', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpPanel(
      tester,
      changed: changed,
      capability: _capability(1.42),
      onRunBenchmark: () {},
    );

    expect(_benchmarkButton(), findsNothing);
    final realtimeSwitch = _realtimeSwitch();
    expect(realtimeSwitch, findsOneWidget);
    expect(tester.widget<SettingsHeaderSwitch>(realtimeSwitch).enabled, isTrue);
    expect(
      find.text(l10n.settingsMixerRealtimeStemsDeviceReady),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons.badgeCheck), findsOneWidget);

    await tester.ensureVisible(realtimeSwitch);
    await tester.pumpAndSettle();
    await tester.tap(realtimeSwitch);
    await tester.pumpAndSettle();
    expect(changed.single.realtimeStems, isTrue);
  }, semanticsEnabled: false);

  testWidgets('the running benchmark disables its button and shows progress', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    await _pumpPanel(
      tester,
      changed: changed,
      capability: _capability(1.42),
      running: true,
      fraction: 0.5,
      onRunBenchmark: () {},
    );

    expect(_realtimeSwitch(), findsNothing);
    final button = tester.widget<AppButton>(_benchmarkButton());
    expect(button.onPress, isNull);
    expect(find.textContaining('50%'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('an enabled setting hides the benchmark action and badge', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpPanel(
      tester,
      changed: changed,
      draft: copyAppSettings(defaultAppSettings(), realtimeStems: true),
      capability: _capability(1.42),
      onRunBenchmark: () {},
    );

    expect(_benchmarkButton(), findsNothing);
    expect(find.byIcon(LucideIcons.badgeCheck), findsNothing);
    expect(find.text(l10n.settingsMixerRealtimeStemsDeviceReady), findsNothing);
    final realtimeSwitch = _realtimeSwitch();
    expect(realtimeSwitch, findsOneWidget);
    expect(tester.widget<SettingsHeaderSwitch>(realtimeSwitch).value, isTrue);
  }, semanticsEnabled: false);

  testWidgets('a failed run reports the error in place of the value', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    await _pumpPanel(
      tester,
      changed: changed,
      benchmarkError: 'model download failed',
      onRunBenchmark: () {},
    );

    expect(find.textContaining('model download failed'), findsOneWidget);
    expect(_realtimeSwitch(), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('crossfader card selects a preset and toggles the flags', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    await _pumpPanel(tester, changed: changed);

    expect(find.text('Crossfader'), findsOneWidget);
    expect(find.byType(SettingsSegmentedChoice<String>), findsOneWidget);
    expect(find.text('Constant power'), findsOneWidget);
    expect(find.text('Linear'), findsOneWidget);
    expect(find.text('Fast cut'), findsOneWidget);

    final linear = find.text('Linear');
    await tester.ensureVisible(linear);
    await tester.pumpAndSettle();
    await tester.tap(linear);
    await tester.pumpAndSettle();
    expect(changed.last.defaultCrossfaderCurve, 'linear');

    final invert = find.text('Invert (swap A and B)');
    await tester.ensureVisible(invert);
    await tester.pumpAndSettle();
    await tester.tap(invert);
    await tester.pumpAndSettle();
    expect(changed.last.crossfaderBehavior.hamster, isTrue);
    expect(changed.last.crossfaderBehavior.disabled, isFalse);

    // The on/off lives in the card heading, next to the title, and reads on
    // while the crossfader is active.
    expect(find.text('Disable the crossfader'), findsNothing);
    final disable = _crossfaderCardSwitch();
    expect(disable, findsOneWidget);
    expect(tester.widget<SettingsHeaderSwitch>(disable).value, isTrue);
    await tester.ensureVisible(disable);
    await tester.pumpAndSettle();
    await tester.tap(disable);
    await tester.pumpAndSettle();
    expect(changed.last.crossfaderBehavior.disabled, isTrue);
  }, semanticsEnabled: false);

  testWidgets('a disabled crossfader collapses the card body', (tester) async {
    await _pumpPanel(
      tester,
      changed: [],
      draft: copyAppSettings(
        defaultAppSettings(),
        crossfaderBehavior: const CrossfaderBehaviorSetting(
          disabled: true,
          hamster: false,
        ),
      ),
    );

    final crossfaderSwitch = _crossfaderCardSwitch();
    expect(
      tester.widget<SettingsHeaderSwitch>(crossfaderSwitch).value,
      isFalse,
    );
    expect(find.byType(SettingsSegmentedChoice<String>), findsNothing);
    expect(find.text('Invert (swap A and B)'), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('the mixer panel offers the meter width as segments', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    await _pumpPanel(tester, changed: changed);

    final meters = tester.widget<SettingsSegmentedChoice<MixerMetersSetting>>(
      find.byType(SettingsSegmentedChoice<MixerMetersSetting>),
    );
    expect(meters.value, MixerMetersSetting.mono);
    expect(meters.options.map((option) => option.value), [
      MixerMetersSetting.none,
      MixerMetersSetting.mono,
      MixerMetersSetting.stereo,
    ]);

    await _tapMeterOption(tester, 'Stereo');

    expect(changed.last.mixerMeters, MixerMetersSetting.stereo);

    await _tapMeterOption(tester, 'None');

    expect(changed.last.mixerMeters, MixerMetersSetting.none);
  }, semanticsEnabled: false);

  testWidgets('the meter segments highlight Off when the meters are off', (
    tester,
  ) async {
    await _pumpPanel(
      tester,
      changed: [],
      draft: copyAppSettings(
        defaultAppSettings(),
        mixerMeters: MixerMetersSetting.none,
      ),
    );

    final meters = tester.widget<SettingsSegmentedChoice<MixerMetersSetting>>(
      find.byType(SettingsSegmentedChoice<MixerMetersSetting>),
    );
    expect(meters.value, MixerMetersSetting.none);
  }, semanticsEnabled: false);

  testWidgets('the model selector appears with two models and emits changes', (
    tester,
  ) async {
    final changed = <AppSettings>[];
    await _pumpPanel(
      tester,
      changed: changed,
      realtimeModels: kRealtimeStemModels,
    );

    final selectFinder = find.byType(SettingsSelect<String>);
    expect(selectFinder, findsOneWidget);
    final select = tester.widget<SettingsSelect<String>>(selectFinder);
    expect(select.value, kDefaultRealtimeStemsModel);
    expect(select.options, kRealtimeStemModels);
    expect(select.enabled, isTrue);
    expect(find.text('StemgenRT (CPU)'), findsOneWidget);

    await tester.ensureVisible(selectFinder);
    await tester.pumpAndSettle();
    await tester.tap(selectFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.text('HTDemucs (GPU)').last);
    await tester.pumpAndSettle();

    expect(changed.last.realtimeStemsModel, 'htdemucs_mixxx_v1');
  }, semanticsEnabled: false);

  testWidgets('the model selector is hidden when only one model is offered', (
    tester,
  ) async {
    await _pumpPanel(
      tester,
      changed: [],
      realtimeModels: const [kDefaultRealtimeStemsModel],
    );

    expect(find.byType(SettingsSelect<String>), findsNothing);
    expect(find.text('StemgenRT (CPU)'), findsNothing);
    expect(find.text('HTDemucs (GPU)'), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('HTDemucs shows the GPU/memory warning instead of CPU copy', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpPanel(
      tester,
      changed: [],
      draft: copyAppSettings(
        defaultAppSettings(),
        realtimeStemsModel: 'htdemucs_mixxx_v1',
      ),
      realtimeModels: kRealtimeStemModels,
    );

    final description = find.textContaining(
      'Tracks with offline stems always take priority.',
    );
    expect(description, findsOneWidget);
    final text = tester.widget<Text>(description);
    final plain = text.textSpan!.toPlainText();
    expect(plain, contains(l10n.settingsMixerRealtimeStemsHtdemucsWarning));
    expect(plain, isNot(contains(l10n.settingsMixerRealtimeStemsWarning)));
    expect(
      plain,
      isNot(contains(l10n.settingsMixerRealtimeStemsNotRecommended)),
    );
    expect(find.text('HTDemucs (GPU)'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets(
    'a capability for the other model neither enables nor reads ready',
    (tester) async {
      final changed = <AppSettings>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      await _pumpPanel(
        tester,
        changed: changed,
        realtimeModels: kRealtimeStemModels,
        capability: _capability(1.42, model: 'htdemucs_mixxx_v1'),
        onRunBenchmark: () {},
      );

      expect(_realtimeSwitch(), findsNothing);
      expect(
        find.text(l10n.settingsMixerRealtimeStemsDeviceReady),
        findsNothing,
      );
      expect(find.byIcon(LucideIcons.badgeCheck), findsNothing);
      expect(_benchmarkButton(), findsOneWidget);
      expect(
        find.text(l10n.settingsMixerRealtimeStemsRunBenchmark),
        findsOneWidget,
      );
    },
    semanticsEnabled: false,
  );

  testWidgets('the model selector is disabled while realtime stems is on', (
    tester,
  ) async {
    await _pumpPanel(
      tester,
      changed: [],
      draft: copyAppSettings(defaultAppSettings(), realtimeStems: true),
      realtimeModels: kRealtimeStemModels,
      onRunBenchmark: () {},
    );

    final select = tester.widget<SettingsSelect<String>>(
      find.byType(SettingsSelect<String>),
    );
    expect(select.enabled, isFalse);
  }, semanticsEnabled: false);

  testWidgets('the benchmark action still fires for HTDemucs', (tester) async {
    var runs = 0;
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpPanel(
      tester,
      changed: [],
      draft: copyAppSettings(
        defaultAppSettings(),
        realtimeStemsModel: 'htdemucs_mixxx_v1',
      ),
      realtimeModels: kRealtimeStemModels,
      onRunBenchmark: () => runs++,
    );

    final button = _benchmarkButton();
    expect(button, findsOneWidget);
    expect(
      find.text(l10n.settingsMixerRealtimeStemsRunBenchmark),
      findsOneWidget,
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    expect(runs, 1);
  }, semanticsEnabled: false);
}
