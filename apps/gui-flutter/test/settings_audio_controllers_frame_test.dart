import 'dart:async';

import 'package:flutter/rendering.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/controller_mapping_row.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_bus_route_fields.dart';
import 'package:gui_flutter/widgets/settings/settings_controllers_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_glow_flash.dart';
import 'package:gui_flutter/widgets/settings/settings_numeric_stepper.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/settings/settings_slider.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'support/mixar_material_app.dart';

class _AttachedIds extends AttachedMappingIds {
  new(this.ids);

  final Set<String> ids;

  @override
  Set<String> build() => ids;
}

ControllerMappingInfo _mapping({
  required String id,
  required String deviceId,
  required String vendor,
  required String product,
  String? version,
  bool updateAvailable = false,
  ControllerAudioHints? audio,
}) => ControllerMappingInfo(
  id: id,
  deviceId: deviceId,
  vendorName: vendor,
  productName: product,
  version: version,
  updateAvailable: updateAvailable,
  midiNameContains: const ['DDJ-400'],
  audio: audio,
  attached: false,
);

void main() {
  const ddj = BusRouteSettings(
    deviceId: 'cpal:ddj',
    leftChannel: 1,
    rightChannel: 2,
    mode: BusChannelMode.stereo,
  );

  AppSettings overriddenDraft() => copyAppSettings(
    defaultAppSettings(),
    previewEnabled: true,
    controllerAudioOverride: const ControllerAudioOverride(
      mappingId: 'ddj-400',
      controllerLabel: 'DDJ-400',
      outputDeviceId: 'cpal:ddj',
      masterOverridden: true,
      masterBus: ddj,
      previewOverridden: true,
      previewBus: BusRouteSettings(
        deviceId: 'cpal:ddj',
        leftChannel: 3,
        rightChannel: 4,
        mode: BusChannelMode.stereo,
      ),
    ),
  );

  Future<GlobalKey> pumpAudioPanel(
    WidgetTester tester, {
    required AppSettings draft,
    List<OutputDevice> devices = const [],
    Future<List<OutputDevice>>? devicesFuture,
    bool highlightPreviewBus = false,
  }) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            (_) async =>
                copyAppSettings(draft, selectStyle: SelectStyleSetting.desktop),
          ),
          audioDevicesProvider.overrideWith(
            (_) => devicesFuture ?? Future.value(devices),
          ),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 808,
                child: SettingsAudioPanel(
                  draft: draft,
                  previewBusCardKey: key,
                  highlightPreviewBus: highlightPreviewBus,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return key;
  }

  testWidgets(
    'Audio frame has engine, master and preview panels with spec rows',
    (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      await pumpAudioPanel(tester, draft: overriddenDraft());

      final panels = find.byType(SettingsPanel);
      expect(panels, findsNWidgets(2));
      expect(find.byType(SettingsGlowFlash), findsOneWidget);

      // Engine panel: Resampler quality + Buffer size slider.
      expect(find.text(l10n.settingsAudioResamplerQuality), findsOneWidget);
      expect(find.text(l10n.settingsAudioBufferSize), findsOneWidget);
      final slider = tester.widget<SettingsSlider>(find.byType(SettingsSlider));
      expect(slider.readout, '${defaultAppSettings().bufferSize}');
      expect(slider.divisions, (2048 - 64) ~/ 64);

      // Master bus topic: shortened description and badge at the right.
      final masterPanel = find.ancestor(
        of: find.text(l10n.settingsAudioMasterBus),
        matching: find.byType(SettingsPanel),
      );
      expect(
        find.descendant(
          of: masterPanel,
          matching: find.text(l10n.settingsAudioMasterBusDescription),
        ),
        findsOneWidget,
      );
      final masterBadge = find.descendant(
        of: masterPanel,
        matching: find.text('Overridden by DDJ-400 mapping'),
      );
      expect(masterBadge, findsOneWidget);
      final masterPanelRect = tester.getRect(masterPanel);
      expect(
        tester.getRect(masterBadge).right,
        lessThanOrEqualTo(masterPanelRect.right - kSettingsRowSideInset + 0.5),
      );
      final masterTopicRow = find.ancestor(
        of: find.text(l10n.settingsAudioMasterBus),
        matching: find.byType(SettingsRow),
      );
      expect(tester.getRect(masterTopicRow).height, greaterThanOrEqualTo(64));

      // Master bus option rows.
      final busFields = find.descendant(
        of: masterPanel,
        matching: find.byType(SettingsBusRouteFields),
      );
      expect(busFields, findsOneWidget);
      for (final label in [
        l10n.settingsAudioDevice,
        l10n.settingsAudioSampleRate,
        l10n.settingsAudioChannelMode,
        l10n.settingsAudioChannels,
      ]) {
        final row = find.descendant(
          of: busFields,
          matching: find.widgetWithText(SettingsRow, label),
        );
        expect(row, findsOneWidget, reason: label);
        expect(
          tester.getRect(row).height,
          greaterThanOrEqualTo(52),
          reason: label,
        );
      }
      final deviceSelects = find.descendant(
        of: busFields,
        matching: find.byWidgetPredicate(
          (widget) => widget is SettingsSelect && widget.width == 300,
        ),
      );
      expect(deviceSelects, findsNWidgets(3));
      expect(tester.getSize(deviceSelects.first).height, 36);

      // Channels holds two steppers: Left disabled in mono, Right not.
      expect(
        find.descendant(
          of: busFields,
          matching: find.byType(SettingsNumericStepper),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: busFields, matching: find.text('Left')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: busFields, matching: find.text('Right')),
        findsOneWidget,
      );

      // Preview bus: badge goes before the switch, options follow.
      final previewPanel = find.byType(SettingsGlowFlash);
      expect(
        find.descendant(
          of: previewPanel,
          matching: find.text(l10n.settingsAudioPreviewBusDescription),
        ),
        findsOneWidget,
      );
      final previewRow = find.ancestor(
        of: find.text(l10n.settingsAudioPreviewBusTitle),
        matching: find.byType(SettingsRow),
      );
      final previewBadge = find.descendant(
        of: previewRow,
        matching: find.text('Overridden by DDJ-400 mapping'),
      );
      final previewSwitch = find.descendant(
        of: previewRow,
        matching: find.byType(ShadSwitch),
      );
      expect(previewBadge, findsOneWidget);
      expect(previewSwitch, findsOneWidget);
      expect(
        tester.getRect(previewBadge).center.dx,
        lessThan(tester.getRect(previewSwitch).center.dx),
      );
      expect(
        find.descendant(
          of: previewPanel,
          matching: find.byType(SettingsBusRouteFields),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: previewPanel, matching: find.text('Left')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: previewPanel, matching: find.text('Right')),
        findsOneWidget,
      );

      // Deep-link glow targets the Preview bus panel.
      final glow = tester.widget<SettingsGlowFlash>(
        find.byType(SettingsGlowFlash),
      );
      expect(glow.child, isA<SettingsCollapsiblePanel>());
    },
    semanticsEnabled: false,
  );

  testWidgets('Preview bus hides options until its switch is enabled', (
    tester,
  ) async {
    await pumpAudioPanel(
      tester,
      draft: copyAppSettings(defaultAppSettings(), previewEnabled: false),
    );
    final previewPanel = find.byType(SettingsGlowFlash);
    expect(
      find.descendant(
        of: previewPanel,
        matching: find.byType(SettingsBusRouteFields),
      ),
      findsNothing,
    );
  }, semanticsEnabled: false);

  testWidgets('Right channel stepper is disabled in mono', (tester) async {
    await pumpAudioPanel(
      tester,
      draft: copyAppSettings(
        defaultAppSettings(),
        masterBus: const BusRouteSettings(
          deviceId: defaultAudioDeviceId,
          leftChannel: 1,
          rightChannel: 1,
          mode: BusChannelMode.mono,
        ),
      ),
    );
    final steppers = tester
        .widgetList<SettingsNumericStepper>(find.byType(SettingsNumericStepper))
        .toList();
    expect(steppers, hasLength(2));
    expect(steppers[0].enabled, isTrue);
    expect(steppers[1].enabled, isFalse);
  }, semanticsEnabled: false);

  testWidgets('Audio loading texts stay while devices load', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final gate = Completer<List<OutputDevice>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            (_) async => copyAppSettings(
              defaultAppSettings(),
              previewEnabled: false,
              selectStyle: SelectStyleSetting.desktop,
            ),
          ),
          audioDevicesProvider.overrideWith((_) => gate.future),
        ],
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 808,
                child: SettingsAudioPanel(
                  draft: copyAppSettings(
                    defaultAppSettings(),
                    previewEnabled: false,
                  ),
                  previewBusCardKey: GlobalKey(),
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text(l10n.settingsAudioSampleRateLoading), findsOneWidget);
    expect(find.text(l10n.settingsAudioLoadingDevices), findsOneWidget);
    gate.complete(const []);
    await tester.pumpAndSettle();
  }, semanticsEnabled: false);

  Future<void> pumpControllers(
    WidgetTester tester, {
    required List<ControllerMappingInfo> mappings,
    required List<ControllerDeviceInfo> devices,
    double width = 808,
    Set<String> attachedIds = const {'ddj-400'},
    MixarThemeData? theme,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(
            (_) async => copyAppSettings(
              defaultAppSettings(),
              selectStyle: SelectStyleSetting.desktop,
            ),
          ),
          controllerTransportProvider.overrideWith((_) async => null),
          controllerMappingsProvider.overrideWith((_) async => mappings),
          controllerDevicesProvider.overrideWith((_) async => devices),
          attachedMappingIdsProvider.overrideWith(
            () => _AttachedIds(attachedIds),
          ),
        ],
        child: mixarTestMaterialApp(
          theme: theme ?? MixarThemeData.dark(),
          locale: locale,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: SettingsControllersPanel(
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

  testWidgets('Controllers frame shows mappings, toggles, menu and MIDI rows', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final mappings = [
      _mapping(
        id: 'ddj-400',
        deviceId: 'pioneer.ddj-400',
        vendor: 'Pioneer',
        product: 'DDJ-400',
        version: '1.2.0',
        audio: const ControllerAudioHints(
          outputNameContains: ['DDJ-400'],
          masterChannels: ControllerChannelPair(left: 1, right: 2),
        ),
      ),
      _mapping(
        id: 'hercules',
        deviceId: 'hercules.djcontrol',
        vendor: 'Hercules',
        product: 'DJControl',
        version: '1.0.0',
        updateAvailable: true,
      ),
    ];
    const devices = [
      ControllerDeviceInfo(
        portName: 'DDJ-400 MIDI 1',
        direction: ControllerDeviceDirection.input,
        matchedMappingId: 'ddj-400',
      ),
      ControllerDeviceInfo(
        portName: 'Virtual Out',
        direction: ControllerDeviceDirection.output,
      ),
    ];
    await pumpControllers(tester, mappings: mappings, devices: devices);

    expect(find.text(l10n.settingsControllersMappingsTitle), findsOneWidget);
    expect(find.widgetWithText(AppButton, 'Update all'), findsOneWidget);
    expect(find.text(l10n.settingsControllersMidiPortsTitle), findsOneWidget);

    // First mapping: 68 row, status, Attach/Trust/Audio toggles in order, no
    // Update button, and the more-actions menu.
    final ddjRow = find.ancestor(
      of: find.text('Pioneer DDJ-400').first,
      matching: find.byType(ControllerMappingRow),
    );
    expect(ddjRow, findsOneWidget);
    expect(tester.getRect(ddjRow).height, 68);
    expect(
      find.descendant(
        of: ddjRow,
        matching: find.text('Version 1.2.0 · Attached'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: ddjRow,
        matching: find.widgetWithText(AppButton, l10n.commonUpdate),
      ),
      findsNothing,
    );
    final attach = tester.getRect(
      find.descendant(of: ddjRow, matching: find.text('Attach')),
    );
    final trust = tester.getRect(
      find.descendant(of: ddjRow, matching: find.text('Trust')),
    );
    final audio = tester.getRect(
      find.descendant(of: ddjRow, matching: find.text('Audio')),
    );
    expect(attach.left, lessThan(trust.left));
    expect(trust.left, lessThan(audio.left));

    // Second mapping: update available shows Update, no Audio toggle.
    final herculesRow = find.ancestor(
      of: find.text('Hercules DJControl'),
      matching: find.byType(ControllerMappingRow),
    );
    expect(herculesRow, findsOneWidget);
    expect(
      find.descendant(of: herculesRow, matching: find.text('Audio')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: herculesRow,
        matching: find.text('Version 1.0.0 · Update available'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: herculesRow,
        matching: find.widgetWithText(AppButton, l10n.commonUpdate),
      ),
      findsOneWidget,
    );
    final herculesAttach = tester.getRect(
      find.descendant(of: herculesRow, matching: find.text('Attach')),
    );
    final herculesTrust = tester.getRect(
      find.descendant(of: herculesRow, matching: find.text('Trust')),
    );
    expect(herculesAttach.left, lessThan(herculesTrust.left));

    // The more-actions menu always has the IDs and Restore shipped version.
    final moreActions = find.descendant(
      of: herculesRow,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is AppButton &&
            widget.semanticsLabel == l10n.settingsControllersMoreActions,
      ),
    );
    expect(moreActions, findsOneWidget);
    await tester.tap(moreActions);
    await tester.pumpAndSettle();
    expect(find.text('Mapping ID: hercules'), findsOneWidget);
    expect(find.text('Device ID: hercules.djcontrol'), findsOneWidget);
    expect(find.text(l10n.settingsControllersRestoreShipped), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // MIDI ports: 52 rows, 44x24 badges, resolved mapping or No mapping.
    final midiRow = find.ancestor(
      of: find.text('DDJ-400 MIDI 1'),
      matching: find.byType(SettingsRow),
    );
    expect(tester.getRect(midiRow).height, 52);
    expect(
      find.descendant(of: midiRow, matching: find.text('IN')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: midiRow, matching: find.text('Pioneer DDJ-400')),
      findsOneWidget,
    );
    expect(
      tester.getSize(
        find
            .ancestor(of: find.text('IN'), matching: find.byType(DecoratedBox))
            .first,
      ),
      const Size(44, 24),
    );

    final noMappingRow = find.ancestor(
      of: find.text('Virtual Out'),
      matching: find.byType(SettingsRow),
    );
    expect(tester.getRect(noMappingRow).height, 52);
    expect(
      find.descendant(of: noMappingRow, matching: find.text('OUT')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: noMappingRow,
        matching: find.text(l10n.settingsControllersNoMapping),
      ),
      findsOneWidget,
    );
  }, semanticsEnabled: false);

  testWidgets(
    'Controller mapping toggles drop below the name under the outer 560 breakpoint',
    (tester) async {
      final mapping = _mapping(
        id: 'ddj-400',
        deviceId: 'pioneer.ddj-400',
        vendor: 'Pioneer',
        product: 'DDJ-400',
        version: '1.2.0',
      );
      // SettingsSectionBody adds 16px side margins under 640, so a 592 window
      // gives the row its 560 outer width.
      await pumpControllers(
        tester,
        width: 592,
        mappings: [mapping],
        devices: const [],
      );
      final row = find.byType(ControllerMappingRow);
      expect(tester.getRect(row).height, 68);
      final name = tester.getRect(find.text('Pioneer DDJ-400'));
      final attach = tester.getRect(
        find.descendant(of: row, matching: find.text('Attach')),
      );
      expect(attach.top, lessThan(name.bottom));

      await pumpControllers(
        tester,
        width: 591,
        mappings: [mapping],
        devices: const [],
      );
      final narrowRow = find.byType(ControllerMappingRow);
      expect(tester.getRect(narrowRow).height, greaterThan(68));
      final narrowName = tester.getRect(find.text('Pioneer DDJ-400'));
      final narrowAttach = tester.getRect(
        find.descendant(of: narrowRow, matching: find.text('Attach')),
      );
      expect(narrowAttach.top, greaterThan(narrowName.bottom));
    },
    semanticsEnabled: false,
  );

  testWidgets('long MIDI mapping names stay inside the row at 390 and 560', (
    tester,
  ) async {
    const mappingId =
        'pioneer-ddj-400-rekordbox-mapping-with-an-extremely-long-id';
    const portName =
        'Pioneer DJ DDJ-400 Rekordbox Audio MIDI Interface With A Very Long Port Name 14:0';
    const productName =
        'DDJ-400 Rekordbox Audio MIDI Controller With An Extremely Long Product Name';
    final mapping = _mapping(
      id: mappingId,
      deviceId: 'pioneer.ddj-400.rekordbox.audio.midi.long.device.id',
      vendor: 'Pioneer DJ',
      product: productName,
      version: '1.2.3',
    );
    const devices = [
      ControllerDeviceInfo(
        portName: portName,
        direction: ControllerDeviceDirection.input,
        matchedMappingId: mappingId,
      ),
    ];
    for (final width in const [390.0, 560.0]) {
      await pumpControllers(
        tester,
        width: width,
        mappings: [mapping],
        devices: devices,
        attachedIds: const {},
        locale: const Locale('pt', 'BR'),
      );
      expect(tester.takeException(), isNull, reason: 'width $width');
      final row = find.ancestor(
        of: find.text(portName),
        matching: find.byType(SettingsRow),
      );
      expect(row, findsOneWidget, reason: 'width $width');
      final label = find.descendant(
        of: row,
        matching: find.text('Pioneer DJ $productName'),
      );
      expect(label, findsOneWidget, reason: 'width $width');
      final rowRect = tester.getRect(row);
      final labelRect = tester.getRect(label);
      expect(
        labelRect.right,
        lessThanOrEqualTo(rowRect.right - 16 + 0.5),
        reason: 'width $width',
      );
      if (width < 560) {
        final port = tester.getRect(find.text(portName));
        expect(
          labelRect.top,
          greaterThan(port.bottom),
          reason: 'label wraps below the port name at $width',
        );
      }
      expect(
        tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
        isTrue,
        reason: 'long resolved label ellipsizes at $width',
      );
    }
  }, semanticsEnabled: false);
}
