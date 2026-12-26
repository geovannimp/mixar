import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_availability.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_heading.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_unsaved_changes_bar.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_switch.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

class _AttachedIds extends AttachedMappingIds {
  new(this.ids);

  final Set<String> ids;

  @override
  Set<String> build() => ids;
}

void main() {
  Future<ProviderContainer> pumpSettings(
    WidgetTester tester, {
    SettingsSection initialSection = SettingsSection.ui,
    TextScaler textScaler = TextScaler.noScaling,
    Locale locale = const Locale('en'),
    Size size = const Size(1280, 900),
    AppSettings? settings,
    List<Override> extraOverrides = const [],
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final draft =
        settings ?? copyAppSettings(defaultAppSettings(), numDecks: 2);
    final container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith((ref) async => draft),
        mixxxDatabasePathProvider.overrideWith((ref) async => null),
        rekordboxDatabasePathProvider.overrideWith((ref) async => null),
        ...extraOverrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          locale: locale,
          home: MediaQuery(
            data: MediaQueryData(textScaler: textScaler),
            child: Scaffold(body: SettingsPage(initialSection: initialSection)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> setQuery(
    WidgetTester tester,
    ProviderContainer container,
    String query,
  ) async {
    container.read(settingsSearchProvider.notifier).setQuery(query);
    await tester.pumpAndSettle();
  }

  Future<void> clearQuery(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    container.read(settingsSearchProvider.notifier).clear();
    await tester.pumpAndSettle();
  }

  Finder inContent(Finder matching) => find.descendant(
    of: find.byKey(kSettingsContentScrollKey),
    matching: matching,
  );

  test('catalog search groups visible rows and counts by preference', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    final sectionMatch = searchSettings('cue', l10n);
    expect(sectionMatch.sections, hasLength(1));
    expect(sectionMatch.sections.single.section, SettingsSection.analysis);
    expect(sectionMatch.count, 3);
    expect(sectionMatch.sections.single.visibleEntryIds, hasLength(3));

    final nameMatch = searchSettings('buffer', l10n);
    expect(nameMatch.count, 1);
    expect(nameMatch.sections.single.section, SettingsSection.audio);
    expect(
      nameMatch.sections.single.visibleEntryIds,
      contains(SettingsIds.audioResampler),
    );
    expect(
      nameMatch.sections.single.visibleEntryIds,
      contains(SettingsIds.audioBufferSize),
    );
    expect(nameMatch.sections.single.matchedEntryIds, {
      SettingsIds.audioBufferSize,
    });

    final topicMatch = searchSettings('headphones', l10n);
    expect(topicMatch.count, 5);
    expect(topicMatch.sections.single.visibleEntryIds, hasLength(5));
    expect(topicMatch.sections.single.matchedEntryIds, hasLength(5));

    final optionMatch = searchSettings('left channel', l10n);
    expect(optionMatch.count, 2);
    expect(
      optionMatch.sections.single.visibleEntryIds,
      contains(SettingsIds.audioPreviewBus),
    );
    expect(
      optionMatch.sections.single.visibleEntryIds,
      contains(SettingsIds.audioPreviewChannels),
    );
    expect(optionMatch.sections.single.matchedEntryIds, {
      SettingsIds.audioChannels,
      SettingsIds.audioPreviewChannels,
    });

    final fuzzyMatch = searchSettings('rekordbxo', l10n);
    expect(fuzzyMatch.sections.single.section, SettingsSection.integrations);
    expect(fuzzyMatch.count, 3);

    expect(searchSettings('zzzz', l10n).isEmpty, isTrue);
  });

  test('storage cache operations remain searchable in en and pt', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final pt = lookupAppLocalizations(const Locale('pt', 'BR'));

    for (final query in const ['clear', 'clear cache', 'sync', 'sync stems']) {
      final result = searchSettings(query, en);
      final storage = result.sections
          .where((section) => section.section == SettingsSection.storage)
          .toList();
      expect(storage, isNotEmpty, reason: 'en "$query"');
    }
    for (final query in const [
      'limpar',
      'limpar cache',
      'sincronizar',
      'sincronizar stems',
    ]) {
      final result = searchSettings(query, pt);
      final storage = result.sections
          .where((section) => section.section == SettingsSection.storage)
          .toList();
      expect(storage, isNotEmpty, reason: 'pt "$query"');
    }

    final clearEn = searchSettings(
      'clear cache',
      en,
    ).sections.single.matchedEntryIds;
    expect(
      clearEn,
      containsAll([
        SettingsIds.storageStemCache,
        SettingsIds.storageStemModel,
        SettingsIds.storageWaveform,
      ]),
    );
    final syncEn = searchSettings(
      'sync stems',
      en,
    ).sections.single.matchedEntryIds;
    expect(syncEn, contains(SettingsIds.storageStemCache));
    final clearPt = searchSettings(
      'limpar cache',
      pt,
    ).sections.single.matchedEntryIds;
    expect(
      clearPt,
      containsAll([
        SettingsIds.storageStemCache,
        SettingsIds.storageStemModel,
        SettingsIds.storageWaveform,
      ]),
    );
    final syncPt = searchSettings(
      'sincronizar stems',
      pt,
    ).sections.single.matchedEntryIds;
    expect(syncPt, contains(SettingsIds.storageStemCache));
  });

  test('availability excludes catalog rows the panels will not build', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final defaults = defaultAppSettings();
    final twoDecks = availableSettingsEntryIds(defaults);
    expect(twoDecks, contains(SettingsIds.deckSamplerBankA));
    expect(twoDecks, contains(SettingsIds.deckSamplerBankB));
    expect(twoDecks, isNot(contains(SettingsIds.deckSamplerBankC)));
    expect(twoDecks, isNot(contains(SettingsIds.deckSamplerBankD)));
    expect(twoDecks, isNot(contains(SettingsIds.libraryStemOverlap)));
    expect(twoDecks, contains(SettingsIds.layoutCrossfader));

    final deckSearch = searchSettings(
      'deck',
      l10n,
      availableEntryIds: twoDecks,
    );
    expect(deckSearch.count, 19);

    final hiddenBank = searchSettings(
      'Deck C default sampler bank',
      l10n,
      availableEntryIds: twoDecks,
    );
    expect(hiddenBank.isEmpty, isTrue);

    final fourDecks = availableSettingsEntryIds(
      copyAppSettings(
        defaults,
        numDecks: 4,
        deckDefaultSamplerBankId: const [null, null, null, null],
      ),
    );
    expect(
      fourDecks,
      containsAll([SettingsIds.deckSamplerBankC, SettingsIds.deckSamplerBankD]),
    );
    final fourBank = searchSettings(
      'Deck C default sampler bank',
      l10n,
      availableEntryIds: fourDecks,
    );
    expect(fourBank.count, 1);
    expect(fourBank.sections.single.matchedEntryIds, {
      SettingsIds.deckSamplerBankC,
    });

    final hiddenOverlap = searchSettings(
      'SCNet overlap',
      l10n,
      availableEntryIds: twoDecks,
    );
    expect(hiddenOverlap.isEmpty, isTrue);
    final scnet = availableSettingsEntryIds(
      copyAppSettings(defaults, stemsModel: 'scnet_int8_v1'),
    );
    expect(scnet, contains(SettingsIds.libraryStemOverlap));
    final overlap = searchSettings(
      'SCNet overlap',
      l10n,
      availableEntryIds: scnet,
    );
    expect(overlap.count, 1);
    expect(overlap.sections.single.matchedEntryIds, {
      SettingsIds.libraryStemOverlap,
    });

    final mixerOff = availableSettingsEntryIds(
      copyAppSettings(defaults, showMixer: false, showWaveform: false),
    );
    expect(mixerOff, isNot(contains(SettingsIds.layoutCrossfader)));
    final crossfader = searchSettings(
      'crossfader',
      l10n,
      availableEntryIds: mixerOff,
    );
    expect(crossfader.count, 3);
    expect(crossfader.sections.single.section, SettingsSection.mixer);

    final centeredWaveform = availableSettingsEntryIds(
      copyAppSettings(
        defaults,
        showMixer: false,
        showWaveform: true,
        waveformPosition: WaveformPositionSetting.middleHorizontal,
      ),
    );
    expect(centeredWaveform, contains(SettingsIds.layoutCrossfader));
  });

  testWidgets('results show rows from several sections with agreeing counts', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'crossfader');

    expect(inContent(find.text('4 results')), findsOneWidget);
    expect(
      inContent(find.text('From 2 sections, for “crossfader”')),
      findsOneWidget,
    );
    // Layout lists only the topic context and matching option; Mixer's topic
    // match opens and counts its whole panel.
    final headings = tester
        .widgetList<SettingsSectionHeading>(
          inContent(find.byType(SettingsSectionHeading)),
        )
        .map((heading) => heading.title)
        .toList();
    expect(headings, [
      '4 results',
      l10n.settingsSectionLayout,
      l10n.settingsSectionMixer,
    ]);
    expect(inContent(find.text(l10n.settingsSectionUi)), findsNothing);
    expect(
      find.descendant(
        of: inContent(find.byType(SettingsRow)),
        matching: find.text(l10n.settingsLayoutMixerTitle),
      ),
      findsOneWidget,
    );
    expect(
      inContent(find.text(l10n.settingsLayoutShowCrossfader)),
      findsNWidgets(2),
    );
    // Layout's option and Mixer's topic row both read "Crossfader".
    expect(
      inContent(find.text(l10n.settingsMixerCrossfaderTitle)),
      findsNWidgets(2),
    );
    expect(
      inContent(find.text(l10n.settingsMixerCrossfaderCurve)),
      findsOneWidget,
    );
    expect(
      inContent(find.text(l10n.settingsMixerCrossfaderInvert)),
      findsOneWidget,
    );

    final sidebar = find.byType(SettingsSidebar);
    expect(
      find.descendant(
        of: sidebar,
        matching: find.text(l10n.settingsSectionLayout),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sidebar,
        matching: find.text(l10n.settingsSectionMixer),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sidebar, matching: find.text(l10n.settingsSectionUi)),
      findsNothing,
    );
    // Layout 1 + Mixer 3.
    expect(
      find.descendant(of: sidebar, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sidebar, matching: find.text('3')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sidebar, matching: find.text('4')),
      findsNothing,
    );
  });

  testWidgets('a matching row name is highlighted with the primary wash', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final theme = MixarThemeData.dark();
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'crossfader');

    final highlighted = tester
        .widgetList<SettingsHighlightedText>(
          find.byType(SettingsHighlightedText),
        )
        .where(
          (widget) =>
              widget.text == l10n.settingsMixerCrossfaderTitle &&
              widget.query == 'crossfader',
        )
        .toList();
    expect(highlighted, isNotEmpty);
    final text = tester.widget<Text>(
      find.descendant(
        of: find.byWidget(highlighted.first),
        matching: find.byType(Text),
      ),
    );
    final span = text.textSpan! as TextSpan;
    final highlightedSpan = span.children!.whereType<TextSpan>().firstWhere(
      (part) => part.text!.toLowerCase() == 'crossfader',
    );
    expect(highlightedSpan.style!.color, theme.colors.primary);
    expect(highlightedSpan.style!.backgroundColor, theme.colors.primaryTint);
  });

  testWidgets('controls in results edit the same draft', (tester) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'tooltips');

    expect(inContent(find.text('1 result')), findsOneWidget);
    expect(inContent(find.text(l10n.settingsShowTooltips)), findsOneWidget);
    // The topic row is context only; the option is the single match.
    expect(inContent(find.text(l10n.settingsUiLanguageLabel)), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kSettingsUnsavedChangesBarKey),
        matching: find.byType(AppButton),
      ),
      findsNothing,
    );

    final tooltipsRow = find.ancestor(
      of: inContent(find.text(l10n.settingsShowTooltips)),
      matching: find.byType(SettingsRow),
    );
    final toggle = find.descendant(
      of: tooltipsRow,
      matching: find.byType(SettingsHeaderSwitch),
    );
    expect(tester.widget<SettingsHeaderSwitch>(toggle).value, isTrue);
    await tester.tap(
      find.descendant(of: toggle, matching: find.byType(MixarSwitch)),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SettingsHeaderSwitch>(toggle).value, isFalse);
    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsOneWidget);

    await clearQuery(tester, container);
    expect(inContent(find.text(l10n.settingsSectionUi)), findsOneWidget);
    final uiRow = find.ancestor(
      of: inContent(find.text(l10n.settingsShowTooltips)),
      matching: find.byType(SettingsRow),
    );
    expect(
      tester
          .widget<SettingsHeaderSwitch>(
            find.descendant(
              of: uiRow,
              matching: find.byType(SettingsHeaderSwitch),
            ),
          )
          .value,
      isFalse,
      reason: 'the result edit stayed in the shared draft',
    );
    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsOneWidget);
  });

  testWidgets('a section match shows the whole section', (tester) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'cue');

    expect(inContent(find.text('3 results')), findsOneWidget);
    expect(inContent(find.text('From 1 section, for “cue”')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionAnalysis),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionAudio),
      ),
      findsNothing,
    );
    expect(
      inContent(find.text(l10n.settingsLibraryAnalysisQuality)),
      findsOneWidget,
    );
    expect(inContent(find.text(l10n.settingsAnalysisCueTitle)), findsOneWidget);
    expect(
      inContent(find.text(l10n.settingsAnalysisCueThreshold)),
      findsOneWidget,
    );
    expect(
      inContent(find.text(l10n.settingsAudioResamplerQuality)),
      findsNothing,
    );
  });

  testWidgets('row names outrank descriptions and terms', (tester) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'buffer');

    expect(inContent(find.text('1 result')), findsOneWidget);
    expect(
      inContent(find.text('From 1 section, for “buffer”')),
      findsOneWidget,
    );
    expect(inContent(find.text(l10n.settingsAudioBufferSize)), findsOneWidget);
    expect(
      inContent(find.text(l10n.settingsAudioResamplerQuality)),
      findsOneWidget,
      reason: 'its topic row stays as context',
    );
    expect(inContent(find.text(l10n.settingsAudioMasterBus)), findsNothing);
    expect(
      inContent(find.text(l10n.settingsAudioPreviewBusTitle)),
      findsNothing,
    );
  });

  testWidgets('a matching topic opens and counts all its options', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    // Preview bus is off by default; the matching topic still opens its
    // options in results.
    await setQuery(tester, container, 'headphones');

    expect(inContent(find.text('5 results')), findsOneWidget);
    expect(
      inContent(find.text('From 1 section, for “headphones”')),
      findsOneWidget,
    );
    expect(
      inContent(find.text(l10n.settingsAudioPreviewBusTitle)),
      findsOneWidget,
    );
    expect(inContent(find.text(l10n.settingsAudioDevice)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsAudioSampleRate)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsAudioChannelMode)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsAudioChannels)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsAudioMasterBus)), findsNothing);
    expect(inContent(find.text(l10n.settingsAudioBufferSize)), findsNothing);
  });

  testWidgets('an option hidden by its switch is found through its topic', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'left channel');

    expect(inContent(find.text('2 results')), findsOneWidget);
    expect(
      inContent(find.text('From 1 section, for “left channel”')),
      findsOneWidget,
    );
    // Both bus topics appear only as context; only the two channel rows count.
    expect(
      inContent(find.text(l10n.settingsAudioPreviewBusTitle)),
      findsOneWidget,
    );
    expect(inContent(find.text(l10n.settingsAudioMasterBus)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsAudioChannels)), findsNWidgets(2));
    final previewTopic = tester.widget<SettingsHeaderSwitch>(
      find.descendant(
        of: find.ancestor(
          of: inContent(find.text(l10n.settingsAudioPreviewBusTitle)),
          matching: find.byType(SettingsRow),
        ),
        matching: find.byType(SettingsHeaderSwitch),
      ),
    );
    expect(previewTopic.value, isFalse);
  });

  testWidgets('no matches keeps the no-results copy and the query', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'zzzz');

    expect(inContent(find.text(l10n.settingsSearchNoResults)), findsOneWidget);
    expect(
      inContent(find.text(l10n.settingsSearchNoResultsFor('zzzz'))),
      findsOneWidget,
    );
    expect(find.text(l10n.settingsUiThemeTitle), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSearchNoResults),
      ),
      findsOneWidget,
    );

    await clearQuery(tester, container);
    expect(
      inContent(find.text(l10n.settingsSearchNoResultsFor('zzzz'))),
      findsNothing,
    );
    expect(inContent(find.text(l10n.settingsUiThemeTitle)), findsOneWidget);
  });

  testWidgets('typo fallback keeps whole section matches', (tester) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'rekordbxo');

    expect(inContent(find.text('3 results')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionIntegrations),
      ),
      findsOneWidget,
    );
    expect(inContent(find.text(l10n.rekordboxImportTitle)), findsOneWidget);
    expect(inContent(find.text(l10n.mixxxImportTitle)), findsOneWidget);
    expect(inContent(find.text(l10n.curvesImportExportTitle)), findsOneWidget);
  });

  testWidgets('clearing returns to the earlier section without a prompt', (
    tester,
  ) async {
    final container = await pumpSettings(
      tester,
      initialSection: SettingsSection.audio,
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'tooltips');
    final tooltipsRow = find.ancestor(
      of: inContent(find.text(l10n.settingsShowTooltips)),
      matching: find.byType(SettingsRow),
    );
    await tester.tap(
      find.descendant(of: tooltipsRow, matching: find.byType(MixarSwitch)),
    );
    await tester.pumpAndSettle();

    await clearQuery(tester, container);

    expect(find.text(l10n.settingsUnsavedTitle), findsNothing);
    expect(inContent(find.text(l10n.settingsSectionAudio)), findsOneWidget);
    expect(
      inContent(find.text(l10n.settingsAudioResamplerQuality)),
      findsOneWidget,
    );
    expect(find.byKey(kSettingsUnsavedChangesBarKey), findsOneWidget);
  });

  testWidgets('choosing a section in the menu opens it and clears the search', (
    tester,
  ) async {
    final container = await pumpSettings(
      tester,
      initialSection: SettingsSection.audio,
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'theme');
    expect(inContent(find.text(l10n.settingsSectionUi)), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionUi),
      ),
    );
    await tester.pumpAndSettle();

    expect(container.read(settingsSearchProvider).query, isEmpty);
    expect(find.text(l10n.settingsUnsavedTitle), findsNothing);
    expect(inContent(find.text('5 results')), findsNothing);
    expect(inContent(find.text(l10n.settingsSectionUi)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsUiThemeTitle)), findsOneWidget);
  });

  testWidgets('Portuguese results copy pluralizes', (tester) async {
    final container = await pumpSettings(
      tester,
      locale: const Locale('pt', 'BR'),
    );

    await setQuery(tester, container, 'tema');

    expect(inContent(find.text('5 resultados')), findsOneWidget);
    expect(inContent(find.text('De 1 seção, para “tema”')), findsOneWidget);
    await setQuery(tester, container, 'crossfader');
    expect(inContent(find.text('4 resultados')), findsOneWidget);
    expect(
      inContent(find.text('De 2 seções, para “crossfader”')),
      findsOneWidget,
    );
  });

  testWidgets('two-deck results count exactly the rendered Deck rows', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'deck');

    expect(inContent(find.text('19 results')), findsOneWidget);
    expect(inContent(find.text('From 1 section, for “deck”')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kSettingsContentScrollKey),
        matching: find.byType(SettingsRow),
      ),
      findsNWidgets(19),
    );
    expect(
      inContent(find.text(l10n.settingsDeckDefaultSamplerBankC)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('19'),
      ),
      findsOneWidget,
    );

    await setQuery(tester, container, 'Deck C default sampler bank');
    expect(inContent(find.text(l10n.settingsSearchNoResults)), findsOneWidget);
    expect(
      inContent(
        find.text(
          l10n.settingsSearchNoResultsFor('Deck C default sampler bank'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(kSettingsContentScrollKey),
        matching: find.byType(SettingsRow),
      ),
      findsNothing,
    );
  });

  testWidgets('four decks expose the extra sampler-bank rows and count them', (
    tester,
  ) async {
    final container = await pumpSettings(
      tester,
      settings: copyAppSettings(
        defaultAppSettings(),
        numDecks: 4,
        deckDefaultSamplerBankId: const [null, null, null, null],
      ),
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'Deck C default sampler bank');

    expect(inContent(find.text('1 result')), findsOneWidget);
    expect(
      inContent(find.text('From 1 section, for “Deck C default sampler bank”')),
      findsOneWidget,
    );
    expect(
      inContent(find.text(l10n.settingsDeckDefaultSamplerBankC)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('SCNet overlap appears only for the SCNet stem model', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    var container = await pumpSettings(tester);

    await setQuery(tester, container, 'SCNet overlap');
    expect(inContent(find.text(l10n.settingsSearchNoResults)), findsOneWidget);
    expect(inContent(find.text(l10n.settingsLibraryStemOverlap)), findsNothing);

    container = await pumpSettings(
      tester,
      settings: copyAppSettings(
        defaultAppSettings(),
        stemsModel: 'scnet_int8_v1',
      ),
    );
    await setQuery(tester, container, 'SCNet overlap');
    expect(inContent(find.text('1 result')), findsOneWidget);
    expect(
      inContent(find.text(l10n.settingsLibraryStemOverlap)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionLibrary),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Layout crossfader results disappear when the row is not built', (
    tester,
  ) async {
    final container = await pumpSettings(
      tester,
      settings: copyAppSettings(
        defaultAppSettings(),
        showMixer: false,
        showWaveform: false,
      ),
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'crossfader');

    expect(inContent(find.text('3 results')), findsOneWidget);
    expect(
      inContent(find.text('From 1 section, for “crossfader”')),
      findsOneWidget,
    );
    final headings = tester
        .widgetList<SettingsSectionHeading>(
          inContent(find.byType(SettingsSectionHeading)),
        )
        .map((heading) => heading.title)
        .toList();
    expect(headings, ['3 results', l10n.settingsSectionMixer]);
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionLayout),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text(l10n.settingsSectionMixer),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('results hide runtime controller rows and count catalog rows', (
    tester,
  ) async {
    const mapping = ControllerMappingInfo(
      id: 'mapped-controller',
      deviceId: 'device-1',
      vendorName: 'Vendor',
      productName: 'Runtime Mapping',
      updateAvailable: false,
      midiNameContains: ['Runtime'],
      attached: false,
    );
    const device = ControllerDeviceInfo(
      portName: 'Runtime Port',
      direction: ControllerDeviceDirection.input,
    );
    final container = await pumpSettings(
      tester,
      extraOverrides: [
        controllerTransportProvider.overrideWith((ref) async => null),
        controllerMappingsProvider.overrideWith((ref) async => const [mapping]),
        controllerDevicesProvider.overrideWith((ref) async => const [device]),
        attachedMappingIdsProvider.overrideWith(() => _AttachedIds({})),
      ],
    );
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'MIDI');

    expect(inContent(find.text('2 results')), findsOneWidget);
    expect(
      inContent(find.text(l10n.settingsControllersMappingsTitle)),
      findsOneWidget,
    );
    expect(
      inContent(find.text(l10n.settingsControllersMidiPortsTitle)),
      findsOneWidget,
    );
    expect(inContent(find.text('Runtime Mapping')), findsNothing);
    expect(inContent(find.text('Runtime Port')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(kSettingsContentScrollKey),
        matching: find.byType(SettingsRow),
      ),
      findsNWidgets(2),
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('results hide raw integration rows and count catalog rows', (
    tester,
  ) async {
    final container = await pumpSettings(tester);
    final l10n = lookupAppLocalizations(const Locale('en'));

    await setQuery(tester, container, 'Integrations');

    expect(inContent(find.text('3 results')), findsOneWidget);
    expect(inContent(find.text(l10n.mixxxImportTitle)), findsOneWidget);
    expect(inContent(find.text(l10n.rekordboxImportTitle)), findsOneWidget);
    expect(inContent(find.text(l10n.curvesImportExportTitle)), findsOneWidget);
    expect(inContent(find.text(l10n.mixxxImportNotFound)), findsNothing);
    expect(inContent(find.text(l10n.rekordboxImportNotFound)), findsNothing);
    expect(inContent(find.text(l10n.curvesExportCurveLabel)), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(kSettingsContentScrollKey),
        matching: find.byType(SettingsRow),
      ),
      findsNWidgets(3),
    );
    expect(
      find.descendant(
        of: find.byType(SettingsSidebar),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
  });

  group('settingsSearchFuzzyScore', () {
    test('identical text scores 100', () {
      expect(settingsSearchFuzzyScore('rekordbox', ['Rekordbox']), 100);
    });

    test('queries under three characters are ignored', () {
      expect(settingsSearchFuzzyScore('re', ['Rekordbox']), 0);
    });

    test('a transposed typo clears the threshold', () {
      expect(
        settingsSearchFuzzyScore('rekordbxo', ['Rekordbox']),
        greaterThanOrEqualTo(settingsSearchFuzzyThreshold),
      );
    });

    test('unrelated text stays below the threshold', () {
      expect(
        settingsSearchFuzzyScore('zzzz', ['Rekordbox']),
        lessThan(settingsSearchFuzzyThreshold),
      );
    });

    test('empty candidates score zero', () {
      expect(settingsSearchFuzzyScore('rekordbox', const []), 0);
    });
  });
}
