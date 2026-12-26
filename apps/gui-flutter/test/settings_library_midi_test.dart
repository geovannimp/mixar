import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_controllers_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  testWidgets('library settings shows the key options', (tester) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsLibraryPanel(
                draft: defaultAppSettings(),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    // Analysis quality moved to Settings → Analysis.
    expect(find.text('Analysis quality'), findsNothing);
    expect(find.text('Musical key'), findsOneWidget);
    expect(find.text('Key display mode'), findsOneWidget);
    expect(find.text('Key color mode'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('library settings swaps the stem model', (tester) async {
    final theme = MixarThemeData.dark();
    AppSettings? changed;
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsLibraryPanel(
                draft: defaultAppSettings(),
                onChanged: (value) => changed = value,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Stem model'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('HTDemucs'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('HTDemucs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SCNet (int8)').last);
    await tester.pumpAndSettle();
    expect(changed?.stemsModel, 'scnet_int8_v1');
  }, semanticsEnabled: false);

  testWidgets('controllers settings lists MIDI ports', (tester) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          controllerTransportProvider.overrideWith((ref) async => null),
          controllerDevicesProvider.overrideWith((ref) async => const []),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SettingsControllersPanel(
              draft: defaultAppSettings(),
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('MIDI ports'), findsOneWidget);
    expect(find.text('No MIDI ports detected.'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('controllers settings lists populated MIDI ports', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          controllerTransportProvider.overrideWith((ref) async => null),
          controllerDevicesProvider.overrideWith(
            (ref) async => const [
              ControllerDeviceInfo(
                portName: 'DDJ-400',
                direction: ControllerDeviceDirection.input,
                matchedMappingId: 'pioneer-ddj-400',
              ),
              ControllerDeviceInfo(
                portName: 'Virtual Out',
                direction: ControllerDeviceDirection.output,
              ),
            ],
          ),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SettingsControllersPanel(
              draft: defaultAppSettings(),
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('IN'), findsOneWidget);
    expect(find.text('OUT'), findsOneWidget);
    expect(find.text('DDJ-400'), findsOneWidget);
    expect(find.text('pioneer-ddj-400'), findsOneWidget);
    expect(find.text('Virtual Out'), findsOneWidget);
    expect(find.text('No mapping'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('controllers trust toggle updates draft trusted ids', (
    tester,
  ) async {
    const mapping = ControllerMappingInfo(
      id: 'ddj-400',
      deviceId: 'pioneer.ddj-400',
      vendorName: 'Pioneer',
      productName: 'DDJ-400',
      updateAvailable: false,
      midiNameContains: ['DDJ-400'],
      attached: false,
    );
    AppSettings? changed;
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          controllerTransportProvider.overrideWith((ref) async => null),
          controllerMappingsProvider.overrideWith((ref) async => [mapping]),
          controllerDevicesProvider.overrideWith((ref) async => const []),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SettingsControllersPanel(
              draft: defaultAppSettings(),
              onChanged: (next) => changed = next,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Negative path: no stored version and no update → no badge and no chip.
    expect(find.text('Update available'), findsNothing);
    expect(find.text('v1.0.0'), findsNothing);
    await tester.tap(find.text('Trust'));
    await tester.pumpAndSettle();
    expect(changed?.trustedControllerDeviceIds, ['pioneer.ddj-400']);
  }, semanticsEnabled: false);

  testWidgets('controllers audio toggle updates draft always-switch ids', (
    tester,
  ) async {
    const mapping = ControllerMappingInfo(
      id: 'ddj-400',
      deviceId: 'pioneer.ddj-400',
      vendorName: 'Pioneer',
      productName: 'DDJ-400',
      updateAvailable: false,
      midiNameContains: ['DDJ-400'],
      audio: ControllerAudioHints(
        outputNameContains: ['DDJ-400'],
        masterChannels: ControllerChannelPair(left: 1, right: 2),
      ),
      attached: false,
    );
    AppSettings? changed;
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          controllerTransportProvider.overrideWith((ref) async => null),
          controllerMappingsProvider.overrideWith((ref) async => [mapping]),
          controllerDevicesProvider.overrideWith((ref) async => const []),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SettingsControllersPanel(
              draft: defaultAppSettings(),
              onChanged: (next) => changed = next,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Audio'), findsOneWidget);
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(changed?.alwaysSwitchAudioDeviceIds, ['pioneer.ddj-400']);
  }, semanticsEnabled: false);

  testWidgets('controllers mapping row shows version and update badge', (
    tester,
  ) async {
    const mapping = ControllerMappingInfo(
      id: 'ddj-400',
      deviceId: 'pioneer.ddj-400',
      vendorName: 'Pioneer',
      productName: 'DDJ-400',
      version: '1.0.0',
      updateAvailable: true,
      midiNameContains: ['DDJ-400'],
      attached: false,
    );
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          controllerTransportProvider.overrideWith((ref) async => null),
          controllerMappingsProvider.overrideWith((ref) async => [mapping]),
          controllerDevicesProvider.overrideWith((ref) async => const []),
        ],
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SettingsControllersPanel(
              draft: defaultAppSettings(),
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Update available'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);
    expect(find.text('Trust'), findsOneWidget);
    expect(find.text('Audio'), findsNothing);
    expect(find.text('Attach'), findsOneWidget);
    expect(find.textContaining('Version 1.0.0'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('library settings exposes the tag write-back opt-in', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    AppSettings? changed;
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsLibraryPanel(
                draft: defaultAppSettings(),
                onChanged: (next) => changed = next,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('File tags'), findsOneWidget);
    expect(defaultAppSettings().tagWriteBack, isFalse);
    final tagSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('File tags'),
        matching: find.byType(SettingsRow),
      ),
      matching: find.byType(SettingsHeaderSwitch),
    );
    expect(tester.widget<SettingsHeaderSwitch>(tagSwitch).value, isFalse);

    // The switch sits at the right of the File tags row.
    expect(tagSwitch, findsOneWidget);

    await tester.tap(tagSwitch);
    await tester.pumpAndSettle();
    expect(changed?.tagWriteBack, isTrue);

    // The header switch reflects the draft it is given, so the card reads as
    // on when the setting is on.
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsLibraryPanel(
                draft: copyAppSettings(
                  defaultAppSettings(),
                  tagWriteBack: true,
                ),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<SettingsHeaderSwitch>(
            find.descendant(
              of: find.ancestor(
                of: find.text('File tags'),
                matching: find.byType(SettingsRow),
              ),
              matching: find.byType(SettingsHeaderSwitch),
            ),
          )
          .value,
      isTrue,
    );
  }, semanticsEnabled: false);
}
