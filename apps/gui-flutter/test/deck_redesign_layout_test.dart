import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/theme/app_typography.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_cover.dart';
import 'package:gui_flutter/widgets/mixer/deck_cue_button.dart';
import 'package:gui_flutter/widgets/mixer/deck_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_tempo_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_track_info.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/waveform/overview_strip.dart';
import 'package:gui_flutter/widgets/shell/m_tab_bar.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'support/fake_engine_transport.dart';
import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

class _SnapshotEngineUi extends EngineUi {
  new(this.snapshot);

  final EngineUiSnapshot snapshot;

  @override
  EngineUiSnapshot build() => snapshot;
}

EngineUiSnapshot _restingSnapshot() => const EngineUiSnapshot(
  running: true,
  trackPaths: {},
  masterDeck: -1,
  quantize: {0: false, 1: false, 2: false, 3: false},
);

Future<List<String>> _pumpDeck(
  WidgetTester tester, {
  required Size size,
  int deckId = 0,
  DeckAccent accent = DeckAccent.a,
  EngineUiSnapshot? snapshot,
  MixarThemeData? theme,
  double textScale = 1.0,
}) async {
  debugOverrideDesktopWindow = false;
  addTearDown(() => debugOverrideDesktopWindow = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final errors = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(details.toString());
  try {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineUiProvider.overrideWith(
            () => _SnapshotEngineUi(snapshot ?? _restingSnapshot()),
          ),
          engineTransportProvider.overrideWith(
            (ref) async => FakeEngineTransport(),
          ),
          libraryTransportProvider.overrideWith(
            (ref) async => FakeLibraryTransport(),
          ),
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
          audioDevicesProvider.overrideWith((ref) async => const []),
          samplerBanksProvider.overrideWith((ref) async => const []),
          controllerTransportProvider.overrideWith((ref) async => null),
        ],
        child: mixarTestMaterialApp(
          theme: theme ?? MixarThemeData.dark(),
          home: Scaffold(
            body: DeckPanel(
              deckId: deckId,
              label: 'Deck ${String.fromCharCode(65 + deckId)}',
              accent: accent,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  } finally {
    FlutterError.onError = previous;
  }
  return errors;
}

Finder _playSurface([IconData icon = LucideIcons.play]) => find
    .ancestor(of: find.byIcon(icon), matching: find.byType(DecoratedBox))
    .first;

void main() {
  final layouts =
      <
        ({
          String name,
          Size size,
          DeckLayout layout,
          double titleHeight,
          double overviewHeight,
          double toolRailWidth,
          bool row,
          double tempoRailWidth,
          double tempoBarHeight,
        })
      >[
        (
          name: 'wide tall',
          size: const Size(582, 410),
          layout: const DeckLayout(wide: true, tall: true),
          titleHeight: 64,
          overviewHeight: 36,
          toolRailWidth: 48,
          row: true,
          tempoRailWidth: 88,
          tempoBarHeight: 0,
        ),
        (
          name: 'wide short',
          size: const Size(490, 280),
          layout: const DeckLayout(wide: true, tall: false),
          titleHeight: 44,
          overviewHeight: 28,
          toolRailWidth: 40,
          row: false,
          tempoRailWidth: 80,
          tempoBarHeight: 0,
        ),
        (
          name: 'narrow tall',
          size: const Size(306, 390),
          layout: const DeckLayout(wide: false, tall: true),
          titleHeight: 48,
          overviewHeight: 24,
          toolRailWidth: 40,
          row: true,
          tempoRailWidth: 0,
          tempoBarHeight: 40,
        ),
        (
          name: 'narrow short',
          size: const Size(300, 280),
          layout: const DeckLayout(wide: false, tall: false),
          titleHeight: 44,
          overviewHeight: 24,
          toolRailWidth: 34,
          row: false,
          tempoRailWidth: 0,
          tempoBarHeight: 36,
        ),
      ];

  for (final layout in layouts) {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        '${layout.name} layout at frame size scale $scale matches the table',
        (tester) async {
          final errors = await _pumpDeck(
            tester,
            size: layout.size,
            textScale: scale,
          );
          expect(errors, isEmpty, reason: errors.join('\n'));
          expect(tester.takeException(), isNull);

          final theme = MixarThemeData.dark();
          expect(
            tester.getSize(find.byType(DeckCover)),
            Size.square(layout.titleHeight),
          );
          expect(
            tester.getRect(find.byType(DeckTrackInfo)).height,
            layout.titleHeight + layout.overviewHeight,
          );
          expect(
            tester.getRect(find.byType(OverviewStrip)).height,
            layout.overviewHeight,
          );

          final tempo = find.byType(DeckTempoPanel);
          if (layout.layout.wide) {
            expect(tester.getRect(tempo).width, layout.tempoRailWidth);
            expect(tester.getRect(tempo).height, layout.size.height);
          } else {
            expect(tester.getRect(tempo).height, layout.tempoBarHeight);
            expect(tester.getRect(tempo).width, layout.size.width);
          }

          final toolRail = tester.getRect(find.byKey(kMTabBarKey));
          expect(toolRail.width, layout.toolRailWidth);

          final overviewRemaining = find.byKey(
            const ValueKey('deck-overview-remaining'),
          );
          expect(
            tester.getRect(overviewRemaining).width,
            layout.layout.wide ? 84 : 64,
          );
          if (layout.layout.wide) {
            final total = tester.getRect(
              find.byKey(const ValueKey('deck-overview-total')),
            );
            expect(total.width, 48);
            expect(
              total.right,
              closeTo(
                tester.getRect(find.byType(DeckTrackInfo)).right -
                    MixerPaneMetrics.deckOverviewTrailingInset,
                0.5,
              ),
              reason: 'total duration keeps clear of the deck edge',
            );
          } else {
            expect(
              find.byKey(const ValueKey('deck-overview-total')),
              findsNothing,
            );
          }

          final title = tester.widget<Text>(find.text('No track loaded'));
          expect(title.style!.fontSize, 16);
          expect(title.style!.fontWeight, FontWeight.w700);
          expect(title.style!.fontFamily, MixarFonts.spaceGrotesk);
          final artist = tester.widget<Text>(
            find.text('Drop a track or click the cover'),
          );
          expect(artist.style!.fontSize, 14);
          expect(artist.style!.color, theme.colors.mutedForeground);

          final cue = tester.getRect(find.byType(DeckCueButton));
          final play = tester.getRect(_playSurface());
          if (layout.row) {
            final rowHeight = layout.layout.wide ? 44 : 36;
            expect(cue.height, rowHeight);
            expect(play.height, rowHeight);
            expect(cue.top, play.top);
            expect(cue.width, greaterThan(cue.height * 1.5));
            final divider = tester.getRect(
              find.byKey(const ValueKey('deck-performance-transport-divider')),
            );
            expect(divider.center.dy, lessThan(cue.top));
          } else {
            final diameter = layout.layout.wide ? 64 : 68;
            expect(cue.width, diameter);
            expect(cue.height, diameter);
            expect(play.width, diameter);
            expect(cue.center.dx, closeTo(play.center.dx, 0.5));
            expect(play.top - cue.bottom, layout.layout.wide ? 6 : 8);
          }
          expect(
            tester.getRect(find.byType(DeckPerformancePanel)).left,
            greaterThanOrEqualTo(0),
          );
          expect(theme.colors.card, isNotNull);
        },
      );
    }
  }

  testWidgets('thresholds switch at exactly 480 wide and 340 tall', (
    tester,
  ) async {
    for (final scale in [1.0, 1.3]) {
      // Wide/narrow around 480.
      var errors = await _pumpDeck(
        tester,
        size: const Size(480, 360),
        textScale: scale,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(tester.getRect(find.byType(DeckTempoPanel)).width, 88);
      expect(tester.getRect(find.byType(DeckCover)).height, 64);
      expect(tester.getRect(find.byKey(kMTabBarKey)).width, 48);

      errors = await _pumpDeck(
        tester,
        size: const Size(479, 360),
        textScale: scale,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(tester.getRect(find.byType(DeckTempoPanel)).height, 40);
      expect(tester.getRect(find.byType(DeckCover)).height, 48);
      expect(tester.getRect(find.byKey(kMTabBarKey)).width, 40);

      // Tall/short around 340, wide.
      errors = await _pumpDeck(
        tester,
        size: const Size(500, 340),
        textScale: scale,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(tester.getRect(find.byType(DeckTempoPanel)).width, 88);
      expect(tester.getRect(find.byType(DeckCover)).height, 64);

      errors = await _pumpDeck(
        tester,
        size: const Size(500, 339),
        textScale: scale,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(tester.getRect(find.byType(DeckTempoPanel)).width, 80);
      expect(tester.getRect(find.byType(DeckCover)).height, 44);
      expect(tester.getRect(find.byKey(kMTabBarKey)).width, 40);

      // Tall/short around 340, narrow.
      errors = await _pumpDeck(
        tester,
        size: const Size(360, 340),
        textScale: scale,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(tester.getRect(find.byType(DeckCover)).height, 48);
      expect(tester.getRect(find.byType(DeckTempoPanel)).height, 40);
      expect(tester.getRect(find.byKey(kMTabBarKey)).width, 40);

      errors = await _pumpDeck(
        tester,
        size: const Size(360, 339),
        textScale: scale,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(tester.getRect(find.byType(DeckCover)).height, 44);
      expect(tester.getRect(find.byType(DeckTempoPanel)).height, 36);
      expect(tester.getRect(find.byKey(kMTabBarKey)).width, 34);
    }
  });

  testWidgets('wide title keeps at least 56 px at 480x340 and around it', (
    tester,
  ) async {
    for (final scale in [1.0, 1.3]) {
      for (final width in [480.0, 481.0, 500.0, 510.0]) {
        final errors = await _pumpDeck(
          tester,
          size: Size(width, 340),
          textScale: scale,
        );
        expect(errors, isEmpty, reason: errors.join('\n'));
        expect(
          tester.getRect(find.byKey(const ValueKey('deck-title-artist'))).width,
          greaterThanOrEqualTo(56),
          reason: 'wide title floor at ${width}x340 scale $scale',
        );
        expect(tester.getRect(find.byType(DeckCover)).height, 64);
      }
    }
  });

  testWidgets('decks B and D mirror the rails, tools and transport', (
    tester,
  ) async {
    for (final deckId in [1, 3]) {
      final accent = deckId == 1 ? DeckAccent.b : DeckAccent.d;
      // Wide tall: tempo rail on the mixer side (left), tool rail away (right).
      final errors = await _pumpDeck(
        tester,
        size: const Size(670, 410),
        deckId: deckId,
        accent: accent,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      final rail = tester.getRect(find.byType(DeckTempoPanel));
      final info = tester.getRect(find.byType(DeckTrackInfo));
      expect(rail.left, 0);
      expect(rail.width, 88);
      expect(info.left, 88);
      final panel = tester.getRect(find.byType(DeckPerformancePanel));
      final toolRail = tester.getRect(find.byKey(kMTabBarKey));
      expect(toolRail.center.dx, greaterThan(panel.center.dx));
      expect(toolRail.right, closeTo(panel.right, 0.5));

      // Title row and overview are not mirrored.
      final cover = tester.getRect(find.byType(DeckCover));
      expect(cover.left, closeTo(info.left, 0.5));
      final pill = tester.getRect(
        find.byKey(const ValueKey('deck-options-pill')),
      );
      expect(pill.center.dx, greaterThan(info.center.dx));
      expect(
        tester
            .getRect(find.byKey(const ValueKey('deck-overview-remaining')))
            .left,
        closeTo(info.left, 0.5),
      );

      // Wide short compact: round Cue/Play sit next to the tempo rail on the
      // mixer side, with Cue above Play.
      final compactErrors = await _pumpDeck(
        tester,
        size: const Size(670, 280),
        deckId: deckId,
        accent: accent,
      );
      expect(compactErrors, isEmpty, reason: compactErrors.join('\n'));
      final compactRail = tester.getRect(find.byType(DeckTempoPanel));
      final compactInfo = tester.getRect(find.byType(DeckTrackInfo));
      expect(compactRail.left, 0);
      expect(compactInfo.left, 80);
      final cue = tester.getRect(find.byType(DeckCueButton));
      final play = tester.getRect(_playSurface());
      expect(cue.left, closeTo(compactInfo.left + 8, 0.5));
      expect(cue.top, lessThan(play.top));
      final divider = tester.getRect(
        find.byKey(const ValueKey('deck-performance-transport-divider')),
      );
      expect(divider.center.dx, greaterThan(cue.right));

      // Narrow tall row: Play is nearer the mixer (left) for B/D; title and
      // overview stay unmirrored.
      final rowErrors = await _pumpDeck(
        tester,
        size: const Size(306, 390),
        deckId: deckId,
        accent: accent,
      );
      expect(rowErrors, isEmpty, reason: rowErrors.join('\n'));
      final rowCue = tester.getRect(find.byType(DeckCueButton));
      final rowPlay = tester.getRect(_playSurface());
      expect(rowPlay.center.dx, lessThan(rowCue.center.dx));
      final narrowInfo = tester.getRect(find.byType(DeckTrackInfo));
      expect(
        tester.getRect(find.byType(DeckCover)).left,
        closeTo(narrowInfo.left, 0.5),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('deck-options-button'))).right,
        lessThanOrEqualTo(narrowInfo.right),
      );
    }
  });

  testWidgets('decks A and C put the tempo rail right and Play on the right', (
    tester,
  ) async {
    for (final deckId in [0, 2]) {
      final accent = deckId == 0 ? DeckAccent.a : DeckAccent.c;
      final errors = await _pumpDeck(
        tester,
        size: const Size(670, 410),
        deckId: deckId,
        accent: accent,
      );
      expect(errors, isEmpty, reason: errors.join('\n'));
      final rail = tester.getRect(find.byType(DeckTempoPanel));
      expect(rail.right, 670);
      final panel = tester.getRect(find.byType(DeckPerformancePanel));
      final toolRail = tester.getRect(find.byKey(kMTabBarKey));
      expect(toolRail.center.dx, lessThan(panel.center.dx));
      expect(toolRail.left, closeTo(panel.left, 0.5));

      final compactErrors = await _pumpDeck(
        tester,
        size: const Size(670, 280),
        deckId: deckId,
        accent: accent,
      );
      expect(compactErrors, isEmpty, reason: compactErrors.join('\n'));
      final info = tester.getRect(find.byType(DeckTrackInfo));
      final cue = tester.getRect(find.byType(DeckCueButton));
      final play = tester.getRect(_playSurface());
      expect(cue.right, closeTo(info.right - 8, 0.5));
      expect(cue.top, lessThan(play.top));
    }
  });

  testWidgets('cue and play use the transport colour tokens', (tester) async {
    final theme = MixarThemeData.dark();
    await _pumpDeck(
      tester,
      size: const Size(306, 390),
      snapshot: const EngineUiSnapshot(
        running: true,
        trackPaths: {0: '/song.wav'},
        trackIds: {0: 't1'},
        durationMs: {0: 180000},
        playing: {0: false},
        masterDeck: -1,
        quantize: {0: false},
      ),
    );

    final cueText = tester.widget<Text>(
      find
          .descendant(
            of: find.byType(DeckCueButton),
            matching: find.text('Cue'),
          )
          .first,
    );
    expect(cueText.style!.color, theme.colors.cueOn);
    expect(cueText.style!.fontSize, 16);
    expect(cueText.style!.fontWeight, FontWeight.w600);
    final cueSurface = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(DeckCueButton),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final cueDecoration = cueSurface.decoration as BoxDecoration;
    expect(cueDecoration.color, theme.colors.secondary);
    expect(cueDecoration.border!.top.color, theme.colors.border);
    expect(cueDecoration.borderRadius, theme.style.borderRadius.pill);

    final stoppedPlaySurface = tester.widget<DecoratedBox>(_playSurface());
    final stoppedDecoration = stoppedPlaySurface.decoration as BoxDecoration;
    expect(stoppedDecoration.color, theme.colors.secondary);
    expect(stoppedDecoration.border!.top.color, theme.colors.border);
    final stoppedIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byType(DeckPanel),
            matching: find.byIcon(LucideIcons.play),
          )
          .first,
    );
    expect(stoppedIcon.size, 22);
    expect(stoppedIcon.color, theme.colors.foreground);

    await tester.pumpWidget(const SizedBox());
    await _pumpDeck(
      tester,
      size: const Size(306, 390),
      snapshot: const EngineUiSnapshot(
        running: true,
        trackPaths: {0: '/song.wav'},
        trackIds: {0: 't1'},
        durationMs: {0: 180000},
        playing: {0: true},
        masterDeck: -1,
        quantize: {0: false},
      ),
    );
    final playingSurface = tester.widget<DecoratedBox>(
      _playSurface(LucideIcons.pause),
    );
    final playingDecoration = playingSurface.decoration as BoxDecoration;
    expect(playingDecoration.color, theme.colors.primaryTint);
    expect(playingDecoration.border, isNull);
    final pauseIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byType(DeckPanel),
            matching: find.byIcon(LucideIcons.pause),
          )
          .first,
    );
    expect(pauseIcon.size, 22);
    expect(pauseIcon.color, theme.colors.primary);
  });

  testWidgets('play hover brightens its border and icon', (tester) async {
    final theme = MixarThemeData.dark();
    await _pumpDeck(
      tester,
      size: const Size(306, 390),
      snapshot: const EngineUiSnapshot(
        running: true,
        trackPaths: {0: '/song.wav'},
        trackIds: {0: 't1'},
        durationMs: {0: 180000},
        playing: {0: false},
        masterDeck: -1,
        quantize: {0: false},
      ),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    final playFinder = _playSurface();
    await mouse.moveTo(tester.getCenter(playFinder));
    await tester.pumpAndSettle();

    final hoveredDecoration =
        tester.widget<DecoratedBox>(playFinder).decoration as BoxDecoration;
    expect(hoveredDecoration.border!.top.color, theme.colors.primary);
    final hoveredIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byType(DeckPanel),
            matching: find.byIcon(LucideIcons.play),
          )
          .first,
    );
    expect(hoveredIcon.color, theme.colors.primary);

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    final restingDecoration =
        tester.widget<DecoratedBox>(playFinder).decoration as BoxDecoration;
    expect(restingDecoration.border!.top.color, theme.colors.border);
    final restingIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byType(DeckPanel),
            matching: find.byIcon(LucideIcons.play),
          )
          .first,
    );
    expect(restingIcon.color, theme.colors.foreground);
  });

  testWidgets('play press brightens its border and icon', (tester) async {
    final theme = MixarThemeData.dark();
    await _pumpDeck(
      tester,
      size: const Size(306, 390),
      snapshot: const EngineUiSnapshot(
        running: true,
        trackPaths: {0: '/song.wav'},
        trackIds: {0: 't1'},
        durationMs: {0: 180000},
        playing: {0: false},
        masterDeck: -1,
        quantize: {0: false},
      ),
    );

    final playFinder = _playSurface();
    final gesture = await tester.startGesture(tester.getCenter(playFinder));
    await tester.pump();

    final pressedDecoration =
        tester.widget<DecoratedBox>(playFinder).decoration as BoxDecoration;
    expect(pressedDecoration.border!.top.color, theme.colors.primary);
    final pressedIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byType(DeckPanel),
            matching: find.byIcon(LucideIcons.play),
          )
          .first,
    );
    expect(pressedIcon.color, theme.colors.primary);

    await gesture.cancel();
    await tester.pump();
    final restingDecoration =
        tester.widget<DecoratedBox>(playFinder).decoration as BoxDecoration;
    expect(restingDecoration.border!.top.color, theme.colors.border);
  });

  testWidgets('deck layout renders in light, dark and every accent palette', (
    tester,
  ) async {
    for (final brightness in [Brightness.dark, Brightness.light]) {
      for (final palette in MixarAccentPalette.values) {
        final theme = MixarThemeData.of(palette, brightness);
        final errors = await _pumpDeck(
          tester,
          size: const Size(306, 390),
          snapshot: const EngineUiSnapshot(
            running: true,
            trackPaths: {},
            quantize: {0: true},
            slipEnabled: {0: true},
          ),
          theme: theme,
        );
        expect(errors, isEmpty, reason: errors.join('\n'));
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is ColoredBox && widget.color == theme.colors.card,
          ),
          findsWidgets,
        );
      }
    }
  });

  testWidgets('deck layout metrics match the spec table', (tester) async {
    const wideTall = DeckLayout(wide: true, tall: true);
    const wideShort = DeckLayout(wide: true, tall: false);
    const narrowTall = DeckLayout(wide: false, tall: true);
    const narrowShort = DeckLayout(wide: false, tall: false);
    expect(wideTall.titleRowHeight, MixerPaneMetrics.deckTitleRowWideTall);
    expect(wideShort.overviewHeight, MixerPaneMetrics.deckOverviewWideShort);
    expect(narrowTall.tempoBarHeight, MixerPaneMetrics.deckTempoBarNarrowTall);
    expect(narrowShort.toolRailWidth, MixerPaneMetrics.deckToolRailNarrowShort);
    expect(
      narrowShort.toolButtonSize,
      MixerPaneMetrics.deckToolButtonNarrowShort,
    );
    expect(
      narrowShort.padSelectHeight,
      MixerPaneMetrics.deckPadSelectNarrowShort,
    );
    expect(wideTall.toolIconSize, MixerPaneMetrics.deckToolIconSize);
    expect(wideTall.loopIconSize, MixerPaneMetrics.deckLoopIconSize);
    expect(wideTall.loopLabelSize, MixerPaneMetrics.deckLoopLabelSize);
    expect(wideTall.gridIconSize, MixerPaneMetrics.deckGridIconSize);
    expect(wideTall.padInset, MixerPaneMetrics.deckPadInsetWide);
    expect(narrowShort.padInset, MixerPaneMetrics.deckPadInsetNarrow);
    expect(
      narrowShort.compactDiameter,
      MixerPaneMetrics.deckTransportCompactDiameterNarrow,
    );
    expect(DeckLayout.fromSize(const Size(480, 340)).wide, isTrue);
    expect(DeckLayout.fromSize(const Size(480, 340)).tall, isTrue);
    expect(DeckLayout.fromSize(const Size(479.9, 339.9)).wide, isFalse);
    expect(DeckLayout.fromSize(const Size(479.9, 339.9)).tall, isFalse);
  });
}
