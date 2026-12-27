import 'package:flutter/foundation.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';

enum SettingsSection {
  ui,
  layout,
  audio,
  mixer,
  curves,
  waveform,
  deck,
  library,
  analysis,
  integrations,
  storage,
  session,
  controllers,
  privacy,
}

/// Stable identifiers for every entry in [settingsCatalog].
///
/// Panels and rows refer to entries by id so a setting's name, description and
/// search terms live in exactly one place.
abstract final class SettingsIds {
  static const uiLanguage = 'ui.language';
  static const uiShowTooltips = 'ui.showTooltips';
  static const uiTheme = 'ui.theme';
  static const uiAccent = 'ui.accent';
  static const uiOnboarding = 'ui.onboarding';

  static const layoutPreset = 'layout.preset';
  static const layoutDecks = 'layout.decks';
  static const layoutWaveforms = 'layout.waveforms';
  static const layoutWaveformPosition = 'layout.waveformPosition';
  static const layoutMixer = 'layout.mixer';
  static const layoutCrossfader = 'layout.crossfader';
  static const layoutBeatFx = 'layout.beatFx';
  static const layoutLibrary = 'layout.library';
  static const layoutDrawerPosition = 'layout.drawerPosition';
  static const layoutMenuStyle = 'layout.menuStyle';

  static const privacyAnalytics = 'privacy.analytics';

  static const deckJog = 'deck.jog';
  static const deckTopJog = 'deck.topJog';
  static const deckOuterJog = 'deck.outerJog';
  static const deckAutoCue = 'deck.autoCue';
  static const deckEndWarning = 'deck.endWarning';
  static const deckEndWarningWindow = 'deck.endWarningWindow';
  static const deckVinylBrake = 'deck.vinylBrake';
  static const deckVinylBrakeStopTime = 'deck.vinylBrakeStopTime';
  static const deckFaderStart = 'deck.faderStart';
  static const deckFaderStartThreshold = 'deck.faderStartThreshold';
  static const deckFaderStartOpen = 'deck.faderStartOpen';
  static const deckFaderStartClose = 'deck.faderStartClose';
  static const deckTempoKey = 'deck.tempoKey';
  static const deckTempoRange = 'deck.tempoRange';
  static const deckKeyLock = 'deck.keyLock';
  static const deckSampler = 'deck.sampler';
  static const deckSamplerPlayMode = 'deck.samplerPlayMode';
  static const deckSamplerBankA = 'deck.samplerBankA';
  static const deckSamplerBankB = 'deck.samplerBankB';
  static const deckSamplerBankC = 'deck.samplerBankC';
  static const deckSamplerBankD = 'deck.samplerBankD';

  static const mixerCrossfader = 'mixer.crossfader';
  static const mixerCrossfaderCurve = 'mixer.crossfaderCurve';
  static const mixerCrossfaderInvert = 'mixer.crossfaderInvert';
  static const mixerMeters = 'mixer.meters';
  static const mixerNormalizer = 'mixer.normalizer';
  static const mixerTargetLufs = 'mixer.targetLufs';
  static const mixerSamplerRouting = 'mixer.samplerRouting';
  static const mixerRealtimeStems = 'mixer.realtimeStems';

  static const waveformDisplayMode = 'waveform.displayMode';
  static const waveformShaping = 'waveform.shaping';

  static const audioResampler = 'audio.resampler';
  static const audioBufferSize = 'audio.bufferSize';
  static const audioMasterBus = 'audio.masterBus';
  static const audioDevice = 'audio.device';
  static const audioSampleRate = 'audio.sampleRate';
  static const audioChannelMode = 'audio.channelMode';
  static const audioChannels = 'audio.channels';
  static const audioPreviewBus = 'audio.previewBus';
  static const audioPreviewDevice = 'audio.previewDevice';
  static const audioPreviewSampleRate = 'audio.previewSampleRate';
  static const audioPreviewChannelMode = 'audio.previewChannelMode';
  static const audioPreviewChannels = 'audio.previewChannels';

  static const controllersMappings = 'controllers.mappings';
  static const controllersMidiPorts = 'controllers.midiPorts';

  static const libraryFileTags = 'library.fileTags';
  static const libraryKey = 'library.key';
  static const libraryKeyDisplay = 'library.keyDisplay';
  static const libraryKeyColor = 'library.keyColor';
  static const libraryList = 'library.list';
  static const libraryDimPlayed = 'library.dimPlayed';
  static const libraryTrackLayout = 'library.trackLayout';
  static const libraryVisibleFields = 'library.visibleFields';
  static const libraryStems = 'library.stems';
  static const libraryStemModel = 'library.stemModel';
  static const libraryStemOverlap = 'library.stemOverlap';
  static const libraryStemFormat = 'library.stemFormat';

  static const analysisQuality = 'analysis.quality';
  static const analysisCue = 'analysis.cue';
  static const analysisCueThreshold = 'analysis.cueThreshold';

  static const sessionHistory = 'session.history';
  static const sessionIdleTimeout = 'session.idleTimeout';
  static const sessionMinPlay = 'session.minPlayDuration';
  static const sessionMinDeckVolume = 'session.minDeckVolume';

