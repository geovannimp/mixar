import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_leave_guard.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_mixer_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_card.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/fake_settings_transport.dart';
import 'support/mixar_dialog_scrim.dart';
import 'support/mixar_material_app.dart';

/// Pumps the page on its own: [overrides] supply the settings host, and each
/// test adds only what its own scenario needs.
Future<void> _pumpSettingsPage(
  WidgetTester tester, {
  required List<Override> overrides,
  SettingsSection initialSection = SettingsSection.ui,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Scaffold(body: SettingsPage(initialSection: initialSection)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _runBenchmarkButton(AppLocalizations l10n) =>
    find.widgetWithText(AppButton, l10n.settingsMixerRealtimeStemsRunBenchmark);

Finder _realtimeStemsSwitch(AppLocalizations l10n) => find.descendant(
  of: find.widgetWithText(
    SettingsSectionCard,
    l10n.settingsMixerRealtimeStemsTitle,
  ),
  matching: find.byType(SettingsHeaderSwitch),
);

Future<void> _selectRealtimeModel(WidgetTester tester, String model) async {
  final mixer = tester.widget<SettingsMixerPanel>(
    find.byType(SettingsMixerPanel),
  );
  mixer.onChanged(copyAppSettings(mixer.draft, realtimeStemsModel: model));
  await tester.pumpAndSettle();
}

Future<void> _passBenchmark(
  WidgetTester tester,
  FakeSettingsTransport settings,
  AppLocalizations l10n,
  String model,
) async {
  settings.benchmarkEvents = Stream.value(
    RealtimeStemsBenchmarkProgress(
      model: model,
      completed: 4,
      total: 4,
      capability: RealtimeStemsCapability(
        model: model,
        ep: model == kDefaultRealtimeStemsModel ? 'cpu' : 'webgpu',
        avgUnitMs: 10,
        realtime: 2,
        units: 4,
        modelSha: 'model-sha',
        allowed: true,
      ),
    ),
  );
  final run = _runBenchmarkButton(l10n);
  await tester.ensureVisible(run);
  await tester.pumpAndSettle();
  await tester.tap(run);
  await tester.pumpAndSettle();
  _expectBenchmarkReady(tester, l10n);
}

void _expectBenchmarkReady(WidgetTester tester, AppLocalizations l10n) {
  expect(find.text(l10n.settingsMixerRealtimeStemsDeviceReady), findsOneWidget);
  expect(
    tester.widget<SettingsHeaderSwitch>(_realtimeStemsSwitch(l10n)).enabled,
    isTrue,
  );
}

class _ModelStorage extends FakeLibraryTransport {
  @override
  Future<StorageUsage> storageUsage() async => StorageUsage(
    stemsBytes: BigInt.zero,
    modelsBytes: BigInt.from(304413278),
    waveformBytes: BigInt.zero,
    metadataBytes: BigInt.zero,
  );
}

void main() {
  testWidgets('a dirty section asks before the sidebar leaves it', (
    tester,
  ) async {
    final baseline = defaultAppSettings();
    final settings = FakeSettingsTransport(baseline);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpSettingsPage(
      tester,
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        appSettingsProvider.overrideWith((_) async => baseline),
        audioDevicesProvider.overrideWith((ref) async => const []),
      ],
    );

    Future<void> pick(SettingsSection section) async {
      await tester.tap(
        find.descendant(
          of: find.byType(SettingsSidebar),
          matching: find.text(section.label(l10n)),
        ),
      );
      await tester.pumpAndSettle();
    }

    // A view-only edit, so the save below never reaches the engine.
    tester
        .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
        .onChanged(copyAppSettings(baseline, theme: ThemeSetting.light));
    await tester.pumpAndSettle();

    await pick(SettingsSection.audio);
    expect(find.text(l10n.settingsUnsavedTitle), findsOneWidget);
    expect(find.text(l10n.settingsSectionUnsavedBody), findsOneWidget);

    // Both prompts offer Discard and Save only; dismissing the card is how
    // the user stays put.
    expect(find.widgetWithText(AppButton, l10n.settingsCancel), findsNothing);
    expect(
      find.widgetWithText(AppButton, l10n.settingsDiscard),
      findsOneWidget,
    );
    expect(find.widgetWithText(AppButton, l10n.settingsSave), findsOneWidget);
    await dismissMixarDialogScrim(tester);
    expect(find.text(l10n.settingsUnsavedTitle), findsNothing);
    expect(find.byType(SettingsUiPanel), findsOneWidget);
    expect(
      find.widgetWithText(AppButton, l10n.settingsSaveChanges),
      findsOneWidget,
    );

    // Save stores the edit and opens the section that was asked for.
    await pick(SettingsSection.audio);
    await tester.tap(find.widgetWithText(AppButton, l10n.settingsSave));
    await tester.pumpAndSettle();
    expect(settings.stored.theme, ThemeSetting.light);
    expect(find.byType(SettingsAudioPanel), findsOneWidget);
    expect(
      find.widgetWithText(AppButton, l10n.settingsSaveChanges),
      findsNothing,
    );

    // Discard also leaves clean: the next section never inherits the edit.
    tester
        .widget<SettingsAudioPanel>(find.byType(SettingsAudioPanel))
        .onChanged(copyAppSettings(baseline, bufferSize: 1024));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(AppButton, l10n.settingsSaveChanges),
      findsOneWidget,
    );
    await pick(SettingsSection.ui);
    await tester.tap(find.widgetWithText(AppButton, l10n.settingsDiscard));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsUiPanel), findsOneWidget);
    expect(
      tester
          .widget<SettingsUiPanel>(find.byType(SettingsUiPanel))
          .draft
          .bufferSize,
      baseline.bufferSize,
      reason: 'the discarded edit is gone',
    );
  });

  testWidgets('canceling restart while leaving preserves the dirty draft', (
    tester,
  ) async {
    final baseline = copyAppSettings(defaultAppSettings(), numDecks: 2);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpSettingsPage(
      tester,
      overrides: [appSettingsProvider.overrideWith((ref) async => baseline)],
      initialSection: SettingsSection.mixer,
    );

    // The shell asks the page before leaving it; the page owns the draft.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );
    Future<bool> leave() => container.read(settingsLeaveGuardProvider)!();

    bool? left;

    /// Asks the page to leave the way the shell does, and records the answer.
    Future<void> askToLeave() async {
      unawaited(leave().then((value) => left = value));
      await tester.pumpAndSettle();
    }

    tester
        .widget<SettingsMixerPanel>(find.byType(SettingsMixerPanel))
        .onChanged(copyAppSettings(baseline, numDecks: 4));
    await tester.pumpAndSettle();
    await askToLeave();
    expect(find.text(l10n.settingsUnsavedTitle), findsOneWidget);

    await tester.tap(find.widgetWithText(AppButton, l10n.settingsSave).last);
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsLayoutDeckCountRestartTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, l10n.settingsCancel));
    await tester.pumpAndSettle();

    expect(left, isFalse);
    expect(
      tester
          .widget<SettingsMixerPanel>(find.byType(SettingsMixerPanel))
          .draft
          .numDecks,
      4,
    );
    expect(
      find.widgetWithText(AppButton, l10n.settingsSaveChanges),
      findsOneWidget,
    );
    expect(
      tester
          .widget<AppButton>(
            find.widgetWithText(AppButton, l10n.settingsSaveChanges),
          )
          .onPress,
      isNotNull,
    );

    await askToLeave();
    expect(find.text(l10n.settingsUnsavedTitle), findsOneWidget);
    // Same footer as the section prompt: no Cancel, dismissing is the way to
    // stay put.
    expect(find.widgetWithText(AppButton, l10n.settingsCancel), findsNothing);
    expect(
      find.widgetWithText(AppButton, l10n.settingsDiscard),
      findsOneWidget,
    );
    expect(find.widgetWithText(AppButton, l10n.settingsSave), findsOneWidget);
    // Clear the earlier answer: the dismissal below must complete the pending
    // leave with false, not inherit it.
    left = null;
    await dismissMixarDialogScrim(tester);
    expect(left, isFalse);

    // Discarding is a real leave: the shell may navigate away.
    await askToLeave();
    await tester.tap(find.widgetWithText(AppButton, l10n.settingsDiscard));
    await tester.pumpAndSettle();
    expect(left, isTrue);
  });

  testWidgets('running the benchmark forwards the selected live model', (
    tester,
  ) async {
    final baseline = copyAppSettings(
      defaultAppSettings(),
      realtimeStemsModel: 'htdemucs_mixxx_v1',
    );
    final settings = FakeSettingsTransport(baseline);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpSettingsPage(
      tester,
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        appSettingsProvider.overrideWith((_) async => baseline),
        realtimeStemModelsProvider.overrideWith((_) => kRealtimeStemModels),
      ],
      initialSection: SettingsSection.mixer,
    );

    final run = find.widgetWithText(
      AppButton,
      l10n.settingsMixerRealtimeStemsRunBenchmark,
    );
    expect(run, findsOneWidget);
    await tester.ensureVisible(run);
    await tester.pumpAndSettle();
    await tester.tap(run);
    await tester.pumpAndSettle();

    expect(settings.benchmarkModels, ['htdemucs_mixxx_v1']);
  }, semanticsEnabled: false);

  for (final first in kRealtimeStemModels) {
    testWidgets('keeps both passing benchmarks when $first runs first', (
      tester,
    ) async {
      final second = kRealtimeStemModels.singleWhere((model) => model != first);
      final baseline = copyAppSettings(
        defaultAppSettings(),
        realtimeStemsModel: first,
      );
      final settings = FakeSettingsTransport(baseline);
      final l10n = lookupAppLocalizations(const Locale('en'));
      await _pumpSettingsPage(
        tester,
        overrides: [
          settingsTransportProvider.overrideWith((_) async => settings),
          appSettingsProvider.overrideWith((_) async => baseline),
          realtimeStemModelsProvider.overrideWith((_) => kRealtimeStemModels),
        ],
        initialSection: SettingsSection.mixer,
      );

      await _passBenchmark(tester, settings, l10n, first);
      await _selectRealtimeModel(tester, second);
      expect(_realtimeStemsSwitch(l10n), findsNothing);
      await _passBenchmark(tester, settings, l10n, second);

      await _selectRealtimeModel(tester, first);
      _expectBenchmarkReady(tester, l10n);
      await _selectRealtimeModel(tester, second);
      _expectBenchmarkReady(tester, l10n);
    }, semanticsEnabled: false);
  }

  testWidgets('rerunning a model drops only its own result even on error', (
    tester,
  ) async {
    const stemgen = kDefaultRealtimeStemsModel;
    const htdemucs = 'htdemucs_mixxx_v1';
    final baseline = defaultAppSettings();
    final settings = FakeSettingsTransport(baseline);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpSettingsPage(
      tester,
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        appSettingsProvider.overrideWith((_) async => baseline),
        realtimeStemModelsProvider.overrideWith((_) => kRealtimeStemModels),
      ],
      initialSection: SettingsSection.mixer,
    );
    await _passBenchmark(tester, settings, l10n, stemgen);
    await _selectRealtimeModel(tester, htdemucs);
    await _passBenchmark(tester, settings, l10n, htdemucs);

    final events = StreamController<RealtimeStemsBenchmarkProgress>();
    settings.benchmarkEvents = events.stream;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsMixerPanel)),
    );
    unawaited(
      container.read(realtimeStemsBenchmarkProvider.notifier).run(htdemucs),
    );
    await tester.pumpAndSettle();
    events.add(
      const RealtimeStemsBenchmarkProgress(
        model: htdemucs,
        completed: 2,
        total: 4,
      ),
    );
    await tester.pumpAndSettle();
    expect(_realtimeStemsSwitch(l10n), findsNothing);
    expect(find.textContaining('50%'), findsOneWidget);

    await _selectRealtimeModel(tester, stemgen);
    _expectBenchmarkReady(tester, l10n);
    expect(find.textContaining('50%'), findsNothing);

    events.addError(StateError('WebGPU session unavailable'));
    unawaited(events.close());
    await tester.pumpAndSettle();
    _expectBenchmarkReady(tester, l10n);
    expect(find.textContaining('WebGPU session unavailable'), findsNothing);

    await _selectRealtimeModel(tester, htdemucs);
    expect(find.textContaining('WebGPU session unavailable'), findsOneWidget);
    expect(_realtimeStemsSwitch(l10n), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('benchmark feedback follows the model that was measured', (
    tester,
  ) async {
    final baseline = copyAppSettings(
      defaultAppSettings(),
      realtimeStemsModel: 'htdemucs_mixxx_v1',
    );
    final events = StreamController<RealtimeStemsBenchmarkProgress>();
    final settings = FakeSettingsTransport(baseline)
      ..benchmarkEvents = events.stream;
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpSettingsPage(
      tester,
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        appSettingsProvider.overrideWith((_) async => baseline),
        realtimeStemModelsProvider.overrideWith((_) => kRealtimeStemModels),
      ],
      initialSection: SettingsSection.mixer,
    );

    final run = find.widgetWithText(
      AppButton,
      l10n.settingsMixerRealtimeStemsRunBenchmark,
    );
    await tester.ensureVisible(run);
    await tester.pumpAndSettle();
    await tester.tap(run);
    await tester.pump();
    events.add(
      const RealtimeStemsBenchmarkProgress(
        model: 'htdemucs_mixxx_v1',
        completed: 2,
        total: 4,
      ),
    );
    await tester.pump();
    final progress = find.textContaining('50%');
    expect(progress, findsOneWidget);

    Future<void> select(AppSettings draft) async {
      tester
          .widget<SettingsMixerPanel>(find.byType(SettingsMixerPanel))
          .onChanged(draft);
      await tester.pumpAndSettle();
    }

    await select(copyAppSettings(baseline, realtimeStemsModel: 'stemgenrt_v1'));
    expect(progress, findsNothing);
    expect(tester.widget<AppButton>(run).onPress, isNull);
    const error = 'WebGPU session unavailable';
    events.add(
      const RealtimeStemsBenchmarkProgress(
        model: 'htdemucs_mixxx_v1',
        completed: 2,
        total: 4,
        error: error,
      ),
    );
    await events.close();
    await tester.pumpAndSettle();
    final failure = find.text(
      l10n.settingsMixerRealtimeStemsBenchmarkFailed(error),
    );
    expect(failure, findsNothing);
    expect(tester.widget<AppButton>(run).onPress, isNotNull);
    await select(baseline);
    expect(failure, findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('clearing the stem models discards both passing benchmarks', (
    tester,
  ) async {
    const htdemucs = 'htdemucs_mixxx_v1';
    final baseline = copyAppSettings(
      defaultAppSettings(),
      realtimeStemsModel: htdemucs,
    );
    final settings = FakeSettingsTransport(baseline);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await _pumpSettingsPage(
      tester,
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        appSettingsProvider.overrideWith((_) async => baseline),
        realtimeStemModelsProvider.overrideWith((_) => kRealtimeStemModels),
        libraryTransportProvider.overrideWith((_) async => _ModelStorage()),
      ],
      initialSection: SettingsSection.mixer,
    );

    final run = _runBenchmarkButton(l10n);
    await _selectRealtimeModel(tester, kDefaultRealtimeStemsModel);
    await _passBenchmark(tester, settings, l10n, kDefaultRealtimeStemsModel);
    await _selectRealtimeModel(tester, htdemucs);
    await _passBenchmark(tester, settings, l10n, htdemucs);

    Future<void> pick(SettingsSection section) async {
      await tester.tap(
        find.descendant(
          of: find.byType(SettingsSidebar),
          matching: find.text(section.label(l10n)),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pick(SettingsSection.storage);
    final modelRow = find
        .ancestor(
          of: find.text(l10n.settingsStorageStemModel),
          matching: find.byType(Row),
        )
        .first;
    final clear = find.descendant(
      of: modelRow,
      matching: find.widgetWithText(AppButton, l10n.commonClear),
    );
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsStorageClearModelTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, l10n.commonClear).last);
    await tester.pumpAndSettle();

    await pick(SettingsSection.mixer);
    expect(find.text(l10n.settingsMixerRealtimeStemsDeviceReady), findsNothing);
    expect(run, findsOneWidget);
    expect(_realtimeStemsSwitch(l10n), findsNothing);
    await _selectRealtimeModel(tester, kDefaultRealtimeStemsModel);
    expect(find.text(l10n.settingsMixerRealtimeStemsDeviceReady), findsNothing);
    expect(run, findsOneWidget);
    expect(_realtimeStemsSwitch(l10n), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('adopts audio outputs saved outside the page', (tester) async {
    var saved = defaultAppSettings();
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith((ref) async => saved),
        audioDevicesProvider.overrideWith(
          (ref) async => const <OutputDevice>[],
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pumpAudioSettings(tester, container);
    expect(
      tester
          .widget<SettingsAudioPanel>(find.byType(SettingsAudioPanel))
          .draft
          .masterBus
          .deviceId,
      'default',
    );

    // What the controller audio prompt saves while Settings is open.
    saved = copyAppSettings(
      saved,
      masterBus: const BusRouteSettings(
        deviceId: 'cpal:ddj',
        leftChannel: 1,
        rightChannel: 2,
        mode: BusChannelMode.stereo,
      ),
      previewEnabled: true,
      previewBus: const BusRouteSettings(
        deviceId: 'cpal:ddj',
        leftChannel: 3,
        rightChannel: 4,
        mode: BusChannelMode.stereo,
      ),
    );
    container.invalidate(appSettingsProvider);
    await tester.pumpAndSettle();

    final panel = tester.widget<SettingsAudioPanel>(
      find.byType(SettingsAudioPanel),
    );
    expect(panel.draft.masterBus.deviceId, 'cpal:ddj');
    expect(panel.draft.previewEnabled, isTrue);
    expect(panel.draft.previewBus.leftChannel, 3);
  });

  testWidgets('keeps dirty edits while adopting an external audio save', (
    tester,
  ) async {
    var saved = defaultAppSettings();
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith((ref) async => saved),
        audioDevicesProvider.overrideWith(
          (ref) async => const <OutputDevice>[],
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pumpAudioSettings(tester, container);

    tester
        .widget<SettingsAudioPanel>(find.byType(SettingsAudioPanel))
        .onChanged(copyAppSettings(defaultAppSettings(), bufferSize: 1024));
    await tester.pumpAndSettle();

    saved = copyAppSettings(
      saved,
      masterBus: const BusRouteSettings(
        deviceId: 'cpal:ddj',
        leftChannel: 1,
        rightChannel: 2,
        mode: BusChannelMode.stereo,
      ),
    );
    container.invalidate(appSettingsProvider);
    await tester.pumpAndSettle();

    final panel = tester.widget<SettingsAudioPanel>(
      find.byType(SettingsAudioPanel),
    );
    expect(panel.draft.bufferSize, 1024, reason: 'local edit is preserved');
    expect(panel.draft.masterBus.deviceId, 'cpal:ddj');
  });
}

Future<void> _pumpAudioSettings(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: const Scaffold(
          body: SettingsPage(initialSection: SettingsSection.audio),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
