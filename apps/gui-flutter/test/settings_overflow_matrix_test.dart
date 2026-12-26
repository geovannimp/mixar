import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_availability.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/controller_mapping_row.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_joined_toggles.dart';
import 'package:gui_flutter/widgets/settings/settings_menu_row.dart';
import 'package:gui_flutter/widgets/settings/settings_narrow_menu.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_checkbox.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_switch.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

const _mappingId = 'pioneer-ddj-400';
const _deviceId = 'pioneer-ddj-400-usb';
const _mappingName = 'Pioneer DJ DDJ-400';
const _portName = 'DDJ-400 MIDI 1';

const _mapping = ControllerMappingInfo(
  id: _mappingId,
  deviceId: _deviceId,
  vendorName: 'Pioneer DJ',
  productName: 'DDJ-400',
  version: '1.2.3',
  updateAvailable: true,
  midiNameContains: ['DDJ-400'],
  audio: ControllerAudioHints(
    outputNameContains: ['DDJ-400'],
    masterChannels: ControllerChannelPair(left: 1, right: 2),
    headphoneChannels: ControllerChannelPair(left: 3, right: 4),
  ),
  attached: true,
);

const _devices = [
  ControllerDeviceInfo(
    portName: _portName,
    direction: ControllerDeviceDirection.input,
    matchedMappingId: _mappingId,
  ),
  ControllerDeviceInfo(
    portName: 'DDJ-400 MIDI 2',
    direction: ControllerDeviceDirection.output,
    matchedMappingId: _mappingId,
  ),
];

final _audioDevices = <OutputDevice>[
  OutputDevice(
    id: 'cpal:ddj',
    name: 'DDJ-400 Audio',
    isDefault: true,
    maxChannels: 4,
    defaultSampleRates: Uint32List.fromList([48000]),
    mixSampleRate: 48000,
    sampleRateRanges: const [SampleRateRange(min: 48000, max: 48000)],
  ),
];

class _FakeControllerTransport implements ControllerTransport {
  var _disposed = false;

  @override
  void dispose() {
    _disposed = true;
  }

  @override
  bool get isDisposed => _disposed;

  @override
  Future<void> disableMapping({required String mappingId}) async {}

  @override
  Future<void> enableMapping({
    required String mappingId,
    String? portName,
  }) async {}

  @override
  Future<List<ControllerDeviceInfo>> listDevices() async => _devices;

  @override
  Future<List<ControllerMappingInfo>> listMappings() async => const [_mapping];

  @override
  Future<List<Event>> pendingOffers() async => const [];

  @override
  Future<void> updateAllMappings() async {}

  @override
  Future<void> updateMapping({required String mappingId}) async {}
}

class _StorageLibraryTransport extends FakeLibraryTransport {
  @override
  Future<StorageUsage> storageUsage() async => StorageUsage(
    stemsBytes: BigInt.from(1024),
    modelsBytes: BigInt.from(2048),
    waveformBytes: BigInt.from(3072),
    metadataBytes: BigInt.from(4096),
  );
}

AppSettings _richDraft() => copyAppSettings(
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
  volumeNormalizerEnabled: true,
  showMixer: true,
  showWaveform: true,
  showFxBar: true,
  showCrossfader: true,
);