  static const storageOverview = 'storage.overview';
  static const storageStemCache = 'storage.stemCache';
  static const storageStemModel = 'storage.stemModel';
  static const storageWaveform = 'storage.waveform';
  static const storageTrackMetadata = 'storage.trackMetadata';

  static const integrationsMixxx = 'integrations.mixxx';
  static const integrationsRekordbox = 'integrations.rekordbox';
  static const integrationsCurves = 'integrations.curves';
}

/// Stable panel/topic identifiers shared by catalog entries and panel cards.
///
/// Panels call `settingsPanelEntries` with these constants so a renamed panel
/// key cannot silently orphan its search rows.
abstract final class SettingsPanelIds {
  static const uiChrome = 'ui.chrome';
  static const uiTheme = 'ui.theme';
  static const uiOnboarding = 'ui.onboarding';

  static const layoutPreset = 'layout.preset';
  static const layoutDecks = 'layout.decks';
  static const layoutWaveforms = 'layout.waveforms';
  static const layoutMixer = 'layout.mixer';
  static const layoutBeatFx = 'layout.beatFx';
  static const layoutLibrary = 'layout.library';
  static const layoutMenuStyle = 'layout.menuStyle';

  static const privacyAnalytics = 'privacy.analytics';

  static const deckJog = 'deck.jog';
  static const deckAutoCue = 'deck.autoCue';
  static const deckEndWarning = 'deck.endWarning';
  static const deckVinylBrake = 'deck.vinylBrake';
  static const deckFaderStart = 'deck.faderStart';
  static const deckTempoKey = 'deck.tempoKey';
  static const deckSampler = 'deck.sampler';

  static const mixerCrossfader = 'mixer.crossfader';
  static const mixerMeters = 'mixer.meters';
  static const mixerNormalizer = 'mixer.normalizer';
  static const mixerSamplerRouting = 'mixer.samplerRouting';
  static const mixerRealtimeStems = 'mixer.realtimeStems';

  static const waveformDisplay = 'waveform.display';
  static const waveformShaping = 'waveform.shaping';

  static const audioEngine = 'audio.engine';
  static const audioMaster = 'audio.master';
  static const audioPreview = 'audio.preview';

  static const controllersMappings = 'controllers.mappings';
  static const controllersMidiPorts = 'controllers.midiPorts';

  static const libraryTags = 'library.tags';
  static const libraryKey = 'library.key';
  static const libraryList = 'library.list';
  static const libraryVisibleFields = 'library.visibleFields';
  static const libraryStems = 'library.stems';

  static const analysisQuality = 'analysis.quality';
  static const analysisCue = 'analysis.cue';

  static const sessionHistory = 'session.history';

  static const storageOverview = 'storage.overview';

  static const integrationsMixxx = 'integrations.mixxx';
  static const integrationsRekordbox = 'integrations.rekordbox';
  static const integrationsCurves = 'integrations.curves';
}

typedef SettingsCatalogText = String Function(AppLocalizations l10n);

/// One setting row in the settings catalog: its section, panel/topic, name,
/// description and extra search terms.
///
/// The same entries drive row labels, panel search filtering and the menu
/// counts/results page built on top of them.
@immutable
class SettingsCatalogEntry {
  const new({
    required this.id,
    required this.section,
    required this.panel,
    required this.name,
    this.description,
    this.terms = const [],
  });

  final String id;
  final SettingsSection section;

  /// Panel/topic identifier shared by the entries inside one card.
  final String panel;
  final SettingsCatalogText name;
  final SettingsCatalogText? description;
  final List<SettingsCatalogText> terms;

  String nameOf(AppLocalizations l10n) => name(l10n);
  String descriptionOf(AppLocalizations l10n) => description?.call(l10n) ?? '';
  List<String> termsOf(AppLocalizations l10n) => [
    for (final term in terms) term(l10n),
  ];

  /// All searchable text of this setting, for exact substring and fuzzy search.
  String searchText(AppLocalizations l10n) => [
    nameOf(l10n),
    descriptionOf(l10n),
    ...termsOf(l10n),
  ].where((part) => part.isNotEmpty).join(' ');

  bool matches(String foldedQuery, AppLocalizations l10n) =>
      settingsSearchMatches(searchText(l10n), foldedQuery);
}

