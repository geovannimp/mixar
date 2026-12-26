import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';

/// Catalog entries the panels build for [draft].
///
/// Search counts rows that actually render, so catalog entries whose panel
/// condition is currently false are excluded before matching: extra deck
/// sampler banks, SCNet overlap unless the SCNet stem model is selected, and
/// the Layout crossfader row when neither the mixer nor a centered waveform
/// gives it a home.
Set<String> availableSettingsEntryIds(AppSettings draft) {
  final available = {for (final entry in settingsCatalog) entry.id};

  if (draft.numDecks < 1) {
    available.remove(SettingsIds.deckSamplerBankA);
  }
  if (draft.numDecks < 2) {
    available.remove(SettingsIds.deckSamplerBankB);
  }
  if (draft.numDecks < 3) {
    available.remove(SettingsIds.deckSamplerBankC);
  }
  if (draft.numDecks < 4) {
    available.remove(SettingsIds.deckSamplerBankD);
  }

  final stemsModel = kStemModels.contains(draft.stemsModel)
      ? draft.stemsModel
      : kDefaultStemModel;
  if (stemsModel != 'scnet_int8_v1') {
    available.remove(SettingsIds.libraryStemOverlap);
  }

  final centeredWaveform =
      draft.showWaveform &&
      (draft.waveformPosition == WaveformPositionSetting.middleHorizontal ||
          draft.waveformPosition == WaveformPositionSetting.middleVertical);
  if (!draft.showMixer && !centeredWaveform) {
    available.remove(SettingsIds.layoutCrossfader);
  }

  return Set.unmodifiable(available);
}
