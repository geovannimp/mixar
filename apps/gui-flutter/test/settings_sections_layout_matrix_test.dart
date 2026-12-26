import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_analysis_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_controllers_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_deck_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_integrations_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_layout_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_mixer_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_privacy_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_session_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_storage_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_waveform_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

const _longMappingId =
    'pioneer-ddj-400-rekordbox-mapping-with-an-extremely-long-id';
const _longDeviceMappingId =
    'pioneer.ddj-400.rekordbox.audio.midi.long.device.id';
const _longControllerLabel =
    'Pioneer DJ DDJ-400 Rekordbox Mapping With A Very Long Controller Name';
const _longDeviceId =
    'cpal:pioneer-ddj-400-rekordbox-audio-midi-interface-with-very-long-name';
const _longAudioDeviceName =
    'Pioneer DJ DDJ-400 Rekordbox Audio MIDI Interface With A Very Long Device Name';
const _longPortName =
    'Pioneer DJ DDJ-400 Rekordbox Audio MIDI Interface With A Very Long Port Name 14:0';
const _longOutputPortName =
    'Virtual Output Port With A Very Long Device Name 28:0';
const _longProductName =
    'DDJ-400 Rekordbox Audio MIDI Controller With An Extremely Long Product Name';

const _longMapping = ControllerMappingInfo(
  id: _longMappingId,
  deviceId: _longDeviceMappingId,
  vendorName: 'Pioneer DJ',
  productName: _longProductName,
  version: '1.2.3',
  updateAvailable: true,
  midiNameContains: ['DDJ-400'],
  audio: ControllerAudioHints(
    outputNameContains: ['DDJ-400'],
    masterChannels: ControllerChannelPair(left: 1, right: 2),
  ),
  attached: false,
);

const _longDevices = [
  ControllerDeviceInfo(
    portName: _longPortName,
    direction: ControllerDeviceDirection.input,
    matchedMappingId: _longMappingId,
  ),
  ControllerDeviceInfo(
    portName: _longOutputPortName,
    direction: ControllerDeviceDirection.output,
  ),
];

const _masterBus = BusRouteSettings(
  deviceId: _longDeviceId,
  leftChannel: 1,
  rightChannel: 2,
  mode: BusChannelMode.stereo,
);
const _previewBus = BusRouteSettings(
  deviceId: _longDeviceId,
  leftChannel: 3,
  rightChannel: 4,
  mode: BusChannelMode.stereo,
);
const _audioOverride = ControllerAudioOverride(
  mappingId: _longMappingId,
  controllerLabel: _longControllerLabel,
  outputDeviceId: _longDeviceId,
  masterOverridden: true,
  masterBus: _masterBus,
  previewOverridden: true,
  previewBus: _previewBus,
);

final _longAudioDevices = <OutputDevice>[
  OutputDevice(
    id: _longDeviceId,
    name: _longAudioDeviceName,
    isDefault: false,
    maxChannels: 4,
    defaultSampleRates: Uint32List.fromList([48000]),
    sampleRateRanges: const [SampleRateRange(min: 48000, max: 48000)],
    mixSampleRate: 48000,
  ),
];

class _AttachedIds extends AttachedMappingIds {
  new(this.ids);

  final Set<String> ids;

  @override
  Set<String> build() => ids;
}

void main() {
  Widget panelFor(SettingsSection section, AppSettings draft) {
    final key = GlobalKey();
    return switch (section) {
      SettingsSection.ui => SettingsUiPanel(draft: draft, onChanged: (_) {}),
      SettingsSection.layout => SettingsLayoutPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.audio => SettingsAudioPanel(
        draft: draft,
        previewBusCardKey: key,
        onChanged: (_) {},
      ),
      SettingsSection.mixer => SettingsMixerPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.curves => const SizedBox.shrink(),
      SettingsSection.waveform => SettingsWaveformPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.deck => SettingsDeckPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.library => SettingsLibraryPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.analysis => SettingsAnalysisPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.integrations => SettingsIntegrationsPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.storage => const SettingsStoragePanel(),
      SettingsSection.session => SettingsSessionPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.controllers => SettingsControllersPanel(
        draft: draft,
        onChanged: (_) {},
      ),
      SettingsSection.privacy => SettingsPrivacyPanel(
        draft: draft,
        onChanged: (_) {},
      ),
    };
  }

  Future<void> pumpSection(
    WidgetTester tester, {
    required SettingsSection section,
    required double width,
    required double textScale,
    required Locale locale,
    MixarThemeData? theme,
  }) async {
    final draft = copyAppSettings(
      defaultAppSettings(),
      libraryDrawerEnabled: true,
      previewEnabled: true,
      numDecks: 4,
      deckDefaultSamplerBankId: const [null, null, null, null],
      stemsModel: 'scnet_int8_v1',
      trackEndWarning: true,
      vinylBrakePause: true,
      faderStartEnabled: true,
      historyEnabled: true,
      masterBus: _masterBus,
      previewBus: _previewBus,
      controllerAudioOverride: _audioOverride,
      trustedControllerDeviceIds: const [_longDeviceMappingId],
      alwaysSwitchAudioDeviceIds: const [_longDeviceMappingId],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((_) async => draft),
          audioDevicesProvider.overrideWith((_) async => _longAudioDevices),
          samplerBanksProvider.overrideWith((_) async => const []),
          controllerTransportProvider.overrideWith((_) async => null),
          controllerMappingsProvider.overrideWith(
            (_) async => const [_longMapping],
          ),
          controllerDevicesProvider.overrideWith((_) async => _longDevices),
          attachedMappingIdsProvider.overrideWith(
            () => _AttachedIds({_longMappingId}),
          ),
          mixxxDatabasePathProvider.overrideWith((_) async => null),
          rekordboxDatabasePathProvider.overrideWith((_) async => null),
          libraryTransportProvider.overrideWith(
            (_) async => FakeLibraryTransport(),
          ),
        ],
        child: mixarTestMaterialApp(
          theme: theme ?? MixarThemeData.dark(),
          locale: locale,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(width: width, child: panelFor(section, draft)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester.takeException(),
      isNull,
      reason: '${section.name} at ${width.toInt()} scale $textScale $locale',
    );
  }

  for (final width in const [390.0, 560.0, 932.0, 1280.0]) {
    for (final textScale in const [1.0, 1.3]) {
      for (final locale in const [Locale('en'), Locale('pt', 'BR')]) {
        testWidgets(
          'every section fits at ${width.toInt()} scale $textScale $locale',
          (tester) async {
            tester.view.physicalSize = Size(mathMax(width, 400), 1000);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            for (final section in kSettingsSections) {
              await pumpSection(
                tester,
                section: section,
                width: width,
                textScale: textScale,
                locale: locale,
              );
            }
          },
          semanticsEnabled: false,
        );
      }
    }
  }

  for (final width in const [390.0, 560.0]) {
    testWidgets('every section fits in light theme at ${width.toInt()} pt_BR', (
      tester,
    ) async {
      tester.view.physicalSize = Size(mathMax(width, 400), 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final section in kSettingsSections) {
        await pumpSection(
          tester,
          section: section,
          width: width,
          textScale: 1.3,
          locale: const Locale('pt', 'BR'),
          theme: MixarThemeData.light(),
        );
      }
    }, semanticsEnabled: false);
  }
}

double mathMax(double a, double b) => a > b ? a : b;
