import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/jog_platter.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/shell/m_tab_bar.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

const _gridAction = 'Set downbeat';

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    Size size = const Size(360, 320),
    DeckAccent accent = DeckAccent.a,
    int? deckId,
    DeckLayout? layout,
    double textScale = 1,
    List<Override> overrides = const [],
  }) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
          ...overrides,
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: DeckPerformancePanel(
                    hasTrack: true,
                    accent: accent,
                    deckId: deckId,
                    layout: layout,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openLoopTab(WidgetTester tester) async {
    await tester.tap(find.byIcon(LucideIcons.repeat2).first);
    await tester.pumpAndSettle();
  }

  Future<void> openGridTab(WidgetTester tester) async {
    await tester.tap(find.byIcon(LucideIcons.audioLines));
    await tester.pumpAndSettle();
  }

  Finder padSelect() => find.byType(MixarSelect<PadMode>);

  Finder railButton(IconData icon) => find.ancestor(
    of: find.byIcon(icon),
    matching: find.byWidgetPredicate((w) => w is MTappable),
  );

  BoxDecoration railButtonDecoration(WidgetTester tester, IconData icon) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(of: railButton(icon), matching: find.byType(DecoratedBox))
          .first,
    );
    return box.decoration as BoxDecoration;
  }

  testWidgets('Pads / Loop / Grid / Jog tabs switch exclusive content', (
    tester,
  ) async {
    await pumpPanel(tester);

    for (final icon in [
      LucideIcons.layoutGrid,
      LucideIcons.repeat2,
      LucideIcons.audioLines,
      LucideIcons.disc3,
    ]) {
      expect(find.byIcon(icon), findsOneWidget);
    }
    expect(
      tester.getCenter(find.byIcon(LucideIcons.layoutGrid)).dy <
          tester.getCenter(find.byIcon(LucideIcons.repeat2)).dy,
      isTrue,
    );
    expect(
      tester.getCenter(find.byIcon(LucideIcons.repeat2)).dy <
          tester.getCenter(find.byIcon(LucideIcons.audioLines)).dy,
      isTrue,
    );
    expect(
      tester.getCenter(find.byIcon(LucideIcons.audioLines)).dy <
          tester.getCenter(find.byIcon(LucideIcons.disc3)).dy,
      isTrue,
    );
    expect(padSelect(), findsOneWidget);
    expect(find.text('Cue'), findsOneWidget);
    expect(find.text('Set in'), findsNothing);
    expect(find.text(_gridAction), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);

    await openLoopTab(tester);
    expect(find.text('Set in'), findsOneWidget);
    expect(find.text('Set out'), findsOneWidget);
    expect(padSelect(), findsNothing);
    expect(find.text(_gridAction), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);

    await openGridTab(tester);
    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('Alignment'), findsOneWidget);
    expect(find.text(_gridAction), findsOneWidget);
    expect(padSelect(), findsNothing);
    expect(find.text('Set in'), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.disc3));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Jog wheel'), findsOneWidget);
    expect(padSelect(), findsNothing);
    expect(find.text('Set in'), findsNothing);
    expect(find.text(_gridAction), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.layoutGrid));
    await tester.pumpAndSettle();
    expect(padSelect(), findsOneWidget);
    expect(find.text('Cue'), findsOneWidget);
    expect(find.text('Set in'), findsNothing);
    expect(find.text(_gridAction), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);
  });

  testWidgets('tool rail uses evenly spaced round buttons with 18 px icons', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(370, 250));
    final theme = MixarThemeData.dark();
    final rail = tester.getRect(find.byKey(kMTabBarKey));
    expect(rail.width, 48);

    const icons = [
      LucideIcons.layoutGrid,
      LucideIcons.repeat2,
      LucideIcons.audioLines,
      LucideIcons.disc3,
    ];
    final rects = [for (final icon in icons) tester.getRect(railButton(icon))];
    for (final rect in rects) {
      expect(rect.width, 40);
      expect(rect.height, 40);
    }
    expect(rects[0].center.dx, closeTo(rail.center.dx, 0.5));
    final gapTop = rects.first.top - rail.top;
    final gapBottom = rail.bottom - rects.last.bottom;
    expect(gapTop, closeTo(gapBottom, 0.5));
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].top - rects[i - 1].bottom, closeTo(gapTop, 0.5));
    }

    for (final icon in icons) {
      final iconWidget = tester.widget<Icon>(find.byIcon(icon));
      expect(iconWidget.size, 18);
    }
    final selected = railButtonDecoration(tester, LucideIcons.layoutGrid);
    expect(selected.color, theme.colors.primaryTint);
    expect(selected.border, isNull);
    final unselected = railButtonDecoration(tester, LucideIcons.repeat2);
    expect(unselected.color, const Color(0x00000000));
  });

  testWidgets('tool rail button size follows the shared deck layout', (
    tester,
  ) async {
    for (final (layout, railWidth, buttonSize) in [
      (const DeckLayout(wide: true, tall: false), 40.0, 40.0),
      (const DeckLayout(wide: false, tall: true), 40.0, 40.0),
      (const DeckLayout(wide: false, tall: false), 34.0, 34.0),
    ]) {
      final theme = MixarThemeData.dark();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith(
              (ref) async => defaultAppSettings(),
            ),
          ],
          child: MaterialApp(
            theme: materialUiThemeFromMixar(theme),
            builder: mixarMaterialAppBuilder(theme),
            home: Scaffold(
              body: SizedBox(
                width: 300,
                height: 220,
                child: DeckPerformancePanel(hasTrack: true, layout: layout),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(kMTabBarKey)).width, railWidth);
      final button = tester.getRect(railButton(LucideIcons.layoutGrid));
      expect(button.width, buttonSize);
      expect(button.height, buttonSize);
      expect(tester.takeException(), isNull);
    }
  });

  for (final (accent, side) in [
    (DeckAccent.a, 'left'),
    (DeckAccent.b, 'right'),
    (DeckAccent.d, 'right'),
  ]) {
    testWidgets('${accent.name} deck rail sits on the $side', (tester) async {
      await pumpPanel(tester, size: const Size(370, 250), accent: accent);

      final rail = tester.getRect(find.byKey(kMTabBarKey));
      final select = tester.getRect(padSelect());
      expect(rail.width, 48);
      if (side == 'left') {
        expect(rail.center.dx, lessThan(select.center.dx));
        expect(select.left - rail.right, closeTo(8, 0.5));
      } else {
        expect(rail.center.dx, greaterThan(select.center.dx));
        expect(rail.left - select.right, closeTo(8, 0.5));
      }
      final panel = tester.getRect(find.byType(DeckPadsPanel));
      expect(select.left - panel.left, closeTo(8, 0.5));
      expect(panel.right - select.right, closeTo(8, 0.5));

      // The performance rail has no divider hairline: all sides stay bare.
      final bar = tester.widget<Container>(find.byKey(kMTabBarKey));
      final border =
          (bar.foregroundDecoration! as BoxDecoration).border! as Border;
      expect(border.left, BorderSide.none);
      expect(border.right, BorderSide.none);
      expect(border.top, BorderSide.none);
      expect(border.bottom, BorderSide.none);

      // Loop lives in the rail on the same side; pressing it leaves Pads.
      await openLoopTab(tester);
      expect(padSelect(), findsNothing);
      expect(find.text('Set in'), findsOneWidget);
    });
  }

  testWidgets('hidden performance surfaces do not rebuild on playhead ticks', (
    tester,
  ) async {
    await pumpPanel(tester, deckId: 0);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DeckPerformancePanel)),
    );
    expect(find.byType(JogPlatter, skipOffstage: false), findsNothing);

    // Visit Grid, Jog and Loop once so all panes stay mounted offstage after
    // returning to Pads.
    await openGridTab(tester);
    await tester.tap(find.byIcon(LucideIcons.disc3));
    await tester.pumpAndSettle();
    await openLoopTab(tester);
    await tester.tap(find.byIcon(LucideIcons.layoutGrid));
    await tester.pumpAndSettle();

    var rebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final type = element.widget.runtimeType.toString();
      if (type == 'DeckGridHost' ||
          type == 'DeckLoopHost' ||
          type == 'DeckJogHost' ||
          type == 'DeckPadsHost') {
        rebuilds++;
      }
      previous?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    for (var i = 1; i <= 4; i++) {
      container.read(deckPlayheadsProvider.notifier).put(0, i * 250);
      await tester.pump();
    }
    expect(rebuilds, 0);
  });

  testWidgets('hidden pads host stops subscribing to pad providers', (
    tester,
  ) async {
    await pumpPanel(tester, deckId: 0);
    expect(padSelect(), findsOneWidget);

    await openGridTab(tester);
    expect(
      find.byType(MixarSelect<PadMode>, skipOffstage: false),
      findsNothing,
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DeckPerformancePanel)),
    );
    var padHostRebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget.runtimeType.toString() == 'DeckPadsHost') {
        padHostRebuilds++;
      }
      previous?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    container.invalidate(deckPadModeProvider(0));
    await tester.pump();
    expect(padHostRebuilds, 0);
  });

  testWidgets('cue and loop hydration runs while Grid is selected', (
    tester,
  ) async {
    final library = FakeLibraryTransport();
    addTearDown(library.dispose);
    var trackId = '';
    await pumpPanel(
      tester,
      deckId: 0,
      overrides: [
        libraryTransportProvider.overrideWith((ref) async => library),
        deckTrackIdProvider.overrideWith(
          (ref, deckId) => trackId.isEmpty ? null : trackId,
        ),
      ],
    );
    await openGridTab(tester);
    trackId = 'track-1';
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DeckPerformancePanel)),
    );
    container.invalidate(deckTrackIdProvider(0));
    await tester.pumpAndSettle();

    expect(library.refreshTrackCalls, ['track-1']);
  });

  testWidgets('deck id picks the rail side over the preview accent', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(370, 250), deckId: 3);

    final rail = tester.getRect(find.byKey(kMTabBarKey));
    final select = tester.getRect(padSelect());
    expect(rail.center.dx, greaterThan(select.center.dx));
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    expect(select.left - panel.left, closeTo(8, 0.5));
    expect(panel.right - select.right, closeTo(8, 0.5));
  });

  testWidgets('narrow pad insets use the shared 6 px metric', (tester) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: const Scaffold(
            body: SizedBox(
              width: 266,
              height: 240,
              child: DeckPerformancePanel(
                hasTrack: true,
                layout: DeckLayout(wide: false, tall: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final panel = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(padSelect());
    expect(select.left - panel.left, closeTo(6, 0.5));
    expect(panel.right - select.right, closeTo(6, 0.5));
    expect(select.height, 32);
  });

  testWidgets('Grid tab shows two captioned rows with 56 px end buttons', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(370, 260));
    await openGridTab(tester);

    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('Alignment'), findsOneWidget);
    expect(find.text('Grid'), findsNothing);
    expect(find.text(_gridAction), findsOneWidget);

    for (final label in [
      'Decrease BPM',
      'Increase BPM',
      'Nudge grid back',
      'Nudge grid forward',
    ]) {
      final rect = tester.getRect(find.bySemanticsLabel(label));
      expect(rect.width, closeTo(56, 0.5), reason: label);
    }
    final left = tester.getRect(find.bySemanticsLabel('Nudge grid back'));
    final right = tester.getRect(find.bySemanticsLabel('Nudge grid forward'));
    final action = tester.getRect(find.text(_gridAction));
    expect(action.center.dx, closeTo((left.right + right.left) / 2, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('short Grid pane drops captions before shrinking rows', (
    tester,
  ) async {
    // Below the 152 px full height: captions go, rows stay 48 high.
    await pumpPanel(tester, size: const Size(294, 130));
    await openGridTab(tester);
    expect(find.text('Tempo'), findsNothing);
    expect(find.text('Alignment'), findsNothing);
    final action = find.text(_gridAction);
    expect(action, findsOneWidget);
    final left = tester.getRect(find.bySemanticsLabel('Nudge grid back'));
    expect(left.height, closeTo(48, 0.5));
    final scroll = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('deck-grid-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(scroll.maxScrollExtent, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shorter Grid pane shrinks rows then scrolls', (tester) async {
    await pumpPanel(tester, size: const Size(294, 72));
    await openGridTab(tester);
    expect(find.text('Tempo'), findsNothing);
    final left = tester.getRect(find.bySemanticsLabel('Nudge grid back'));
    expect(left.height, lessThan(48));
    expect(left.height, greaterThanOrEqualTo(24));
    final shrinkScroll = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('deck-grid-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(shrinkScroll.maxScrollExtent, 0);

    await pumpPanel(tester, size: const Size(294, 44));
    await openGridTab(tester);
    final scroll = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('deck-grid-scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(scroll.maxScrollExtent, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Grid tab stays reachable in a narrow deck pane', (tester) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: MaterialApp(
          theme: materialUiThemeFromMixar(theme),
          builder: mixarMaterialAppBuilder(theme),
          home: const Scaffold(
            body: SizedBox(
              width: 191,
              height: 176,
              child: DeckPerformancePanel(
                hasTrack: true,
                layout: DeckLayout(wide: false, tall: false),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openGridTab(tester);

    expect(find.text(_gridAction), findsOneWidget);
    final forward = find.bySemanticsLabel('Nudge grid forward');
    await tester.ensureVisible(forward);
    await tester.pumpAndSettle();
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('tool panels have no overflow at text scale 1.3', (tester) async {
    for (final (layout, size) in [
      (const DeckLayout(wide: true, tall: true), const Size(370, 320)),
      (const DeckLayout(wide: false, tall: true), const Size(266, 240)),
      (const DeckLayout(wide: false, tall: false), const Size(191, 176)),
    ]) {
      await pumpPanel(tester, size: size, layout: layout, textScale: 1.3);
      expect(tester.takeException(), isNull, reason: 'pads $layout');
      await openLoopTab(tester);
      expect(tester.takeException(), isNull, reason: 'loop $layout');
      await openGridTab(tester);
      expect(tester.takeException(), isNull, reason: 'grid $layout');
      await tester.tap(find.byIcon(LucideIcons.disc3));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'jog $layout');
    }
  });

  testWidgets('the shell paints no outer frame', (tester) async {
    await pumpPanel(tester, size: const Size(370, 250));

    final shell = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(DeckPerformancePanel),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(
      shell.color,
      MixarThemeData.dark().colors.card,
      reason: 'the deck shell uses the card token without a second plate',
    );
  });
}