Future<void> _pumpSection(
  WidgetTester tester, {
  required SettingsSection section,
  required Size size,
  required double textScale,
  required Locale locale,
  bool rich = false,
  bool openInitialSectionOnNarrow = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  final baseline = rich ? _richDraft() : defaultAppSettings();
  final overrides = rich
      ? [
          appSettingsProvider.overrideWith((ref) async => baseline),
          audioDevicesProvider.overrideWith((ref) async => _audioDevices),
          samplerBanksProvider.overrideWith((ref) async => const []),
          controllerTransportProvider.overrideWith(
            (ref) async => _FakeControllerTransport(),
          ),
          mixxxDatabasePathProvider.overrideWith(
            (ref) async => '/tmp/mixxxdb.sqlite',
          ),
          rekordboxDatabasePathProvider.overrideWith(
            (ref) async => '/tmp/master.db',
          ),
          libraryTransportProvider.overrideWith(
            (ref) async => _StorageLibraryTransport(),
          ),
          historySessionsProvider.overrideWith((ref) async => const []),
          historyCanResumeProvider.overrideWith((ref) async => false),
          collectionsProvider.overrideWith((ref) async => const []),
        ]
      : [
          appSettingsProvider.overrideWith((ref) async => baseline),
          audioDevicesProvider.overrideWith((ref) async => const []),
          samplerBanksProvider.overrideWith((ref) async => const []),
          controllerTransportProvider.overrideWith((ref) async => null),
          mixxxDatabasePathProvider.overrideWith((ref) async => null),
          rekordboxDatabasePathProvider.overrideWith((ref) async => null),
          historySessionsProvider.overrideWith((ref) async => const []),
          historyCanResumeProvider.overrideWith((ref) async => false),
          collectionsProvider.overrideWith((ref) async => const []),
        ];
  await tester.pumpWidget(
    ProviderScope(
      key: ValueKey(
        '${section.name}-${size.width}-$textScale-$locale-$rich-'
        '$openInitialSectionOnNarrow',
      ),
      overrides: overrides,
      child: mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        locale: locale,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: SettingsPage(
              initialSection: section,
              openInitialSectionOnNarrow: openInitialSectionOnNarrow,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool _isInteractiveWidget(Widget widget) {
  if (widget is MTappable) {
    return widget.onPress != null;
  }
  if (widget is MixarSwitch) {
    return widget.enabled && widget.onChanged != null;
  }
  if (widget is MixarCheckbox) {
    return widget.enabled && widget.onChanged != null;
  }
  if (widget is GestureDetector) {
    return widget.onTap != null ||
        widget.onTapDown != null ||
        widget.onDoubleTap != null ||
        widget.onPanUpdate != null ||
        widget.onHorizontalDragUpdate != null;
  }
  if (widget is Listener) {
    return widget.onPointerDown != null;
  }
  return false;
}

void _expectSectionRowsInteractive(
  WidgetTester tester,
  SettingsSection section,
) {
  final rowElements = find.byType(SettingsRow).evaluate().toList();
  expect(rowElements, isNotEmpty, reason: '${section.name} has rows');
  for (final element in rowElements) {
    final row = element.widget as SettingsRow;
    if (row.control == null && row.trailing == null) {
      continue;
    }
    final displayOnly =
        row.control is SettingsTextControl ||
        row.trailing is SettingsTextControl ||
        row.control is SettingsControlGroup ||
        row.trailing is SettingsControlGroup;
    if (displayOnly) {
      continue;
    }
    final rowFinder = find.byElementPredicate(
      (entry) => identical(entry, element),
    );
    expect(
      find.descendant(
        of: rowFinder,
        matching: find.byWidgetPredicate(_isInteractiveWidget),
      ),
      findsWidgets,
      reason:
          '${section.name} ${row.entry?.id ?? row.titleOverride} '
          'control is interactive',
    );
  }
}

void main() {
  testWidgets(
    'every settings section fits 390/640/932/1280 at 1.0/1.3 in en and pt',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final failures = <String>[];
      const widths = [
        Size(390, 844),
        Size(640, 700),
        Size(932, 700),
        Size(1280, 900),
      ];
      const scales = [1.0, 1.3];
      const locales = [Locale('en'), Locale('pt', 'BR')];

      for (final locale in locales) {
        for (final size in widths) {
          for (final scale in scales) {
            for (final section in kSettingsSections) {
              await _pumpSection(
                tester,
                section: section,
                size: size,
                textScale: scale,
                locale: locale,
              );
              final error = tester.takeException();
              if (error != null) {
                failures.add(
                  '${locale.languageCode} ${size.width}x${size.height} '
                  'x$scale ${section.name}: $error',
                );
              }
            }
          }
        }
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    'every section renders its catalog rows and controls in rich states',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final draft = _richDraft();
      final available = availableSettingsEntryIds(draft);
      final states = [
        (const Size(1280, 900), const Locale('en'), 1.0),
        (const Size(390, 844), const Locale('pt', 'BR'), 1.3),
      ];

      for (final (size, locale, scale) in states) {
        final l10n = lookupAppLocalizations(locale);
        for (final section in kSettingsSections) {
          await _pumpSection(
            tester,
            section: section,
            size: size,
            textScale: scale,
            locale: locale,
            rich: true,
          );
          final where =
              '${section.name} at ${size.width}x${size.height} x$scale $locale';
          final error = tester.takeException();
          expect(error, isNull, reason: where);

          for (final entry in settingsSectionEntries(section)) {
            if (!available.contains(entry.id)) {
              continue;
            }
            expect(
              find.text(entry.nameOf(l10n)),
              findsWidgets,
              reason: '${entry.id} renders in $where',
            );
          }
          _expectSectionRowsInteractive(tester, section);

          switch (section) {
            case SettingsSection.audio:
              expect(
                find.text(l10n.settingsAudioPreviewBusTitle),
                findsOneWidget,
              );
            case SettingsSection.library:
              expect(
                find.text(l10n.settingsLibraryStemOverlap),
                findsOneWidget,
              );
            case SettingsSection.layout:
              expect(
                find.text(l10n.settingsLayoutShowCrossfader),
                findsOneWidget,
              );
              expect(
                find.text(l10n.settingsLayoutLibraryDrawerPosition),
                findsOneWidget,
              );
            case SettingsSection.controllers:
              expect(find.byType(ControllerMappingRow), findsOneWidget);
              expect(find.text(_mappingName), findsWidgets);
              expect(find.text(_portName), findsOneWidget);
              expect(find.byType(SettingsJoinedToggles), findsOneWidget);
              expect(
                find.descendant(
                  of: find.byType(ControllerMappingRow),
                  matching: find.byWidgetPredicate(
                    (w) => w is MTappable && w.onPress != null,
                  ),
                ),
                findsWidgets,
              );
            case SettingsSection.integrations:
              expect(find.text(l10n.curvesImport), findsOneWidget);
              expect(
                tester
                    .widget<AppButton>(
                      find.widgetWithText(AppButton, l10n.curvesImport),
                    )
                    .onPress,
                isNotNull,
              );
            case SettingsSection.storage:
              expect(find.text(l10n.settingsStorageStemCache), findsOneWidget);
              final sync = find.widgetWithText(AppButton, l10n.commonSync);
              expect(sync, findsOneWidget);
              expect(tester.widget<AppButton>(sync).onPress, isNotNull);
            case SettingsSection.ui ||
                SettingsSection.curves ||
                SettingsSection.mixer ||
                SettingsSection.waveform ||
                SettingsSection.deck ||
                SettingsSection.analysis ||
                SettingsSection.session ||
                SettingsSection.privacy:
              break;
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets('narrow list and search render rich menu and results at 390', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const size = Size(390, 844);
    const locale = Locale('pt', 'BR');
    final l10n = lookupAppLocalizations(locale);
    await _pumpSection(
      tester,
      section: SettingsSection.ui,
      size: size,
      textScale: 1.3,
      locale: locale,
      rich: true,
      openInitialSectionOnNarrow: false,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);
    expect(
      find.byType(SettingsMenuRow),
      findsNWidgets(kSettingsSections.length),
    );
    for (final section in kSettingsSections) {
      expect(find.text(section.label(l10n)), findsOneWidget);
    }

    await tester.enterText(find.byType(MixarInput), 'audio');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SettingsNarrowMenu), findsNothing);
    await tester.enterText(find.byType(MixarInput), '');
    await tester.pumpAndSettle();
    expect(find.byType(SettingsNarrowMenu), findsOneWidget);
    await tester.tap(find.byType(SettingsMenuRow).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SettingsUiPanel), findsOneWidget);
  });

  testWidgets('row switches announce their setting names to screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final l10n = lookupAppLocalizations(const Locale('en'));
    final cases = [
      (SettingsSection.ui, l10n.settingsShowTooltips),
      (SettingsSection.mixer, l10n.settingsMixerCrossfaderInvert),
      (SettingsSection.library, l10n.settingsLibraryDimPlayedTracks),
      (SettingsSection.deck, l10n.settingsDeckDefaultKeyLock),
    ];
    for (final (section, label) in cases) {
      await _pumpSection(
        tester,
        section: section,
        size: const Size(1280, 900),
        textScale: 1,
        locale: const Locale('en'),
        rich: true,
      );
      // MixarSwitch carries the semantics label; ShadSwitch is its inner
      // control, so match only the labelled MixarSwitch.
      final labelled = find.byWidgetPredicate(
        (widget) => widget is MixarSwitch && widget.semanticsLabel == label,
      );
      expect(labelled, findsOneWidget, reason: '$section $label');
      final semantics = tester.getSemantics(labelled);
      expect(semantics.label, contains(label));
      expect(semantics.hasFlag(SemanticsFlag.hasToggledState), isTrue);
    }
    handle.dispose();
  }, semanticsEnabled: false);
}
