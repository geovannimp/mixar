import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/ui_language.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  test('localeFromUiLanguage maps preference to MaterialApp.locale', () {
    expect(localeFromUiLanguage(UiLanguageSetting.system), isNull);
    expect(localeFromUiLanguage(UiLanguageSetting.en), const Locale('en'));
    expect(
      localeFromUiLanguage(UiLanguageSetting.ptBr),
      const Locale('pt', 'BR'),
    );
  });

  testWidgets(
    'settings search copy localizes under pt_BR and differs from en',
    (tester) async {
      await tester.pumpWidget(
        mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          locale: const Locale('pt', 'BR'),
          home: Builder(
            builder: (context) {
              final l10n = AppLocalizations.of(context)!;
              return Column(
                children: [
                  Text(l10n.settingsSearchPlaceholder),
                  Text(l10n.settingsSearchResultsCount(1)),
                  Text(l10n.settingsSearchResultsCount(2)),
                  Text(l10n.settingsSearchResultsSummary(2, 'tema')),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pesquisar configurações'), findsOneWidget);
      expect(find.text('1 resultado'), findsOneWidget);
      expect(find.text('2 resultados'), findsOneWidget);
      expect(find.text('De 2 seções, para “tema”'), findsOneWidget);
      expect(find.text('Search settings'), findsNothing);

      await tester.pumpWidget(
        mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Builder(
            builder: (context) =>
                Text(AppLocalizations.of(context)!.settingsSearchPlaceholder),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Search settings'), findsOneWidget);
      expect(find.text('Pesquisar configurações'), findsNothing);
    },
  );

  test('settings unsaved bar and back labels localize', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final pt = lookupAppLocalizations(const Locale('pt', 'BR'));
    expect(en.settingsUnsavedChangesCount(1), '1 unsaved change');
    expect(en.settingsUnsavedChangesCount(3), '3 unsaved changes');
    expect(en.settingsSaveAndRestart, 'Save and restart');
    expect(
      en.settingsSavingRestartsEngine,
      'Saving restarts the audio engine.',
    );
    expect(en.settingsBackToBoothLabel, 'Booth');
    expect(en.settingsBackToBoothSemantics, 'Back to Booth');
    expect(pt.settingsUnsavedChangesCount(1), '1 alteração não salva');
    expect(pt.settingsUnsavedChangesCount(3), '3 alterações não salvas');
    expect(pt.settingsSaveAndRestart, 'Salvar e reiniciar');
    expect(pt.settingsBackToSettingsLabel, 'Configurações');
    expect(pt.settingsBackToSettingsSemantics, 'Voltar para Configurações');
    expect(pt.settingsBackToBoothSemantics, 'Voltar para o Booth');
  });

  testWidgets('SettingsSidebar chrome follows pt_BR locale', (tester) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: theme,
        locale: const Locale('pt', 'BR'),
        home: Scaffold(
          body: SettingsSidebar(
            active: SettingsSection.ui,
            searchResults: null,
            onSelect: (_) {},
            collapsed: false,
            onToggle: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('pt', 'BR'));
    for (final section in kSettingsSections) {
      expect(find.text(section.label(l10n)), findsOneWidget);
    }
    for (final group in SettingsSectionGroup.values) {
      expect(find.text(group.label(l10n)), findsOneWidget);
    }
    expect(find.text(l10n.settingsCollapseMenu), findsNothing);
    expect(find.bySemanticsLabel(l10n.settingsExpandMenu), findsNothing);
    expect(find.text('UI'), findsNothing);
    expect(l10n.settingsCollapseMenu, 'Recolher menu');
    expect(l10n.settingsExpandMenu, 'Expandir menu');
    expect(l10n.settingsMenuGroupGeneral, 'Geral');
    expect(l10n.settingsMenuGroupPlaying, 'Tocando');
    expect(l10n.settingsMenuGroupSoundDevices, 'Som e dispositivos');
    expect(l10n.settingsMenuGroupMusic, 'Música');
  });
}
