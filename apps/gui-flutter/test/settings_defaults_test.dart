import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';

void main() {
  test('equal collection contents are not dirty', () {
    final baseline = defaultAppSettings();
    final restored = copyAppSettings(
      baseline,
      deckDefaultSamplerBankId: List<String?>.from(
        baseline.deckDefaultSamplerBankId,
      ),
      tempoRangeSteps: Float32List.fromList(baseline.tempoRangeSteps),
    );
    expect(appSettingsDirty(baseline, restored), isFalse);
  });

  test('an equal curve library copy is not dirty', () {
    CurveLibrarySpec library({double endY = 0}) => CurveLibrarySpec(
      groups: [
        CurveGroupSpec(
          id: 'mine',
          displayName: 'Mine',
          curves: [
            CurveSpecSpec(
              points: [
                const CurvePointSpec(x: 0, y: 1),
                CurvePointSpec(x: 1, y: endY),
              ],
              segments: [
                const CurveSegmentSpec(
                  kind: CurveSegmentKind.linear,
                  rate: 0,
                  c1X: 0,
                  c1Y: 0,
                  c2X: 0,
                  c2Y: 0,
                ),
              ],
            ),
          ],
        ),
      ],
      sets: const [],
    );
    final baseline = defaultAppSettings();
    final saved = copyAppSettings(baseline, curveLibrary: library());
    final restored = copyAppSettings(saved, curveLibrary: library());
    expect(
      appSettingsDirty(restored, saved),
      isFalse,
      reason: 'a re-created but identical library is not a change',
    );
    expect(
      appSettingsDirty(
        copyAppSettings(saved, curveLibrary: library(endY: 1)),
        saved,
      ),
      isTrue,
    );
  });

  test('a bus channel mode alone enables saving settings', () {
    final baseline = defaultAppSettings();
    final bus = baseline.masterBus;
    final toggled = copyAppSettings(
      baseline,
      masterBus: BusRouteSettings(
        deviceId: bus.deviceId,
        leftChannel: bus.leftChannel,
        rightChannel: bus.rightChannel,
        mode: BusChannelMode.mono,
        sampleRate: bus.sampleRate,
      ),
    );
    expect(appSettingsDirty(toggled, baseline), isTrue);
  });

  test('four-deck profile preserves four sampler assignments and is dirty', () {
    final baseline = defaultAppSettings();
    final fourDecks = copyAppSettings(
      baseline,
      numDecks: 4,
      deckDefaultSamplerBankId: ['a', null, 'c', 'd'],
    );
    final normalized = normalizeAppSettings(fourDecks);

    expect(normalized.numDecks, 4);
    expect(normalized.deckDefaultSamplerBankId, ['a', null, 'c', 'd']);
    expect(appSettingsDirty(normalized, baseline), isTrue);
  });

  test('unsupported deck counts normalize to two decks', () {
    final baseline = defaultAppSettings();
    final threeDecks = copyAppSettings(
      baseline,
      numDecks: 3,
      deckDefaultSamplerBankId: ['a', null, 'c'],
    );
    final normalized = normalizeAppSettings(threeDecks);

    expect(normalized.numDecks, 2);
    expect(normalized.deckDefaultSamplerBankId, ['a', null]);
    expect(appSettingsDirty(normalized, baseline), isTrue);
  });

  test('end-of-track warning is on by default and dirty when toggled', () {
    final baseline = defaultAppSettings();
    expect(baseline.trackEndWarning, isTrue);
    expect(baseline.trackEndWarningSecs, kDefaultTrackEndWarningSecs);
    expect(kDefaultTrackEndWarningSecs, 30);

    final off = copyAppSettings(baseline, trackEndWarning: false);
    expect(appSettingsDirty(off, baseline), isTrue);
    expect(normalizeAppSettings(off).trackEndWarning, isFalse);

    expect(
      appSettingsDirty(
        copyAppSettings(baseline, trackEndWarningSecs: 45),
        baseline,
      ),
      isTrue,
    );
  });

  test('end-of-track warning window clamps to the 5..60 s range', () {
    final baseline = defaultAppSettings();

    expect(
      normalizeAppSettings(copyAppSettings(baseline, trackEndWarningSecs: 600))
          .trackEndWarningSecs,
      kMaxTrackEndWarningSecs,
    );
    expect(
      normalizeAppSettings(copyAppSettings(baseline, trackEndWarningSecs: 0))
          .trackEndWarningSecs,
      kMinTrackEndWarningSecs,
    );
    expect(kMinTrackEndWarningSecs, 5);
  });

  test('row density defaults comfortable and is dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.libraryRowDensity, LibraryRowDensitySetting.comfortable);
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          libraryRowDensity: LibraryRowDensitySetting.compact,
        ),
        baseline,
      ),
      isTrue,
    );
  });
  test('analytics settings default off and changes are dirty', () {
    final baseline = defaultAppSettings();
    expect(baseline.analyticsEnabled, isFalse);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, analyticsEnabled: true),
        baseline,
      ),
      isTrue,
    );
  });

  test("row fields default to today's pills and are dirty when changed", () {
    final baseline = defaultAppSettings();
    expect(baseline.libraryRowFields, kDefaultLibraryRowFields);
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          libraryRowFields: const [
            LibraryRowFieldSetting.album,
            LibraryRowFieldSetting.isrc,
          ],
        ),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          libraryRowFields: List<LibraryRowFieldSetting>.from(
            kDefaultLibraryRowFields,
          ),
        ),
        baseline,
      ),
      isFalse,
      reason: 'the same fields in the same order are not a change',
    );
  });

  test('normalizeAppSettings keeps the saved field order', () {
    const saved = [LibraryRowFieldSetting.isrc, LibraryRowFieldSetting.album];
    expect(
      normalizeAppSettings(
        copyAppSettings(defaultAppSettings(), libraryRowFields: saved),
      ).libraryRowFields,
      saved,
    );
  });

  test('normalizeAppSettings drops duplicate row fields', () {
    expect(
      normalizeAppSettings(
        copyAppSettings(
          defaultAppSettings(),
          libraryRowFields: const [
            LibraryRowFieldSetting.bpm,
            LibraryRowFieldSetting.album,
            LibraryRowFieldSetting.bpm,
          ],
        ),
      ).libraryRowFields,
      const [LibraryRowFieldSetting.bpm, LibraryRowFieldSetting.album],
    );
  });

  test('row fields can all be hidden', () {
    final empty = copyAppSettings(
      defaultAppSettings(),
      libraryRowFields: const [],
    );
    expect(normalizeAppSettings(empty).libraryRowFields, isEmpty);
  });

  test('normalizeAppSettings keeps the saved row density', () {
    final compact = copyAppSettings(
      defaultAppSettings(),
      libraryRowDensity: LibraryRowDensitySetting.compact,
    );
    expect(
      normalizeAppSettings(compact).libraryRowDensity,
      LibraryRowDensitySetting.compact,
    );
  });

  test('row density maps to the layout the list renders', () {
    expect(
      libraryRowDensityFromSettings(LibraryRowDensitySetting.comfortable),
      LibraryRowDensity.comfortable,
    );
    expect(
      libraryRowDensityFromSettings(LibraryRowDensitySetting.compact),
      LibraryRowDensity.compact,
    );
    expect(
      libraryRowDensityFromSettings(LibraryRowDensitySetting.cards),
      LibraryRowDensity.cards,
    );
    expect(LibraryRowDensity.compact.other, LibraryRowDensity.comfortable);
    expect(LibraryRowDensity.comfortable.other, LibraryRowDensity.compact);
    expect(LibraryRowDensity.cards.other, LibraryRowDensity.comfortable);
    expect(
      effectiveLibraryRowDensity(LibraryRowDensity.cards, cardsOffered: false),
      LibraryRowDensity.comfortable,
    );
    expect(
      effectiveLibraryRowDensity(LibraryRowDensity.cards, cardsOffered: true),
      LibraryRowDensity.cards,
    );
    expect(LibraryRowDensity.comfortable.heightFor(narrow: false), 56);
    expect(LibraryRowDensity.comfortable.heightFor(narrow: true), 72);
    expect(LibraryRowDensity.compact.heightFor(narrow: true), 48);
    expect(LibraryRowDensity.cards.heightFor(narrow: false), 64);
  });

  test('trusted controller edits are dirty', () {
    final baseline = defaultAppSettings();
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          trustedControllerDeviceIds: ['pioneer.ddj-400'],
        ),
        baseline,
      ),
      isTrue,
    );
  });

  test('showTooltips edits are dirty', () {
    final baseline = defaultAppSettings();
    expect(baseline.showTooltips, isTrue);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, showTooltips: false),
        baseline,
      ),
      isTrue,
    );
  });

  test('stemsFormat defaults opus and dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.stemsFormat, 'opus');
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, stemsFormat: 'flac'),
        baseline,
      ),
      isTrue,
    );
  });

  test('stemsModel defaults HTDemucs and dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.stemsModel, kDefaultStemModel);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, stemsModel: 'scnet_int8_v1'),
        baseline,
      ),
      isTrue,
    );
    expect(
      normalizeAppSettings(copyAppSettings(baseline, stemsModel: 'not-a-model'))
          .stemsModel,
      kDefaultStemModel,
    );
  });

  test('stemsScnetOverlap defaults high and normalizes unknown values', () {
    final baseline = defaultAppSettings();
    expect(kStemsScnetOverlaps, ['75', '50']);
    expect(kDefaultStemsScnetOverlap, '75');
    expect(baseline.stemsScnetOverlap, '75');

    final fast = copyAppSettings(baseline, stemsScnetOverlap: '50');
    expect(fast.stemsScnetOverlap, '50');
    expect(normalizeAppSettings(fast).stemsScnetOverlap, '50');
    expect(
      normalizeAppSettings(
        copyAppSettings(baseline, stemsScnetOverlap: 'garbage'),
      ).stemsScnetOverlap,
      '75',
    );
    expect(
      normalizeAppSettings(copyAppSettings(baseline, stemsScnetOverlap: ''))
          .stemsScnetOverlap,
      '75',
    );
    expect(appSettingsDirty(fast, baseline), isTrue);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, stemsScnetOverlap: '75'),
        baseline,
      ),
      isFalse,
    );
  });

  test('tagWriteBack defaults off and is dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.tagWriteBack, isFalse);
    expect(
      appSettingsDirty(copyAppSettings(baseline, tagWriteBack: true), baseline),
      isTrue,
    );
  });

  test('selectStyle defaults auto and is dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.selectStyle, SelectStyleSetting.auto);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, selectStyle: SelectStyleSetting.mobile),
        baseline,
      ),
      isTrue,
    );
  });

  test('uiLanguage defaults system and dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.uiLanguage, UiLanguageSetting.system);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, uiLanguage: UiLanguageSetting.ptBr),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, uiLanguage: UiLanguageSetting.system),
        baseline,
      ),
      isFalse,
    );
  });

  test('theme defaults system and is dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.theme, ThemeSetting.system);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, theme: ThemeSetting.light),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, theme: ThemeSetting.system),
        baseline,
      ),
      isFalse,
    );
  });

  test('waveform gain/EQ shaping defaults on and is dirty when off', () {
    final baseline = defaultAppSettings();
    expect(baseline.waveformGainEqShaping, isTrue);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, waveformGainEqShaping: false),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, waveformGainEqShaping: true),
        baseline,
      ),
      isFalse,
    );
  });

  test('accent palette defaults teal and is dirty only when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.accentPalette, AccentPaletteSetting.teal);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, accentPalette: AccentPaletteSetting.violet),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, accentPalette: AccentPaletteSetting.teal),
        baseline,
      ),
      isFalse,
    );
  });

  test(
    'library drawer defaults off at the bottom and is dirty when changed',
    () {
      final baseline = defaultAppSettings();
      expect(baseline.libraryDrawerEnabled, isFalse);
      expect(baseline.libraryDrawerSide, LibraryDrawerSideSetting.bottom);
      expect(
        appSettingsDirty(
          copyAppSettings(baseline, libraryDrawerEnabled: true),
          baseline,
        ),
        isTrue,
      );
      expect(
        appSettingsDirty(
          copyAppSettings(
            baseline,
            libraryDrawerSide: LibraryDrawerSideSetting.left,
          ),
          baseline,
        ),
        isTrue,
      );
      expect(
        appSettingsDirty(
          copyAppSettings(
            baseline,
            libraryDrawerEnabled: false,
            libraryDrawerSide: LibraryDrawerSideSetting.bottom,
          ),
          baseline,
        ),
        isFalse,
      );
    },
  );

  test('vinyl brake stop secs dirty check tolerates the f32 boundary', () {
    // The host reports stop secs as Rust f32 widened to double; the deck panel
    // stepper drafts on the 2-decimal grid. Both display "0.55 s".
    final baseline = copyAppSettings(
      defaultAppSettings(),
      vinylBrakeStopSecs: Float32List.fromList([0.55])[0],
    );
    final draft = copyAppSettings(
      baseline,
      vinylBrakeStopSecs: double.parse(0.55.toStringAsFixed(2)),
    );
    expect(
      baseline.vinylBrakeStopSecs,
      isNot(draft.vinylBrakeStopSecs),
      reason: 'representations must really differ or the tolerance is vacuous',
    );
    expect(appSettingsDirty(draft, baseline), isFalse);
  });

  test('vinyl brake stop secs still flags a real change', () {
    final baseline = copyAppSettings(defaultAppSettings());
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, vinylBrakeStopSecs: 1.25),
        baseline,
      ),
      isTrue,
    );
  });

  test('fader start defaults off and is dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.faderStartEnabled, isFalse);
    expect(baseline.faderStartThresholdPct, 5);
    expect(baseline.faderStartOnNonZero, FaderStartOnNonZeroSetting.play);
    expect(baseline.faderStartOnZero, FaderStartOnZeroSetting.pauseAndCue);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, faderStartEnabled: true),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, faderStartThresholdPct: 10),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          faderStartOnNonZero: FaderStartOnNonZeroSetting.togglePlay,
        ),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          faderStartOnZero: FaderStartOnZeroSetting.nothing,
        ),
        baseline,
      ),
      isTrue,
    );
  });

  test('copyAppSettings carries all four fader start fields', () {
    final baseline = defaultAppSettings();
    final copy = copyAppSettings(
      baseline,
      faderStartEnabled: true,
      faderStartThresholdPct: 12,
      faderStartOnNonZero: FaderStartOnNonZeroSetting.togglePlay,
      faderStartOnZero: FaderStartOnZeroSetting.nothing,
    );
    expect(copy.faderStartEnabled, isTrue);
    expect(copy.faderStartThresholdPct, 12);
    expect(copy.faderStartOnNonZero, FaderStartOnNonZeroSetting.togglePlay);
    expect(copy.faderStartOnZero, FaderStartOnZeroSetting.nothing);
  });

  test('waveform position defaults top and is dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.waveformPosition, WaveformPositionSetting.top);
    expect(appSettingsDirty(baseline, copyAppSettings(baseline)), isFalse);
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          waveformPosition: WaveformPositionSetting.middleHorizontal,
        ),
        baseline,
      ),
      isTrue,
    );
  });

  test('the waveform is shown by default and hiding it is dirty', () {
    final baseline = defaultAppSettings();
    expect(baseline.showWaveform, isTrue);
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, showWaveform: false),
        baseline,
      ),
      isTrue,
    );
  });

  test('layout panels default visible and are dirty when changed', () {
    final baseline = defaultAppSettings();
    expect(baseline.showMixer, isTrue);
    expect(baseline.showFxBar, isTrue);
    expect(baseline.showCrossfader, isTrue);
    for (final draft in [
      copyAppSettings(baseline, showMixer: false),
      copyAppSettings(baseline, showFxBar: false),
      copyAppSettings(baseline, showCrossfader: false),
    ]) {
      expect(appSettingsDirty(draft, baseline), isTrue);
    }
    // The decks are not a toggle, so no deck-row flag is carried.
    expect(copyAppSettings(baseline, showMixer: false).numDecks, 2);
  });

  test('effectiveSelectStyle maps auto from isDesktopWindow', () {
    addTearDown(() => debugOverrideDesktopWindow = null);

    debugOverrideDesktopWindow = true;
    expect(
      effectiveSelectStyle(SelectStyleSetting.auto),
      SelectStyleSetting.desktop,
    );
    expect(
      effectiveSelectStyle(SelectStyleSetting.mobile),
      SelectStyleSetting.mobile,
    );

    debugOverrideDesktopWindow = false;
    expect(
      effectiveSelectStyle(SelectStyleSetting.auto),
      SelectStyleSetting.mobile,
    );
    expect(
      effectiveSelectStyle(SelectStyleSetting.desktop),
      SelectStyleSetting.desktop,
    );
  });

  test('crossfader curve defaults to equal power with no flags', () {
    final baseline = defaultAppSettings();
    expect(baseline.defaultCrossfaderCurve, 'constant_power');
    expect(baseline.defaultTempoCurve, 'linear');
    expect(baseline.defaultFxLevelCurve, 'linear');
    expect(baseline.crossfaderBehavior.hamster, isFalse);
    expect(baseline.crossfaderBehavior.disabled, isFalse);
    expect(baseline.curveLibrary.groups, isEmpty);
    expect(baseline.curveLibrary.sets, isEmpty);
    // Mirrors `bus_api::CROSSFADER_CURVE_CYCLE` on the Rust side.
    expect(kCrossfaderCurvePresets, ['constant_power', 'linear', 'fast_cut']);
  });

  test('curve and behavior edits are dirty', () {
    final baseline = defaultAppSettings();
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, defaultCrossfaderCurve: 'linear'),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, defaultTempoCurve: 'taper'),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(baseline, defaultFxLevelCurve: 'taper'),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(
        copyAppSettings(
          baseline,
          crossfaderBehavior: const CrossfaderBehaviorSetting(
            disabled: false,
            hamster: true,
          ),
        ),
        baseline,
      ),
      isTrue,
    );
  });
  test('auto cue defaults on and a threshold edit is dirty', () {
    final baseline = defaultAppSettings();
    expect(baseline.autoCue, isTrue);
    expect(baseline.cueThresholdDb, kDefaultCueThresholdDb);
    expect(
      appSettingsDirty(
        baseline,
        copyAppSettings(baseline, cueThresholdDb: -48),
      ),
      isTrue,
    );
    expect(
      appSettingsDirty(baseline, copyAppSettings(baseline, autoCue: false)),
      isTrue,
    );
  });

  test('an out-of-range cue threshold normalizes to the floor', () {
    final normalized = normalizeAppSettings(
      copyAppSettings(defaultAppSettings(), cueThresholdDb: -200),
    );
    expect(normalized.cueThresholdDb, kMinCueThresholdDb);
  });

  test('changed count matches dirty and counts one per changed setting', () {
    final baseline = defaultAppSettings();
    expect(appSettingsChangedCount(baseline, baseline), 0);
    expect(appSettingsChangedCount(copyAppSettings(baseline), baseline), 0);

    expect(
      appSettingsChangedCount(
        copyAppSettings(baseline, theme: ThemeSetting.light),
        baseline,
      ),
      1,
    );
    expect(
      appSettingsChangedCount(
        copyAppSettings(
          baseline,
          theme: ThemeSetting.light,
          accentPalette: AccentPaletteSetting.blue,
        ),
        baseline,
      ),
      2,
    );
    expect(
      appSettingsChangedCount(
        copyAppSettings(baseline, bufferSize: 1024),
        baseline,
      ),
      1,
    );
  });

  test('restart predicate excludes view-only settings and keeps the rest', () {
    final baseline = defaultAppSettings();
    final viewOnly = [
      copyAppSettings(baseline, theme: ThemeSetting.light),
      copyAppSettings(baseline, accentPalette: AccentPaletteSetting.blue),
      copyAppSettings(baseline, analyticsEnabled: true),
      copyAppSettings(baseline, onboardingCompleted: true),
      copyAppSettings(
        baseline,
        waveformPosition: WaveformPositionSetting.middleHorizontal,
      ),
      copyAppSettings(baseline, showMixer: false),
      copyAppSettings(baseline, showFxBar: false),
      copyAppSettings(baseline, showCrossfader: false),
      copyAppSettings(baseline, libraryDrawerEnabled: true),
      copyAppSettings(
        baseline,
        libraryDrawerSide: LibraryDrawerSideSetting.left,
      ),
      copyAppSettings(baseline, mixerMeters: MixerMetersSetting.none),
      copyAppSettings(baseline, trackEndWarning: false),
      copyAppSettings(baseline, autoCue: false),
      copyAppSettings(baseline, cueThresholdDb: -48),
      copyAppSettings(baseline, stemsScnetOverlap: '50'),
    ];
    for (final draft in viewOnly) {
      expect(
        appSettingsSaveRestartsEngine(draft, baseline),
        isFalse,
        reason: 'view-only edit must not warn about a restart',
      );
    }

    expect(
      appSettingsSaveRestartsEngine(
        copyAppSettings(baseline, bufferSize: 1024),
        baseline,
      ),
      isTrue,
    );
    expect(
      appSettingsSaveRestartsEngine(
        copyAppSettings(baseline, showTooltips: false),
        baseline,
      ),
      isTrue,
    );
  });
}
