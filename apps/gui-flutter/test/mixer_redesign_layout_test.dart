import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/screens/mixer_page.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/library_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_strip.dart';
import 'package:gui_flutter/widgets/mixer/waveform_section.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/collection_tracks_override.dart';
import 'support/double_tap.dart';
import 'support/mixar_material_app.dart';

class _TestSettings extends Notifier<AppSettings> {
  @override
  AppSettings build() => defaultAppSettings();

  void set(AppSettings value) => state = value;
}

final _testSettingsProvider = NotifierProvider<_TestSettings, AppSettings>(
  _TestSettings.new,
);

void main() {
  const collection = LibraryCollectionSummary(
    id: 'c1',
    name: 'samples',
    kind: 'folder',
    path: '/tmp/samples',
    trackCount: 0,
  );

  Future<void> pumpMixer(
    WidgetTester tester,
    AppSettings settings, {
    Size size = const Size(1200, 800),
    MixarThemeData? theme,
  }) async {
    final resolvedTheme = theme ?? MixarThemeData.dark();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionsProvider.overrideWith((ref) async => [collection]),
          overrideCollectionTracksValue(const []),
          historySessionsProvider.overrideWith((ref) async => const []),
          historyCanResumeProvider.overrideWith((ref) async => false),
          historySettingsBootstrapProvider.overrideWith((ref) {}),
          librarySettingsBootstrapProvider.overrideWith((ref) {}),
          appSettingsProvider.overrideWith((ref) async => settings),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(resolvedTheme),
          builder: mixarMaterialAppBuilder(resolvedTheme),
          home: const Scaffold(body: MixerPage()),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('four decks use the narrow mixer only below 1280 content width', (
    tester,
  ) async {
    final settings = copyAppSettings(defaultAppSettings(), numDecks: 4);

    await pumpMixer(tester, settings, size: const Size(1280, 800));
    final wide = find.byType(MixerStrip);
    expect(wide, findsOneWidget);
    expect(tester.getSize(wide).width, MixerPaneMetrics.mixerWidthFour);
    expect(
      tester.getSize(find.byKey(const ValueKey('mixer-eq-0'))).width,
      MixerPaneMetrics.eqColumnWidthFour,
    );

    await pumpMixer(tester, settings, size: const Size(1279, 800));
    final narrow = find.byType(MixerStrip);
    expect(narrow, findsOneWidget);
    expect(tester.getSize(narrow).width, MixerPaneMetrics.mixerWidthFourNarrow);
    expect(
      tester.getSize(find.byKey(const ValueKey('mixer-eq-0'))).width,
      MixerPaneMetrics.eqColumnWidthFourNarrow,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('mixer-volume-0'))).width,
      MixerPaneMetrics.volumeColumnWidthFourNarrow,
    );
  });

  testWidgets('two-deck crossfader height equals the Cue/Play area', (
    tester,
  ) async {
    await pumpMixer(tester, defaultAppSettings(), size: const Size(1641, 1016));
    final deck = tester.getRect(find.byKey(const ValueKey('deck-0')));
    final transportDivider = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('deck-0')),
        matching: find.byKey(
          const ValueKey('deck-performance-transport-divider'),
        ),
      ),
    );
    final crossfader = tester.getRect(find.byType(CrossfaderPanel));
    expect(deck.bottom - transportDivider.top, crossfader.height);
    expect(crossfader.height, MixerPaneMetrics.crossfaderHeightTwo);
    expect(
      MixerPaneMetrics.crossfaderHeightTwo,
      MixerPaneMetrics.deckTransportAreaTwo,
    );
  });

  testWidgets('narrow two-deck crossfader matches the 50px transport block', (
    tester,
  ) async {
    await pumpMixer(tester, defaultAppSettings(), size: const Size(1024, 800));
    final deck = find.byKey(const ValueKey('deck-0'));
    final divider = find.descendant(
      of: deck,
      matching: find.byKey(
        const ValueKey('deck-performance-transport-divider'),
      ),
    );
    final deckRect = tester.getRect(deck);
    final dividerRect = tester.getRect(divider);
    final crossfader = tester.getRect(find.byType(CrossfaderPanel));
    expect(
      MixerPaneMetrics.deckTransportAreaNarrow,
      MixerPaneMetrics.crossfaderHeightTwoNarrow,
    );
    expect(deckRect.bottom - dividerRect.top, closeTo(50, 0.01));
    expect(crossfader.height, closeTo(50, 0.01));

    // Buttons and fader stay centred and fit inside the 50px band.
    final assignA = find.byKey(const ValueKey('crossfader-assign-a'));
    final assignB = find.byKey(const ValueKey('crossfader-assign-b'));
    for (final assign in [assignA, assignB]) {
      expect(tester.getSize(assign), const Size(44, 44));
      expect(
        tester.getRect(assign).center.dy,
        closeTo(crossfader.center.dy, 0.01),
      );
      expect(tester.getRect(assign).top, greaterThanOrEqualTo(crossfader.top));
    }
    final fader = tester.getRect(
      find.descendant(
        of: find.byType(CrossfaderPanel),
        matching: find.byWidgetPredicate(
          (w) =>
              w is FaderSlider && w.orientation == FaderOrientation.horizontal,
        ),
      ),
    );
    expect(fader.height, 34);
    expect(fader.center.dy, closeTo(crossfader.center.dy, 0.01));
    expect(fader.top, greaterThan(crossfader.top));
    expect(fader.bottom, lessThan(crossfader.bottom));

    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow centre-waveform crossfader also matches the 50px band', (
    tester,
  ) async {
    await pumpMixer(
      tester,
      copyAppSettings(
        defaultAppSettings(),
        waveformPosition: WaveformPositionSetting.middleHorizontal,
        showMixer: false,
        libraryDrawerEnabled: true,
      ),
      size: const Size(932, 430),
    );
    expect(
      tester.getRect(find.byType(CrossfaderPanel)).height,
      closeTo(50, 0.01),
    );
    expect(find.byKey(const ValueKey('crossfader-rule')), findsOneWidget);
    final deck = find.byKey(const ValueKey('deck-0'));
    final divider = find.descendant(
      of: deck,
      matching: find.byKey(
        const ValueKey('deck-performance-transport-divider'),
      ),
    );
    expect(
      tester.getRect(deck).bottom - tester.getRect(divider).top,
      closeTo(50, 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('waveform/deck and deck/library strips omit the mixer line', (
    tester,
  ) async {
    await pumpMixer(tester, defaultAppSettings());
    final theme = MixarThemeData.dark();
    final mixer = tester.getRect(find.byType(MixerStrip));
    final row = tester.getRect(find.byKey(const ValueKey('mixer-content-row')));

    for (final key in ['mixer-divider-top', 'mixer-divider-bottom']) {
      final strip = tester.getRect(find.byKey(ValueKey(key)));
      expect(strip.height, MixerPaneMetrics.dividerStrip);
      expect(strip.width, row.width);
      final background = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(background.color, theme.colors.secondary);

      final bottomLeft = tester.getRect(
        find.byKey(
          ValueKey('$key-line-${key.endsWith('top') ? 'bottom' : 'top'}-left'),
        ),
      );
      final bottomRight = tester.getRect(
        find.byKey(
          ValueKey('$key-line-${key.endsWith('top') ? 'bottom' : 'top'}-right'),
        ),
      );
      expect(bottomLeft.left, strip.left);
      expect(bottomLeft.right, closeTo(mixer.left, 0.01));
      expect(bottomRight.left, closeTo(mixer.right, 0.01));
      expect(bottomRight.right, strip.right);
    }

    // The far edge of each strip still carries its full-width line.
    expect(
      tester
          .getRect(find.byKey(const ValueKey('mixer-divider-top-line-top')))
          .width,
      row.width,
    );
    expect(
      tester
          .getRect(
            find.byKey(const ValueKey('mixer-divider-bottom-line-bottom')),
          )
          .width,
      row.width,
    );
  });

  testWidgets('divider drag is 1:1 and clamps floors with a hidden top slot', (
    tester,
  ) async {
    await pumpMixer(
      tester,
      copyAppSettings(defaultAppSettings(), showWaveform: false),
    );
    final content = find.byKey(const ValueKey('mixer-slot-mixer.content'));
    final bottom = find.byKey(const ValueKey('mixer-slot-mixer.bottom'));
    expect(tester.getRect(content).height, closeTo(410, 0.01));
    expect(tester.getRect(bottom).height, closeTo(385, 0.01));

    await tester.drag(
      find.byKey(const ValueKey('mixer-divider-bottom')),
      const Offset(0, 40),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(content).height, closeTo(450, 0.01));
    expect(tester.getRect(bottom).height, closeTo(345, 0.01));

    await tester.drag(
      find.byKey(const ValueKey('mixer-divider-bottom')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(content).height,
      closeTo(MixerPaneMetrics.contentFloorTwo, 0.01),
    );
    expect(tester.getRect(bottom).height, closeTo(495, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('outer divider strips resize the waveform and library panes', (
    tester,
  ) async {
    await pumpMixer(tester, defaultAppSettings());
    final contentTopBefore = tester
        .getRect(find.byKey(const ValueKey('mixer-content-row')))
        .top;

    await tester.drag(
      find.byKey(const ValueKey('mixer-divider-top')),
      const Offset(0, 40),
    );
    await tester.pumpAndSettle();
    final contentTopAfter = tester
        .getRect(find.byKey(const ValueKey('mixer-content-row')))
        .top;
    expect(contentTopAfter, greaterThan(contentTopBefore + 20));

    final libraryBefore = tester.getSize(find.byType(LibraryPanel)).height;
    await tester.drag(
      find.byKey(const ValueKey('mixer-divider-bottom')),
      const Offset(0, -30),
    );
    await tester.pumpAndSettle();
    final libraryAfter = tester.getSize(find.byType(LibraryPanel)).height;
    expect(libraryAfter, greaterThan(libraryBefore + 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('four stacked decks split 278 / 5 / 277 at content 560', (
    tester,
  ) async {
    await pumpMixer(
      tester,
      copyAppSettings(defaultAppSettings(), numDecks: 4),
      size: const Size(1641, 1016),
    );
    final top = tester.getRect(find.byKey(const ValueKey('deck-0')));
    final bottom = tester.getRect(find.byKey(const ValueKey('deck-2')));
    final strip = tester.getRect(find.byKey(const ValueKey('deck-split-0')));
    expect(top.height, closeTo(278, 0.01));
    expect(strip.height, MixerPaneMetrics.dividerStrip);
    expect(bottom.height, closeTo(277, 0.01));
    expect(strip.top, top.bottom);
    expect(bottom.top, strip.bottom);

    final theme = MixarThemeData.dark();
    final background = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byKey(const ValueKey('deck-split-0')),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(background.color, theme.colors.secondary);
    expect(
      tester.getRect(find.byKey(const ValueKey('deck-split-0-line-top'))).width,
      top.width,
    );
    expect(
      tester
          .getRect(find.byKey(const ValueKey('deck-split-0-line-bottom')))
          .width,
      top.width,
    );
  });

  testWidgets('deck cards paint the 1px border on their mixer edge', (
    tester,
  ) async {
    await pumpMixer(tester, defaultAppSettings());
    final theme = MixarThemeData.dark();
    final left = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('deck-border-0')),
    );
    final right = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('deck-border-1')),
    );
    final leftBorder = (left.decoration as BoxDecoration).border! as Border;
    final rightBorder = (right.decoration as BoxDecoration).border! as Border;
    expect(leftBorder.right.color, theme.colors.border);
    expect(leftBorder.right.width, 1);
    expect(leftBorder.left, BorderSide.none);
    expect(rightBorder.left.color, theme.colors.border);
    expect(rightBorder.left.width, 1);
    expect(rightBorder.right, BorderSide.none);
    final deckA = tester.getRect(find.byKey(const ValueKey('deck-0')));
    final mixer = tester.getRect(find.byType(MixerStrip));
    expect(deckA.right, mixer.left, reason: 'border overlays the deck edge');
  });

  testWidgets('mixed deck pair borders stop at the deck strip', (tester) async {
    await pumpMixer(
      tester,
      copyAppSettings(defaultAppSettings(), numDecks: 4),
      size: const Size(1641, 1016),
    );
    final topBorder = tester.getRect(
      find.byKey(const ValueKey('deck-border-0')),
    );
    final bottomBorder = tester.getRect(
      find.byKey(const ValueKey('deck-border-2')),
    );
    final strip = tester.getRect(find.byKey(const ValueKey('deck-split-0')));
    expect(topBorder.bottom, strip.top);
    expect(bottomBorder.top, strip.bottom);
  });

  testWidgets('crossfader keeps its top line under centre waveforms', (
    tester,
  ) async {
    await pumpMixer(
      tester,
      copyAppSettings(
        defaultAppSettings(),
        waveformPosition: WaveformPositionSetting.middleHorizontal,
        showMixer: false,
      ),
    );
    expect(find.byKey(const ValueKey('crossfader-rule')), findsOneWidget);
    final panel = tester.getRect(find.byType(CrossfaderPanel));
    expect(panel.height, MixerPaneMetrics.crossfaderHeightTwoNarrow);
    expect(
      tester.getRect(find.byKey(const ValueKey('crossfader-rule'))).top,
      panel.top,
    );
    expect(find.byType(WaveformSection), findsOneWidget);
  });

  testWidgets('the mixer strip fills dark and light secondary surfaces', (
    tester,
  ) async {
    for (final theme in [MixarThemeData.dark(), MixarThemeData.light()]) {
      await pumpMixer(tester, defaultAppSettings(), theme: theme);
      final mixer = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byType(MixerStrip),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(mixer.color, theme.colors.secondary);
      final crossfader = find.byType(FaderSlider);
      expect(crossfader, findsWidgets);
    }
  });
  testWidgets('unrelated settings changes do not rebuild MixerPage', (
    tester,
  ) async {
    const size = Size(1200, 800);
    final theme = MixarThemeData.dark();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionsProvider.overrideWith((ref) async => [collection]),
          overrideCollectionTracksValue(const []),
          historySessionsProvider.overrideWith((ref) async => const []),
          historyCanResumeProvider.overrideWith((ref) async => false),
          historySettingsBootstrapProvider.overrideWith((ref) {}),
          librarySettingsBootstrapProvider.overrideWith((ref) {}),
          appSettingsProvider.overrideWith(
            (ref) => ref.watch(_testSettingsProvider),
          ),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: const Scaffold(body: MixerPage()),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MixerPage)),
    );

    var mixerPageBuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is MixerPage) {
        mixerPageBuilds++;
      }
      previous?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    container
        .read(_testSettingsProvider.notifier)
        .set(copyAppSettings(defaultAppSettings(), showTooltips: false));
    await tester.pump();
    expect(mixerPageBuilds, 0, reason: 'tooltips are not layout settings');

    container
        .read(_testSettingsProvider.notifier)
        .set(copyAppSettings(defaultAppSettings(), showMixer: false));
    await tester.pumpAndSettle();
    expect(mixerPageBuilds, greaterThan(0));
    expect(find.byType(MixerStrip), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('bottom-waveform divider drag and reset keep the library floor', (
    tester,
  ) async {
    final settings = copyAppSettings(
      defaultAppSettings(),
      waveformPosition: WaveformPositionSetting.bottom,
    );
    final floor =
        MixerPaneMetrics.bandDefault +
        MixerPaneMetrics.dividerLine +
        MixerPaneMetrics.libraryMin;
    for (final size in const [Size(1024, 768), Size(1280, 800)]) {
      await pumpMixer(tester, settings, size: size);
      expect(tester.takeException(), isNull, reason: 'initial $size');
      final bottom = find.byKey(const ValueKey('mixer-slot-mixer.bottom'));
      final divider = find.byKey(const ValueKey('mixer-divider-bottom'));
      final initialBottom = tester.getRect(bottom).height;
      expect(initialBottom, greaterThanOrEqualTo(floor));

      await tester.drag(divider, const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(tester.getRect(bottom).height, closeTo(floor, 0.01));
      expect(
        tester.getRect(find.byType(LibraryPanel)).height,
        greaterThanOrEqualTo(MixerPaneMetrics.libraryMin),
      );
      expect(tester.takeException(), isNull);

      await doubleTapAt(tester, tester.getCenter(divider));
      expect(tester.getRect(bottom).height, closeTo(initialBottom, 0.01));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('lower-deck options menus stay on-screen in four-deck layouts', (
    tester,
  ) async {
    final settings = copyAppSettings(defaultAppSettings(), numDecks: 4);
    for (final size in const [Size(1024, 768), Size(1280, 800)]) {
      await pumpMixer(tester, settings, size: size);
      for (final deckId in const [2, 3]) {
        final deck = find.byKey(ValueKey('deck-$deckId'));
        final button = find.descendant(
          of: deck,
          matching: find.byKey(const ValueKey('deck-options-button')),
        );
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();

        final menu = find.byKey(const ValueKey('deck-options-menu'));
        expect(menu, findsOneWidget);
        final menuRect = tester.getRect(menu);
        expect(menuRect.left, greaterThanOrEqualTo(0));
        expect(menuRect.top, greaterThanOrEqualTo(0));
        expect(menuRect.right, lessThanOrEqualTo(size.width));
        expect(menuRect.bottom, lessThanOrEqualTo(size.height));
        for (final label in const [
          'Master',
          'Quantize',
          'Slip',
          'Stem EQ',
          'FX',
          'Key lock',
        ]) {
          final row = find.byKey(ValueKey('deck-menu-row-$label'));
          expect(row, findsOneWidget);
          final rect = tester.getRect(row);
          expect(rect.top, greaterThanOrEqualTo(menuRect.top));
          expect(rect.bottom, lessThanOrEqualTo(menuRect.bottom + 0.01));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
        }
        expect(tester.takeException(), isNull);

        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(menu, findsNothing);
      }
    }
  });
}
