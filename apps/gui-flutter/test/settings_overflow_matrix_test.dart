import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_catalog.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

Future<void> _pumpSection(
  WidgetTester tester, {
  required SettingsSection section,
  required Size size,
  required double textScale,
  required Locale locale,
}) async {
  await tester.binding.setSurfaceSize(size);
  final baseline = defaultAppSettings();
  await tester.pumpWidget(
    ProviderScope(
      key: ValueKey('${section.name}-${size.width}-$textScale-$locale'),
      overrides: [
        appSettingsProvider.overrideWith((ref) async => baseline),
        audioDevicesProvider.overrideWith((ref) async => const []),
        samplerBanksProvider.overrideWith((ref) async => const []),
        controllerTransportProvider.overrideWith((ref) async => null),
        mixxxDatabasePathProvider.overrideWith((ref) async => null),
        rekordboxDatabasePathProvider.overrideWith((ref) async => null),
        historySessionsProvider.overrideWith((ref) async => const []),
        historyCanResumeProvider.overrideWith((ref) async => false),
        collectionsProvider.overrideWith((ref) async => const []),
      ],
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
              openInitialSectionOnNarrow: true,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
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

  testWidgets('every settings section still exposes interactive controls', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final section in kSettingsSections) {
      await _pumpSection(
        tester,
        section: section,
        size: const Size(1280, 900),
        textScale: 1,
        locale: const Locale('en'),
      );
      expect(tester.takeException(), isNull, reason: section.name);
      expect(
        find.byType(MTappable),
        findsWidgets,
        reason: '${section.name} keeps changeable controls',
      );
    }
  });
}
