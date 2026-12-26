import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_bus_route_fields.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

AppSettings _overridden() {
  final base = defaultAppSettings();
  const ddj = BusRouteSettings(
    deviceId: 'cpal:ddj',
    leftChannel: 1,
    rightChannel: 2,
    mode: BusChannelMode.stereo,
  );
  return copyAppSettings(
    base,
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
}

void main() {
  testWidgets('marks buses overridden by a controller mapping', (tester) async {
    final saved = _overridden();
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith((ref) async => saved),
        audioDevicesProvider.overrideWith(
          (ref) async => const <OutputDevice>[],
        ),
      ],
    );
    addTearDown(container.dispose);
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

    expect(find.text('Overridden by DDJ-400 mapping'), findsNWidgets(2));
    var fields = tester
        .widgetList<SettingsBusRouteFields>(find.byType(SettingsBusRouteFields))
        .toList();
    expect(fields, hasLength(2));
    expect(fields[0].route.deviceId, 'cpal:ddj');
    expect(fields[1].route.deviceId, 'cpal:ddj');

    // Editing master makes it the saved route and drops only that badge.
    fields[0].onChanged(
      const BusRouteSettings(
        deviceId: 'default',
        leftChannel: 1,
        rightChannel: 2,
        mode: BusChannelMode.stereo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Overridden by DDJ-400 mapping'), findsOneWidget);
    fields = tester
        .widgetList<SettingsBusRouteFields>(find.byType(SettingsBusRouteFields))
        .toList();
    expect(fields[0].route.deviceId, 'default');
    expect(fields[1].route.deviceId, 'cpal:ddj');

    // Editing preview clears the remaining override.
    fields[1].onChanged(
      const BusRouteSettings(
        deviceId: 'default',
        leftChannel: 3,
        rightChannel: 4,
        mode: BusChannelMode.stereo,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Overridden by DDJ-400 mapping'), findsNothing);
    final panel = tester.widget<SettingsAudioPanel>(
      find.byType(SettingsAudioPanel),
    );
    expect(panel.draft.controllerAudioOverride, isNull);
    expect(panel.draft.masterBus.deviceId, 'default');
  });

  testWidgets(
    'override badges wrap full width at 390 pt_BR while preview switch stays right',
    (tester) async {
      const locale = Locale('pt', 'BR');
      final l10n = lookupAppLocalizations(locale);
      final theme = MixarThemeData.dark();
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioDevicesProvider.overrideWith(
              (_) async => const <OutputDevice>[],
            ),
          ],
          child: mixarTestMaterialApp(
            theme: theme,
            locale: locale,
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 390,
                  child: SettingsAudioPanel(
                    draft: _overridden(),
                    previewBusCardKey: key,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final badgeText = l10n.settingsAudioControllerOverride('DDJ-400');
      Finder badgeBox(Finder row, String text) => find
          .ancestor(
            of: find.descendant(of: row, matching: find.text(text)),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color ==
                      theme.colors.accentTint &&
                  (widget.decoration as BoxDecoration).border != null,
            ),
          )
          .first;

      // Preview bus: badge below the title/description, switch still on the
      // right of the title line.
      final previewRow = find.ancestor(
        of: find.text(l10n.settingsAudioPreviewBusTitle),
        matching: find.byType(SettingsRow),
      );
      final previewRect = tester.getRect(previewRow);
      final previewTitle = tester.getRect(
        find.text(l10n.settingsAudioPreviewBusTitle),
      );
      final previewSwitch = tester.getRect(
        find.descendant(
          of: previewRow,
          matching: find.byType(SettingsHeaderSwitch),
        ),
      );
      final previewBadge = tester.getRect(
        find.descendant(of: previewRow, matching: find.text(badgeText)),
      );
      expect(previewBadge.left, greaterThanOrEqualTo(previewRect.left + 16));
      expect(previewBadge.right, lessThanOrEqualTo(previewRect.right - 16));
      expect(
        tester.getRect(badgeBox(previewRow, badgeText)).width,
        closeTo(previewRect.width - 2 * kSettingsRowSideInset, 0.5),
      );
      expect(previewTitle.right, lessThanOrEqualTo(previewSwitch.left));
      expect(
        previewSwitch.right,
        lessThanOrEqualTo(previewRect.right - kSettingsRowSideInset + 0.5),
      );
      expect(previewBadge.top, greaterThan(previewTitle.bottom));

      // Master bus: badge also wraps full width below its title.
      final masterRow = find.ancestor(
        of: find.text(l10n.settingsAudioMasterBus),
        matching: find.byType(SettingsRow),
      );
      final masterRect = tester.getRect(masterRow);
      final masterTitle = tester.getRect(
        find.text(l10n.settingsAudioMasterBus),
      );
      final masterBadge = tester.getRect(
        find.descendant(of: masterRow, matching: find.text(badgeText)),
      );
      expect(
        tester.getRect(badgeBox(masterRow, badgeText)).width,
        closeTo(masterRect.width - 2 * kSettingsRowSideInset, 0.5),
      );
      expect(masterBadge.top, greaterThan(masterTitle.bottom));
    },
    semanticsEnabled: false,
  );
}
