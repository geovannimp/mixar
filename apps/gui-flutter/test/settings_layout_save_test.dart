import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';

import 'support/fake_engine_transport.dart';
import 'support/fake_library_transport.dart';
import 'support/fake_settings_transport.dart';

/// Widget-backed save harness: a [WidgetRef] plus a fake settings host and an
/// engine provider that counts every read, so a view-only save can prove it
/// never touched the engine.
class _Harness {
  new(this.baseline) : settings = FakeSettingsTransport(baseline);

  final AppSettings baseline;
  final FakeSettingsTransport settings;
  int engineReads = 0;
  late WidgetRef ref;

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsTransportProvider.overrideWith((_) async => settings),
          appSettingsProvider.overrideWith((_) async => baseline),
          engineTransportProvider.overrideWith((_) async {
            engineReads++;
            return null;
          }),
        ],
        child: Consumer(
          builder: (context, widgetRef, _) {
            ref = widgetRef;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pump();
  }
}

class _RecordingLibrary extends FakeLibraryTransport {
  final List<
    ({
      LibraryAnalysisDurationSetting analysisDuration,
      String stemsFormat,
      String stemsModel,
      String stemsScnetOverlap,
      bool tagWriteBack,
    })
  >
  applied = [];

  @override
  Future<void> applyLibrarySettings({
    required LibraryAnalysisDurationSetting analysisDuration,
    required String stemsFormat,
    required String stemsModel,
    required String stemsScnetOverlap,
    required bool tagWriteBack,
  }) async {
    applied.add((
      analysisDuration: analysisDuration,
      stemsFormat: stemsFormat,
      stemsModel: stemsModel,
      stemsScnetOverlap: stemsScnetOverlap,
      tagWriteBack: tagWriteBack,
    ));
  }
}

class _RunningFakeEngine extends FakeEngineTransport {
  int restarts = 0;

  @override
  Future<bool> isRunning() async => true;

  @override
  Future<void> restartFromSettings() async {
    restarts++;
  }
}

/// A [WidgetRef] from a scope that exists only for the ref; unmounting it is
/// what makes later reads throw, as they do on a disposed page.
Future<WidgetRef> pumpCapturedRef(WidgetTester tester) async {
  late WidgetRef ref;
  await tester.pumpWidget(
    ProviderScope(
      child: Consumer(
        builder: (context, widgetRef, _) {
          ref = widgetRef;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return ref;
}

void main() {
  testWidgets('saving a waveform position does not restart the engine', (
    tester,
  ) async {
    final harness = _Harness(defaultAppSettings());
    await harness.pump(tester);

    final result = await saveAppSettings(
      harness.ref,
      copyAppSettings(
        harness.baseline,
        waveformPosition: WaveformPositionSetting.middleHorizontal,
      ),
    );

    expect(
      result.saved.waveformPosition,
      WaveformPositionSetting.middleHorizontal,
    );
    expect(
      harness.settings.stored.waveformPosition,
      WaveformPositionSetting.middleHorizontal,
    );
    expect(
      harness.engineReads,
      0,
      reason: 'a layout move must not restart audio',
    );
  });

  testWidgets('saving panel visibility and the drawer stays view-only', (
    tester,
  ) async {
    final harness = _Harness(defaultAppSettings());
    await harness.pump(tester);

    final result = await saveAppSettings(
      harness.ref,
      copyAppSettings(
        harness.baseline,
        showMixer: false,
        showFxBar: false,
        showCrossfader: false,
        libraryDrawerEnabled: true,
        libraryDrawerSide: LibraryDrawerSideSetting.left,
        mixerMeters: MixerMetersSetting.none,
      ),
    );

    expect(result.saved.showMixer, isFalse);
    expect(result.saved.showFxBar, isFalse);
    expect(result.saved.showCrossfader, isFalse);
    expect(harness.settings.stored.libraryDrawerEnabled, isTrue);
    expect(harness.settings.stored.mixerMeters, MixerMetersSetting.none);
    expect(
      harness.engineReads,
      0,
      reason: 'a cosmetic save must not restart audio',
    );
  });

  testWidgets('finishing setup does not restart the engine', (tester) async {
    final harness = _Harness(defaultAppSettings());
    await harness.pump(tester);

    final result = await saveAppSettings(
      harness.ref,
      copyAppSettings(harness.baseline, onboardingCompleted: true),
    );

    expect(result.saved.onboardingCompleted, isTrue);
    expect(harness.settings.stored.onboardingCompleted, isTrue);
    expect(
      harness.engineReads,
      0,
      reason: 'setup completion is not an audio change',
    );
  });

  testWidgets(
    'changing only SCNet overlap applies library settings without engine restart',
    (tester) async {
      final baseline = copyAppSettings(
        defaultAppSettings(),
        stemsModel: 'scnet_int8_v1',
        stemsScnetOverlap: '75',
      );
      final settings = FakeSettingsTransport(baseline);
      final library = _RecordingLibrary();
      final engine = _RunningFakeEngine();
      var engineReads = 0;
      late WidgetRef ref;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsTransportProvider.overrideWith((_) async => settings),
            appSettingsProvider.overrideWith((_) async => baseline),
            libraryTransportProvider.overrideWith((_) async => library),
            engineTransportProvider.overrideWith((_) async {
              engineReads++;
              return engine;
            }),
          ],
          child: Consumer(
            builder: (context, widgetRef, _) {
              ref = widgetRef;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pump();

      final result = await saveAppSettings(
        ref,
        copyAppSettings(baseline, stemsScnetOverlap: '50'),
      );
      expect(result.applyError, isNull);
      expect(result.saved.stemsScnetOverlap, '50');
      expect(settings.stored.stemsScnetOverlap, '50');
      expect(library.applied, hasLength(1));
      final call = library.applied.single;
      expect(call.stemsScnetOverlap, '50');
      expect(call.stemsFormat, baseline.stemsFormat);
      expect(call.stemsModel, baseline.stemsModel);
      expect(call.tagWriteBack, baseline.tagWriteBack);
      expect(engine.restarts, 0);
      expect(
        engineReads,
        0,
        reason: 'overlap-only save must not touch the engine',
      );

      final audioResult = await saveAppSettings(
        ref,
        copyAppSettings(settings.stored, bufferSize: 1024),
      );
      expect(audioResult.applyError, isNull);
      expect(engine.restarts, 1);
      expect(engineReads, greaterThan(0));
    },
  );

  testWidgets('a save outlives the widget that started it', (tester) async {
    // The setup page's scope dies the moment its save swaps `home` for the
    // mixer, so the apply path has to run on a container captured earlier.
    final ref = await pumpCapturedRef(tester);
    // Unmount: any read from `ref` now throws, exactly like the dead page.
    await tester.pumpWidget(const SizedBox.shrink());

    final settings = FakeSettingsTransport(defaultAppSettings());
    final library = FakeLibraryTransport();
    final container = ProviderContainer(
      overrides: [
        settingsTransportProvider.overrideWith((_) async => settings),
        libraryTransportProvider.overrideWith((_) async => library),
        engineTransportProvider.overrideWith((_) async => null),
      ],
    );
    addTearDown(container.dispose);

    // Not view-only: history settings go through the apply path.
    final result = await saveAppSettings(
      ref,
      copyAppSettings(
        defaultAppSettings(),
        onboardingCompleted: true,
        historyEnabled: false,
      ),
      container: container,
    );

    expect(settings.stored.onboardingCompleted, isTrue);
    expect(result.applyError, isNull, reason: 'the apply path must run');
  });
}