final List<SettingsCatalogEntry> settingsCatalog = [
  SettingsCatalogEntry(
    id: SettingsIds.uiLanguage,
    section: SettingsSection.ui,
    panel: SettingsPanelIds.uiChrome,
    name: (l) => l.settingsUiLanguageLabel,
    terms: [
      (l) => l.settingsUiChromeTitle,
      (l) => l.settingsUiChromeDescription,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.uiShowTooltips,
    section: SettingsSection.ui,
    panel: SettingsPanelIds.uiChrome,
    name: (l) => l.settingsShowTooltips,
    description: (l) => l.settingsShowTooltipsDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.uiTheme,
    section: SettingsSection.ui,
    panel: SettingsPanelIds.uiTheme,
    name: (l) => l.settingsUiThemeTitle,
    description: (l) => l.settingsUiThemeDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.uiAccent,
    section: SettingsSection.ui,
    panel: SettingsPanelIds.uiTheme,
    name: (l) => l.settingsUiAccentColor,
    description: (l) => l.settingsUiAccentDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.uiOnboarding,
    section: SettingsSection.ui,
    panel: SettingsPanelIds.uiOnboarding,
    name: (l) => l.settingsUiOnboardingTitle,
    description: (l) => l.settingsUiOnboardingDescription,
    terms: [(l) => l.settingsUiOnboardingNextRun],
  ),

  SettingsCatalogEntry(
    id: SettingsIds.layoutPreset,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutPreset,
    name: (l) => l.settingsLayoutPreset,
    description: (l) => l.settingsLayoutPresetDescription,
    terms: [
      (l) => l.settingsLayoutPresetTitle,
      (l) => l.settingsLayoutPresetCustomSubtitle,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutDecks,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutDecks,
    name: (l) => l.settingsLayoutDeckCount,
    description: (l) => l.settingsLayoutDeckCountDescription,
    terms: [(l) => l.settingsLayoutDeckCountDecks],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutWaveforms,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutWaveforms,
    name: (l) => l.settingsLayoutWaveformTitle,
    description: (l) => l.settingsLayoutWaveformDescription,
    terms: [(l) => l.settingsLayoutShowWaveform],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutWaveformPosition,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutWaveforms,
    name: (l) => l.settingsLayoutWaveformPosition,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutMixer,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutMixer,
    name: (l) => l.settingsLayoutMixerTitle,
    description: (l) => l.settingsLayoutMixerDescription,
    terms: [(l) => l.settingsLayoutMixerEnable],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutCrossfader,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutMixer,
    name: (l) => l.settingsLayoutShowCrossfader,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutBeatFx,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutBeatFx,
    name: (l) => l.settingsLayoutFxBarTitle,
    description: (l) => l.settingsLayoutFxBarDescription,
    terms: [(l) => l.settingsLayoutFxBarEnable],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutLibrary,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutLibrary,
    name: (l) => l.settingsLayoutLibraryDrawerTitle,
    description: (l) => l.settingsLayoutLibraryDrawerDescription,
    terms: [
      (l) => l.settingsLayoutLibraryDrawerEnable,
      (l) => l.settingsLayoutLibraryDocked,
      (l) => l.settingsLayoutLibraryInDrawer,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutDrawerPosition,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutLibrary,
    name: (l) => l.settingsLayoutLibraryDrawerPosition,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.layoutMenuStyle,
    section: SettingsSection.layout,
    panel: SettingsPanelIds.layoutMenuStyle,
    name: (l) => l.settingsUiSelectStyle,
    terms: [
      (l) => l.settingsUiSelectStyleAuto,
      (l) => l.settingsUiSelectStyleDesktop,
      (l) => l.settingsUiSelectStyleMobile,
    ],
  ),

  SettingsCatalogEntry(
    id: SettingsIds.privacyAnalytics,
    section: SettingsSection.privacy,
    panel: SettingsPanelIds.privacyAnalytics,
    name: (l) => l.settingsAnalyticsTitle,
    description: (l) => l.settingsAnalyticsSubtitle,
    terms: [(l) => l.settingsAnalyticsToggle],
  ),

  SettingsCatalogEntry(
    id: SettingsIds.deckJog,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckJog,
    name: (l) => l.settingsDeckJogTitle,
    description: (l) => l.settingsDeckJogDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckTopJog,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckJog,
    name: (l) => l.settingsDeckTopJogMode,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckOuterJog,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckJog,
    name: (l) => l.settingsDeckOuterJogMode,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckAutoCue,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckAutoCue,
    name: (l) => l.settingsDeckAutoCue,
    description: (l) => l.settingsDeckAutoCueHint,
    terms: [(l) => l.settingsDeckAutoCueToggle],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckEndWarning,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckEndWarning,
    name: (l) => l.settingsDeckEndWarning,
    description: (l) => l.settingsDeckEndWarningHint,
    terms: [(l) => l.settingsDeckEndWarningToggle],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckEndWarningWindow,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckEndWarning,
    name: (l) => l.settingsDeckEndWarningWindow,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckVinylBrake,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckVinylBrake,
    name: (l) => l.settingsDeckVinylBrakePause,
    description: (l) => l.settingsDeckVinylBrakePauseHint,
    terms: [(l) => l.settingsDeckVinylBrakePauseToggle],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckVinylBrakeStopTime,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckVinylBrake,
    name: (l) => l.settingsDeckVinylBrakeStopTime,
    description: (l) => l.settingsDeckVinylBrakeStopTimeHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckFaderStart,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckFaderStart,
    name: (l) => l.settingsDeckFaderStart,
    description: (l) => l.settingsDeckFaderStartHint,
    terms: [(l) => l.settingsDeckFaderStartToggle],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckFaderStartThreshold,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckFaderStart,
    name: (l) => l.settingsDeckFaderStartThreshold,
    description: (l) => l.settingsDeckFaderStartThresholdHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckFaderStartOpen,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckFaderStart,
    name: (l) => l.settingsDeckFaderStartOnNonZero,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckFaderStartClose,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckFaderStart,
    name: (l) => l.settingsDeckFaderStartOnZero,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckTempoKey,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckTempoKey,
    name: (l) => l.settingsDeckTempoKeyTitle,
    description: (l) => l.settingsDeckTempoKeyDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckTempoRange,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckTempoKey,
    name: (l) => l.settingsDeckDefaultTempoRange,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckKeyLock,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckTempoKey,
    name: (l) => l.settingsDeckDefaultKeyLock,
    description: (l) => l.settingsDeckDefaultKeyLockHint,
    terms: [(l) => l.settingsDeckKeyLock],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckSampler,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckSampler,
    name: (l) => l.settingsDeckSamplerTitle,
    description: (l) => l.settingsDeckSamplerDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckSamplerPlayMode,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckSampler,
    name: (l) => l.settingsDeckSamplerPlayMode,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckSamplerBankA,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckSampler,
    name: (l) => l.settingsDeckDefaultSamplerBankA,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckSamplerBankB,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckSampler,
    name: (l) => l.settingsDeckDefaultSamplerBankB,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckSamplerBankC,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckSampler,
    name: (l) => l.settingsDeckDefaultSamplerBankC,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.deckSamplerBankD,
    section: SettingsSection.deck,
    panel: SettingsPanelIds.deckSampler,
    name: (l) => l.settingsDeckDefaultSamplerBankD,
  ),

  SettingsCatalogEntry(
    id: SettingsIds.mixerCrossfader,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerCrossfader,
    name: (l) => l.settingsMixerCrossfaderTitle,
    description: (l) => l.settingsMixerCrossfaderDescription,
    terms: [(l) => l.settingsMixerCrossfaderDisable],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerCrossfaderCurve,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerCrossfader,
    name: (l) => l.settingsMixerCrossfaderCurve,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerCrossfaderInvert,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerCrossfader,
    name: (l) => l.settingsMixerCrossfaderInvert,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerMeters,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerMeters,
    name: (l) => l.settingsLayoutMixerMeters,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerNormalizer,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerNormalizer,
    name: (l) => l.settingsMixerNormalizerTitle,
    description: (l) => l.settingsMixerNormalizerDescription,
    terms: [(l) => l.settingsMixerVolumeNormalizer],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerTargetLufs,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerNormalizer,
    name: (l) => l.settingsMixerTargetLufs,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerSamplerRouting,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerSamplerRouting,
    name: (l) => l.settingsMixerSamplerRoutingTitle,
    description: (l) => l.settingsMixerSamplerRoutingDescription,
    terms: [(l) => l.settingsMixerSamplerStripRoute],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.mixerRealtimeStems,
    section: SettingsSection.mixer,
    panel: SettingsPanelIds.mixerRealtimeStems,
    name: (l) => l.settingsMixerRealtimeStemsTitle,
    description: (l) => l.settingsMixerRealtimeStemsDescription,
    terms: [
      (l) => l.settingsMixerRealtimeStemsWarning,
      (l) => l.settingsMixerRealtimeStemsNotRecommended,
    ],
  ),

  SettingsCatalogEntry(
    id: SettingsIds.waveformDisplayMode,
    section: SettingsSection.waveform,
    panel: SettingsPanelIds.waveformDisplay,
    name: (l) => l.settingsWaveformDisplayMode,
    description: (l) => l.settingsWaveformDisplayDescription,
    terms: [(l) => l.settingsWaveformDisplayTitle],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.waveformShaping,
    section: SettingsSection.waveform,
    panel: SettingsPanelIds.waveformShaping,
    name: (l) => l.settingsWaveformShapingTitle,
    description: (l) => l.settingsWaveformShapingDescription,
    terms: [(l) => l.settingsWaveformShapingEnable],
  ),

  SettingsCatalogEntry(
    id: SettingsIds.audioResampler,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioEngine,
    name: (l) => l.settingsAudioResamplerQuality,
    terms: [
      (l) => l.settingsAudioEngineTitle,
      (l) => l.settingsAudioEngineDescription,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioBufferSize,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioEngine,
    name: (l) => l.settingsAudioBufferSize,
    description: (l) => l.settingsAudioBufferSizeHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioMasterBus,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioMaster,
    name: (l) => l.settingsAudioMasterBus,
    description: (l) => l.settingsAudioMasterBusDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioDevice,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioMaster,
    name: (l) => l.settingsAudioDevice,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioSampleRate,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioMaster,
    name: (l) => l.settingsAudioSampleRate,
    description: (l) => l.settingsAudioSampleRateHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioChannelMode,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioMaster,
    name: (l) => l.settingsAudioChannelMode,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioChannels,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioMaster,
    name: (l) => l.settingsAudioChannels,
    terms: [
      (l) => l.settingsAudioLeftChannel,
      (l) => l.settingsAudioRightChannel,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioPreviewBus,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioPreview,
    name: (l) => l.settingsAudioPreviewBusTitle,
    description: (l) => l.settingsAudioPreviewBusDescription,
    terms: [(l) => l.settingsAudioPreviewBus],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioPreviewDevice,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioPreview,
    name: (l) => l.settingsAudioDevice,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioPreviewSampleRate,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioPreview,
    name: (l) => l.settingsAudioSampleRate,
    description: (l) => l.settingsAudioSampleRateHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioPreviewChannelMode,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioPreview,
    name: (l) => l.settingsAudioChannelMode,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.audioPreviewChannels,
    section: SettingsSection.audio,
    panel: SettingsPanelIds.audioPreview,
    name: (l) => l.settingsAudioChannels,
    terms: [
      (l) => l.settingsAudioLeftChannel,
      (l) => l.settingsAudioRightChannel,
    ],
  ),

  SettingsCatalogEntry(
    id: SettingsIds.controllersMappings,
    section: SettingsSection.controllers,
    panel: SettingsPanelIds.controllersMappings,
    name: (l) => l.settingsControllersMappingsTitle,
    description: (l) => l.settingsControllersMappingsDescription,
    terms: [(l) => l.settingsControllersAudio],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.controllersMidiPorts,
    section: SettingsSection.controllers,
    panel: SettingsPanelIds.controllersMidiPorts,
    name: (l) => l.settingsControllersMidiPortsTitle,
    description: (l) => l.settingsControllersMidiPortsDescription,
  ),

  SettingsCatalogEntry(
    id: SettingsIds.libraryFileTags,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryTags,
    name: (l) => l.settingsLibraryTagWriteBackTitle,
    description: (l) => l.settingsLibraryTagWriteBackDescription,
    terms: [(l) => l.settingsLibraryTagWriteBackTitle],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryKey,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryKey,
    name: (l) => l.settingsLibraryMusicalKeyTitle,
    description: (l) => l.settingsLibraryMusicalKeyDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryKeyDisplay,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryKey,
    name: (l) => l.settingsLibraryKeyDisplayMode,
    terms: [
      (l) => l.settingsLibraryKeyDisplayMusicalSubtitle,
      (l) => l.settingsLibraryKeyDisplayCamelotSubtitle,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryKeyColor,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryKey,
    name: (l) => l.settingsLibraryKeyColorMode,
    terms: [
      (l) => l.settingsLibraryKeyColorOffSubtitle,
      (l) => l.settingsLibraryKeyColorAbsoluteSubtitle,
      (l) => l.settingsLibraryKeyColorHarmonicSubtitle,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryList,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryList,
    name: (l) => l.settingsLibraryListTitle,
    description: (l) => l.settingsLibraryListDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryDimPlayed,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryList,
    name: (l) => l.settingsLibraryDimPlayedTracks,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryTrackLayout,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryList,
    name: (l) => l.settingsLibraryTrackRowLayout,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryVisibleFields,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryVisibleFields,
    name: (l) => l.settingsLibraryVisibleFields,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryStems,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryStems,
    name: (l) => l.settingsLibraryStemsTitle,
    description: (l) => l.settingsLibraryStemsDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryStemModel,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryStems,
    name: (l) => l.settingsLibraryStemModel,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryStemOverlap,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryStems,
    name: (l) => l.settingsLibraryStemOverlap,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.libraryStemFormat,
    section: SettingsSection.library,
    panel: SettingsPanelIds.libraryStems,
    name: (l) => l.settingsLibraryStemFormat,
  ),

  SettingsCatalogEntry(
    id: SettingsIds.analysisQuality,
    section: SettingsSection.analysis,
    panel: SettingsPanelIds.analysisQuality,
    name: (l) => l.settingsLibraryAnalysisQuality,
    description: (l) => l.settingsLibraryAnalysisDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.analysisCue,
    section: SettingsSection.analysis,
    panel: SettingsPanelIds.analysisCue,
    name: (l) => l.settingsAnalysisCueTitle,
    description: (l) => l.settingsAnalysisCueDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.analysisCueThreshold,
    section: SettingsSection.analysis,
    panel: SettingsPanelIds.analysisCue,
    name: (l) => l.settingsAnalysisCueThreshold,
    description: (l) => l.settingsAnalysisCueThresholdHint,
  ),

  SettingsCatalogEntry(
    id: SettingsIds.sessionHistory,
    section: SettingsSection.session,
    panel: SettingsPanelIds.sessionHistory,
    name: (l) => l.settingsSessionHistoryTitle,
    description: (l) => l.settingsSessionHistoryDescription,
    terms: [(l) => l.settingsSessionRecordHistory],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.sessionIdleTimeout,
    section: SettingsSection.session,
    panel: SettingsPanelIds.sessionHistory,
    name: (l) => l.settingsSessionIdleTimeout,
    description: (l) => l.settingsSessionIdleTimeoutHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.sessionMinPlay,
    section: SettingsSection.session,
    panel: SettingsPanelIds.sessionHistory,
    name: (l) => l.settingsSessionMinPlayDuration,
    description: (l) => l.settingsSessionMinPlayDurationHint,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.sessionMinDeckVolume,
    section: SettingsSection.session,
    panel: SettingsPanelIds.sessionHistory,
    name: (l) => l.settingsSessionMinDeckVolume,
  ),

  SettingsCatalogEntry(
    id: SettingsIds.storageOverview,
    section: SettingsSection.storage,
    panel: SettingsPanelIds.storageOverview,
    name: (l) => l.settingsStorageOverviewTitle,
    description: (l) => l.settingsStorageDescription,
    terms: [(l) => l.settingsStorageMixarStorage],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.storageStemCache,
    section: SettingsSection.storage,
    panel: SettingsPanelIds.storageOverview,
    name: (l) => l.settingsStorageStemCache,
    terms: [
      (l) => l.settingsStorageSyncStemTitle,
      (l) => l.settingsStorageClearStemTitle,
      (l) => l.settingsStorageSyncStemsTerm,
      (l) => l.settingsStorageClearCacheTerm,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.storageStemModel,
    section: SettingsSection.storage,
    panel: SettingsPanelIds.storageOverview,
    name: (l) => l.settingsStorageStemModel,
    terms: [
      (l) => l.settingsStorageClearModelTitle,
      (l) => l.settingsStorageClearCacheTerm,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.storageWaveform,
    section: SettingsSection.storage,
    panel: SettingsPanelIds.storageOverview,
    name: (l) => l.settingsStorageWaveform,
    terms: [
      (l) => l.settingsStorageClearWaveformTitle,
      (l) => l.settingsStorageClearCacheTerm,
    ],
  ),
  SettingsCatalogEntry(
    id: SettingsIds.storageTrackMetadata,
    section: SettingsSection.storage,
    panel: SettingsPanelIds.storageOverview,
    name: (l) => l.settingsStorageTrackMetadata,
  ),

  SettingsCatalogEntry(
    id: SettingsIds.integrationsMixxx,
    section: SettingsSection.integrations,
    panel: SettingsPanelIds.integrationsMixxx,
    name: (l) => l.mixxxImportTitle,
    description: (l) => l.mixxxImportDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.integrationsRekordbox,
    section: SettingsSection.integrations,
    panel: SettingsPanelIds.integrationsRekordbox,
    name: (l) => l.rekordboxImportTitle,
    description: (l) => l.rekordboxImportDescription,
  ),
  SettingsCatalogEntry(
    id: SettingsIds.integrationsCurves,
    section: SettingsSection.integrations,
    panel: SettingsPanelIds.integrationsCurves,
    name: (l) => l.curvesImportExportTitle,
    description: (l) => l.curvesImportExportDescription,
  ),
];

final Map<String, SettingsCatalogEntry> _catalogById = {
  for (final entry in settingsCatalog) entry.id: entry,
};

final Map<String, List<SettingsCatalogEntry>> _catalogByPanel = () {
  final map = <String, List<SettingsCatalogEntry>>{};
  for (final entry in settingsCatalog) {
    map.putIfAbsent(entry.panel, () => []).add(entry);
  }
  return map;
}();

SettingsCatalogEntry settingsEntry(String id) {
  final entry = _catalogById[id];
  if (entry == null) {
    throw StateError('Unknown settings catalog entry: $id');
  }
  return entry;
}

List<SettingsCatalogEntry> settingsPanelEntries(String panel) =>
    List.unmodifiable(_catalogByPanel[panel] ?? const []);

List<SettingsCatalogEntry> settingsSectionEntries(SettingsSection section) => [
  for (final entry in settingsCatalog)
    if (entry.section == section) entry,
];

extension SettingsSectionLabel on SettingsSection {
  String label(AppLocalizations l10n) => switch (this) {
    SettingsSection.ui => l10n.settingsSectionUi,
    SettingsSection.layout => l10n.settingsSectionLayout,
    SettingsSection.audio => l10n.settingsSectionAudio,
    SettingsSection.mixer => l10n.settingsSectionMixer,
    SettingsSection.curves => l10n.settingsSectionCurves,
    SettingsSection.waveform => l10n.settingsSectionWaveform,
    SettingsSection.deck => l10n.settingsSectionDeck,
    SettingsSection.library => l10n.settingsSectionLibrary,
    SettingsSection.analysis => l10n.settingsSectionAnalysis,
    SettingsSection.integrations => l10n.settingsSectionIntegrations,
    SettingsSection.storage => l10n.settingsSectionStorage,
    SettingsSection.session => l10n.settingsSectionSession,
    SettingsSection.controllers => l10n.settingsSectionControllers,
    SettingsSection.privacy => l10n.settingsSectionPrivacy,
  };

  /// One-line summary shown under the section title, also used by the sidebar
  /// search so a query like "midi" finds Controllers.
  String description(AppLocalizations l10n) => switch (this) {
    SettingsSection.ui => l10n.settingsUiDescription,
    SettingsSection.layout => l10n.settingsLayoutDescription,
    SettingsSection.audio => l10n.settingsAudioDescription,
    SettingsSection.mixer => l10n.settingsMixerDescription,
    SettingsSection.curves => l10n.settingsCurvesDescription,
    SettingsSection.waveform => l10n.settingsWaveformDescription,
    SettingsSection.deck => l10n.settingsDeckDescription,
    SettingsSection.library => l10n.settingsLibraryDescription,
    SettingsSection.analysis => l10n.settingsAnalysisDescription,
    SettingsSection.integrations => l10n.settingsIntegrationsDescription,
    SettingsSection.storage => l10n.settingsStorageDescription,
    SettingsSection.session => l10n.settingsSessionDescription,
    SettingsSection.controllers => l10n.settingsControllersDescription,
    SettingsSection.privacy => l10n.settingsPrivacyDescription,
  };

  /// Whether the section's own label, description, or enum name matches.
  bool matchesSectionSearch(String foldedQuery, AppLocalizations l10n) =>
      settingsSearchMatches(
        '${label(l10n)} ${description(l10n)} $name',
        foldedQuery,
      );
}

/// Sections shown in Settings. The curve editor is intentionally absent until
/// the dedicated editor ships.
const List<SettingsSection> kSettingsSections = [
  SettingsSection.ui,
  SettingsSection.layout,
  SettingsSection.audio,
  SettingsSection.mixer,
  SettingsSection.waveform,
  SettingsSection.deck,
  SettingsSection.library,
  SettingsSection.analysis,
  SettingsSection.integrations,
  SettingsSection.storage,
  SettingsSection.session,
  SettingsSection.controllers,
  SettingsSection.privacy,
];

/// Groups in the Settings menu, in display order.
///
/// [SettingsSection.curves] is deliberately absent for the same reason it is
/// absent from [kSettingsSections].
enum SettingsSectionGroup {
  general([
    SettingsSection.ui,
    SettingsSection.layout,
    SettingsSection.privacy,
  ]),
  playing([
    SettingsSection.deck,
    SettingsSection.mixer,
    SettingsSection.waveform,
  ]),
  soundDevices([SettingsSection.audio, SettingsSection.controllers]),
  music([
    SettingsSection.library,
    SettingsSection.analysis,
    SettingsSection.session,
    SettingsSection.storage,
    SettingsSection.integrations,
  ]);

  const new(this.sections);

  final List<SettingsSection> sections;

  String label(AppLocalizations l10n) => switch (this) {
    SettingsSectionGroup.general => l10n.settingsMenuGroupGeneral,
    SettingsSectionGroup.playing => l10n.settingsMenuGroupPlaying,
    SettingsSectionGroup.soundDevices => l10n.settingsMenuGroupSoundDevices,
    SettingsSectionGroup.music => l10n.settingsMenuGroupMusic,
  };
}

/// [kSettingsSections] narrowed to those satisfying [test].
///
/// Shared by every match tier in [searchSettings] so a new fallback stays a
/// one-line addition instead of another copy of the filter-and-return shape.
List<SettingsSection> _filterSections(
  bool Function(SettingsSection section) test,
) => [
  for (final section in kSettingsSections)
    if (test(section)) section,
];

/// Search results for the Settings title-bar query.
@immutable
class SettingsSearchSectionResult {
  const new({
    required this.section,
    required this.visibleEntryIds,
    required this.matchedEntryIds,
  });

  final SettingsSection section;

  /// Catalog rows rendered for this section, including a topic shown as
  /// context for an option match.
  final Set<String> visibleEntryIds;

  /// Catalog rows that matched and are counted. A topic shown only as context
  /// for a matching option is absent here.
  final Set<String> matchedEntryIds;

  int get count => matchedEntryIds.length;
}

@immutable
class SettingsSearchResults {
  const new({required this.query, required this.sections});

  final String query;
  final List<SettingsSearchSectionResult> sections;

  bool get isEmpty => sections.isEmpty;
  int get count => sections.fold(0, (total, result) => total + result.count);
}

/// Resolves [query] against the settings catalog in preference order:
/// section metadata, row names, row descriptions/terms, then fuzzy sections.
///
/// [availableEntryIds] excludes catalog rows whose panel condition is currently
/// false (for example extra sampler banks with two decks), so counts and menu
/// numbers match the rows that will actually render. Every match carries the
/// catalog rows to render and the rows to count, so the results page, menu
/// counts and header count agree by construction.
SettingsSearchResults searchSettings(
  String query,
  AppLocalizations l10n, {
  Set<String>? availableEntryIds,
}) {
  final trimmed = query.trim();
  final needle = foldSettingsSearchText(trimmed);
  if (needle.isEmpty) {
    return const SettingsSearchResults(query: '', sections: []);
  }
  bool available(String id) =>
      availableEntryIds == null || availableEntryIds.contains(id);

  final bySection = _filterSections(
    (section) => section.matchesSectionSearch(needle, l10n),
  );
  if (bySection.isNotEmpty) {
    return SettingsSearchResults(
      query: trimmed,
      sections: _wholeSections(bySection, available),
    );
  }

  final nameMatches = [
    for (final entry in settingsCatalog)
      if (available(entry.id) &&
          settingsSearchMatches(entry.nameOf(l10n), needle))
        entry,
  ];
  if (nameMatches.isNotEmpty) {
    return SettingsSearchResults(
      query: trimmed,
      sections: _sectionsForEntries(nameMatches, available),
    );
  }

  final detailMatches = [
    for (final entry in settingsCatalog)
      if (available(entry.id) && _entryDetailMatches(entry, needle, l10n))
        entry,
  ];
  if (detailMatches.isNotEmpty) {
    return SettingsSearchResults(
      query: trimmed,
      sections: _sectionsForEntries(detailMatches, available),
    );
  }

  // An exact name of a row the current draft does not build is a known miss,
  // not a trigger for typo-fuzzy matching a near-identical sibling row.
  final unavailableExactName = settingsCatalog.any(
    (entry) =>
        !available(entry.id) &&
        foldSettingsSearchText(entry.nameOf(l10n)) == needle,
  );
  if (unavailableExactName) {
    return SettingsSearchResults(query: trimmed, sections: const []);
  }

  final fuzzy = _fuzzyMatchingSections(needle, l10n, available);
  return SettingsSearchResults(
    query: trimmed,
    sections: _wholeSections(fuzzy, available),
  );
}

bool _entryDetailMatches(
  SettingsCatalogEntry entry,
  String needle,
  AppLocalizations l10n,
) {
  if (entry.descriptionOf(l10n) case final description
      when description.isNotEmpty &&
          settingsSearchMatches(description, needle)) {
    return true;
  }
  return entry
      .termsOf(l10n)
      .any((term) => term.isNotEmpty && settingsSearchMatches(term, needle));
}

List<SettingsSearchSectionResult> _wholeSections(
  Iterable<SettingsSection> sections,
  bool Function(String entryId) available,
) {
  final results = <SettingsSearchSectionResult>[];
  for (final section in sections) {
    final result = _wholeSection(section, available);
    if (result != null) {
      results.add(result);
    }
  }
  return results;
}

SettingsSearchSectionResult? _wholeSection(
  SettingsSection section,
  bool Function(String entryId) available,
) {
  final ids = {
    for (final entry in settingsSectionEntries(section))
      if (available(entry.id)) entry.id,
  };
  if (ids.isEmpty) {
    return null;
  }
  return SettingsSearchSectionResult(
    section: section,
    visibleEntryIds: Set.unmodifiable(ids),
    matchedEntryIds: Set.unmodifiable(ids),
  );
}

/// Builds per-section visibility sets from matched catalog entries.
///
/// A matching topic opens its whole panel and counts its available options. A
/// matching option brings its topic row as context and counts only the match.
List<SettingsSearchSectionResult> _sectionsForEntries(
  List<SettingsCatalogEntry> matched,
  bool Function(String entryId) available,
) {
  final results = <SettingsSearchSectionResult>[];
  for (final section in kSettingsSections) {
    final sectionMatches = [
      for (final entry in matched)
        if (entry.section == section) entry,
    ];
    if (sectionMatches.isEmpty) {
      continue;
    }
    final byPanel = <String, List<SettingsCatalogEntry>>{};
    for (final entry in sectionMatches) {
      byPanel.putIfAbsent(entry.panel, () => []).add(entry);
    }
    final visible = <String>{};
    final counted = <String>{};
    for (final MapEntry(key: panel, value: entries) in byPanel.entries) {
      final panelEntries = settingsPanelEntries(panel);
      if (panelEntries.isEmpty) {
        for (final entry in entries) {
          if (available(entry.id)) {
            visible.add(entry.id);
            counted.add(entry.id);
          }
        }
        continue;
      }
      final topic = panelEntries.first;
      final availablePanelEntries = [
        for (final entry in panelEntries)
          if (available(entry.id)) entry,
      ];
      if (entries.any((entry) => entry.id == topic.id)) {
        for (final entry in availablePanelEntries) {
          visible.add(entry.id);
          counted.add(entry.id);
        }
      } else {
        if (available(topic.id)) {
          visible.add(topic.id);
        }
        for (final entry in entries) {
          if (available(entry.id)) {
            visible.add(entry.id);
            counted.add(entry.id);
          }
        }
      }
    }
    if (counted.isEmpty) {
      continue;
    }
    results.add(
      SettingsSearchSectionResult(
        section: section,
        visibleEntryIds: Set.unmodifiable(visible),
        matchedEntryIds: Set.unmodifiable(counted),
      ),
    );
  }
  return results;
}

/// Typo-tolerant fallback: Jaro-Winkler scores the query against section
/// labels and the terms of currently available catalog rows, returning the
/// best matches above [settingsSearchFuzzyThreshold] in descending score order.
List<SettingsSection> _fuzzyMatchingSections(
  String needle,
  AppLocalizations l10n,
  bool Function(String entryId) available,
) {
  final scored = <(SettingsSection, double)>[];
  for (final section in kSettingsSections) {
    final score = settingsSearchFuzzyScore(needle, [
      section.label(l10n),
      section.name,
      for (final entry in settingsSectionEntries(section))
        if (available(entry.id)) ...[
          entry.nameOf(l10n),
          if (entry.descriptionOf(l10n).isNotEmpty) entry.descriptionOf(l10n),
          ...entry.termsOf(l10n),
        ],
    ]);
    if (score >= settingsSearchFuzzyThreshold) {
      scored.add((section, score));
    }
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final entry in scored) entry.$1];
}
