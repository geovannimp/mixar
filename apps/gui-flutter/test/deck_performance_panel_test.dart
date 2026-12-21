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
import 'package:gui_flutter/widgets/shell/m_tab_bar.dart';
import 'package:gui_flutter/widgets/shell/m_tab_header.dart';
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
            body: SizedBox(
              width: size.width,
              height: size.height,
              child: DeckPerformancePanel(
                hasTrack: true,
                accent: accent,
                deckId: deckId,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the Grid tab on the panel [pumpPanel] just built.
  Future<void> openGridTab(WidgetTester tester) async {
    await tester.tap(find.byIcon(LucideIcons.audioLines));
    await tester.pumpAndSettle();
  }

  /// Asserts the asymmetric pad insets for a rail on [railSide]: 4 px toward
  /// the rail and 12 px on the outer edge.
  void expectPadInsets(WidgetTester tester, {required String railSide}) {
    final pads = tester.getRect(find.byType(DeckPadsPanel));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    final leading = railSide == 'left' ? 4.0 : 12.0;
    final trailing = railSide == 'left' ? 12.0 : 4.0;
    expect(select.left - pads.left, closeTo(leading, 0.5));
    expect(pads.right - select.right, closeTo(trailing, 0.5));
  }

  testWidgets('Pads / Loop / Grid / Jog tabs switch exclusive content', (
    tester,
  ) async {
    await pumpPanel(tester);

    expect(find.byIcon(LucideIcons.layoutGrid), findsOneWidget);
    expect(find.byIcon(LucideIcons.repeat2), findsOneWidget);
    expect(find.byIcon(LucideIcons.audioLines), findsOneWidget);
    expect(find.byIcon(LucideIcons.disc3), findsOneWidget);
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
    expect(find.text('Cue'), findsOneWidget);
    expect(find.text('Set in'), findsNothing);
    expect(find.text(_gridAction), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.repeat2));
    await tester.pumpAndSettle();
    expect(find.text('Set in'), findsOneWidget);
    expect(find.text('Set out'), findsOneWidget);
    expect(find.text('Cue'), findsNothing);
    expect(find.text(_gridAction), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);

    await openGridTab(tester);
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('Alignment'), findsOneWidget);
    expect(find.text(_gridAction), findsOneWidget);
    expect(find.text('Cue'), findsNothing);
    expect(find.text('Set in'), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.disc3));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Jog wheel'), findsOneWidget);
    expect(find.text('Cue'), findsNothing);
    expect(find.text('Set in'), findsNothing);
    expect(find.text(_gridAction), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.layoutGrid));
    await tester.pumpAndSettle();
    expect(find.text('Cue'), findsOneWidget);
    expect(find.text('Set in'), findsNothing);
    expect(find.text(_gridAction), findsNothing);
    expect(find.bySemanticsLabel('Jog wheel'), findsNothing);
  });

  for (final (accent, side) in [
    (DeckAccent.a, 'left'),
    (DeckAccent.b, 'right'),
    (DeckAccent.d, 'right'),
  ]) {
    testWidgets('${accent.name} deck rail sits on the $side', (tester) async {
      await pumpPanel(tester, size: const Size(370, 250), accent: accent);

      final rail = tester.getRect(find.byKey(kMTabBarKey));
      final select = tester.getRect(find.byType(MixarSelect<PadMode>));
      expect(rail.width, 48);
      if (side == 'left') {
        expect(rail.center.dx, lessThan(select.center.dx));
      } else {
        expect(rail.center.dx, greaterThan(select.center.dx));
      }

      // The performance rail has no divider hairline: all sides stay bare.
      final bar = tester.widget<Container>(find.byKey(kMTabBarKey));
      final border =
          (bar.foregroundDecoration! as BoxDecoration).border! as Border;
      expect(border.left, BorderSide.none);
      expect(border.right, BorderSide.none);
      expect(border.top, BorderSide.none);
      expect(border.bottom, BorderSide.none);

      // Loop lives in the rail on the same side; pressing it leaves Pads.
      await tester.tap(find.byIcon(LucideIcons.repeat2));
      await tester.pumpAndSettle();
      expect(find.byType(MixarSelect<PadMode>), findsNothing);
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

    // Visit Grid and Jog once so both panes stay mounted offstage after
    // returning to Pads; Loop was never visited and stays unbuilt.
    await openGridTab(tester);
    await tester.tap(find.byIcon(LucideIcons.disc3));
    await tester.pumpAndSettle();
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

  testWidgets('selected performance indicator is a centered circle', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(370, 250));

    final indicatorFinder = find.byKey(const ValueKey('m-tabs-indicator'));
    final indicator = tester.widget<DecoratedBox>(indicatorFinder);
    final decoration = indicator.decoration as BoxDecoration;
    final theme = MixarThemeData.dark();
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color, theme.colors.selection);

    final rail = tester.getRect(find.byKey(kMTabBarKey));
    final slotHeight = rail.height / 4;
    final rect = tester.getRect(indicatorFinder);
    expect(rect.width, kMTabHeaderMinSize);
    expect(rect.height, kMTabHeaderMinSize);
    expect(rect.center.dx, moreOrLessEquals(rail.center.dx));
    expect(rect.center.dy, moreOrLessEquals(rail.top + slotHeight / 2));
  });

  testWidgets('deck id picks the rail side over the preview accent', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(370, 250), deckId: 3);

    final rail = tester.getRect(find.byKey(kMTabBarKey));
    final select = tester.getRect(find.byType(MixarSelect<PadMode>));
    expect(rail.center.dx, greaterThan(select.center.dx));

    expectPadInsets(tester, railSide: 'right');
  });

  testWidgets('preview pad insets follow the accent rail side', (tester) async {
    await pumpPanel(tester, size: const Size(370, 250));
    expectPadInsets(tester, railSide: 'left');

    await pumpPanel(tester, size: const Size(370, 250), accent: DeckAccent.b);
    expectPadInsets(tester, railSide: 'right');
  });

  testWidgets('Grid tab stacks and stays reachable in the narrow deck slot', (
    tester,
  ) async {
    // A 300 px deck gives its performance panel 216 px after the 84 px tempo
    // rail; the 48 px tab rail and 16 px padding leave 136 px of content.
    await pumpPanel(tester, size: const Size(216, 250));
    await openGridTab(tester);

    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('Alignment'), findsOneWidget);
    expect(find.text(_gridAction), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Stacked branch: the arrows sit under their wide control.
    final field = tester.getRect(find.byType(EditableText));
    final decrease = tester.getRect(find.bySemanticsLabel('Decrease BPM'));
    expect(decrease.top, greaterThan(field.bottom));
    final action = tester.getRect(find.text(_gridAction));
    final back = tester.getRect(find.bySemanticsLabel('Nudge grid back'));
    expect(back.top, greaterThan(action.bottom));

    // The bottom nudge row must be reachable inside the panel.
    final forward = find.bySemanticsLabel('Nudge grid forward');
    await tester.ensureVisible(forward);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Grid tab scrolls a short wide panel and keeps the nudge tappable',
    (tester) async {
      // 294 px wide / 168 px tall is the measured short four-deck pane where
      // the old wide form clipped 118 px.
      await pumpPanel(tester, size: const Size(294, 168));
      await openGridTab(tester);

      expect(find.text(_gridAction), findsOneWidget);
      expect(tester.takeException(), isNull);

      final forward = find.bySemanticsLabel('Nudge grid forward');
      expect(forward, findsOneWidget);
      final panel = tester.getRect(find.byType(DeckPerformancePanel));
      final button = tester.getRect(forward);
      expect(button.top, greaterThanOrEqualTo(panel.top));
      expect(button.bottom, lessThanOrEqualTo(panel.bottom));

      await tester.tap(forward);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Grid tab shows a scroll affordance at the four-deck minimum', (
    tester,
  ) async {
    await pumpPanel(tester, size: const Size(129, 168));
    await openGridTab(tester);

    final scroll = find
        .descendant(
          of: find.byKey(const ValueKey('deck-grid-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(
      tester.state<ScrollableState>(scroll).position.maxScrollExtent,
      greaterThan(0),
    );

    final bar = tester.widget<RawScrollbar>(
      find.ancestor(
        of: find.byKey(const ValueKey('deck-grid-scroll')),
        matching: find.byType(RawScrollbar),
      ),
    );
    expect(bar.thumbVisibility, isTrue);

    final action = find.text(_gridAction);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Grid tab fits the four-deck minimum panel', (tester) async {
    // At the 1024x768 minimum window with four decks, a 300 px deck card
    // leaves 129 px for the performance panel after its tempo rail. The
    // 48 px tab rail leaves 81 px, so the panel must stack its icon pairs.
    await pumpPanel(tester, size: const Size(129, 250));
    await openGridTab(tester);

    expect(find.text(_gridAction), findsOneWidget);
    expect(tester.takeException(), isNull);

    final back = find.bySemanticsLabel('Nudge grid back');
    final forward = find.bySemanticsLabel('Nudge grid forward');
    expect(back, findsOneWidget);
    expect(forward, findsOneWidget);
    expect(tester.getSize(back).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(back).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(forward).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(forward).height, greaterThanOrEqualTo(48));
    expect(
      tester.getRect(back).bottom,
      lessThanOrEqualTo(tester.getRect(forward).top),
      reason: 'ultra-narrow icon pairs stack one per line',
    );

    await tester.ensureVisible(back);
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    await tester.ensureVisible(forward);
    await tester.pumpAndSettle();
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the shell paints no outer frame', (tester) async {
    await pumpPanel(tester, size: const Size(370, 250));

    final shell = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(DeckPerformancePanel),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(shell.foregroundDecoration, isNull);
    final decoration = shell.decoration! as BoxDecoration;
    expect(decoration.border, isNull);
    expect(
      decoration.color,
      MixarThemeData.dark().colors.secondary,
      reason: 'the shell paints the darker gray plate',
    );
  });
}
