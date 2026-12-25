import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_key_lock_button.dart';
import 'package:gui_flutter/widgets/mixer/deck_key_lock_label.dart';
import 'package:gui_flutter/widgets/mixer/deck_pads_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_performance_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_tempo_panel.dart';
import 'package:gui_flutter/widgets/mixer/deck_track_info.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'support/bus_events.dart';
import 'support/fake_engine_transport.dart';
import 'support/fake_library_transport.dart';
import 'support/mixar_material_app.dart';

class _RunningEngineUi extends EngineUi {
  @override
  EngineUiSnapshot build() =>
      const EngineUiSnapshot(running: true, trackPaths: {});
}

void main() {
  Future<void> pumpDeck(
    WidgetTester tester, {
    Size size = const Size(370, 560),
    FakeEngineTransport? transport,
  }) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineUiProvider.overrideWith(_RunningEngineUi.new),
          engineTransportProvider.overrideWith(
            (ref) async => transport ?? FakeEngineTransport(),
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
          theme: MixarThemeData.dark(),
          home: const Scaffold(
            body: DeckPanel(deckId: 0, label: 'DECK A', accent: DeckAccent.a),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void applyDeckUpdate(ProviderContainer container, {double speed = 0.5}) {
    container
        .read(engineUiProvider.notifier)
        .apply(
          deckUpdatedEvent(
            update: deckUpdated(
              trackPath: '/t.flac',
              trackId: 't1',
              durationMs: 180000,
              speed: speed,
            ),
          ),
        );
  }

  testWidgets('tempo updates rebuild only the tempo rail', (tester) async {
    await pumpDeck(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DeckPanel)),
    );
    applyDeckUpdate(container);
    await tester.pumpAndSettle();

    var railRebuilds = 0;
    var bodyRebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final type = element.widget.runtimeType;
      if (type == DeckTempoPanel) railRebuilds++;
      if (type == DeckTrackInfo ||
          type == DeckPerformancePanel ||
          type == DeckPadsPanel ||
          type == DeckPanel) {
        bodyRebuilds++;
      }
      previous?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    for (var i = 1; i <= 4; i++) {
      applyDeckUpdate(container, speed: 0.5 + i * 0.01);
      await tester.pump();
    }

    expect(railRebuilds, greaterThan(0));
    expect(
      bodyRebuilds,
      0,
      reason: 'a tempo move must not rebuild the deck body or pads',
    );
  });

  testWidgets('play updates rebuild only the play control, not the cover', (
    tester,
  ) async {
    await pumpDeck(tester, size: const Size(600, 560));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DeckPanel)),
    );
    container
        .read(engineUiProvider.notifier)
        .apply(
          deckUpdatedEvent(
            update: deckUpdated(
              trackPath: '/t.flac',
              trackId: 't1',
              durationMs: 180000,
            ),
          ),
        );
    await tester.pumpAndSettle();

    var coverRebuilds = 0;
    var playRebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final type = element.widget.runtimeType.toString();
      if (type == 'DeckCover') coverRebuilds++;
      if (type == '_DeckPlayButton') playRebuilds++;
      previous?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    for (final playing in [true, false, true]) {
      container
          .read(engineUiProvider.notifier)
          .apply(
            deckUpdatedEvent(
              update: deckUpdated(
                trackPath: '/t.flac',
                trackId: 't1',
                durationMs: 180000,
                playing: playing,
              ),
            ),
          );
      await tester.pump();
    }
    expect(playRebuilds, greaterThan(0));
    expect(coverRebuilds, 0, reason: 'play must not rebuild the cover');
  });

  testWidgets('deck header drops the deck name and gain details control', (
    tester,
  ) async {
    await pumpDeck(tester);

    expect(find.text('DECK A'), findsNothing);
    expect(find.byIcon(LucideIcons.info), findsNothing);
  });

  testWidgets('deck body runs from the column edge to the tempo rail', (
    tester,
  ) async {
    await pumpDeck(tester, size: const Size(600, 560));

    final info = tester.getRect(find.byType(DeckTrackInfo));
    final rail = tester.getRect(find.byType(DeckTempoPanel));

    expect(info.left, 0, reason: 'no gutter against the window edge');
    expect(
      info.right,
      rail.left,
      reason: 'the details meet the tempo rail, no gap between them',
    );
    expect(rail.width, 88);
    expect(rail.top, 0);
    expect(rail.height, 560);
  });

  testWidgets('wide deck joins toggles in a pill beside the key lock', (
    tester,
  ) async {
    await pumpDeck(tester, size: const Size(600, 560));

    final info = find.byType(DeckTrackInfo);
    expect(info, findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('deck-options-pill'))),
      const Size(200, 32),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('deck-options-press-area'))),
      const Size(200, 64),
      reason: 'the options press area spans the title row',
    );
    for (final label in ['Q', 'S', 'ST', 'FX']) {
      expect(
        find.descendant(of: info, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: info, matching: find.byIcon(LucideIcons.crown)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: info, matching: find.byType(DeckKeyLockButton)),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(DeckKeyLockButton)), const Size(64, 32));
    expect(
      tester.getRect(find.byKey(const ValueKey('deck-title-artist'))).width,
      greaterThanOrEqualTo(56),
    );
  });

  testWidgets('wide short deck uses the 164 px options pill', (tester) async {
    await pumpDeck(tester, size: const Size(490, 280));

    expect(
      tester.getSize(find.byKey(const ValueKey('deck-options-pill'))),
      const Size(164, 32),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('deck-options-press-area'))),
      const Size(164, 44),
    );
  });

  testWidgets('narrow deck shows the options button and inline key', (
    tester,
  ) async {
    await pumpDeck(tester, size: const Size(306, 390));

    expect(find.byKey(const ValueKey('deck-options-pill')), findsNothing);
    expect(find.byKey(const ValueKey('deck-options-button')), findsOneWidget);
    expect(find.byType(DeckKeyLockButton), findsNothing);
    expect(
      find.descendant(
        of: find.byType(DeckTrackInfo),
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    expect(find.byType(DeckKeyLockLabel), findsOneWidget);
  });

  testWidgets('performance panel runs full-bleed with the track info', (
    tester,
  ) async {
    await pumpDeck(tester);

    final info = tester.getRect(find.byType(DeckTrackInfo));
    final panel = tester.getRect(find.byType(DeckPerformancePanel));

    expect(info.left, 0, reason: 'the track info stays full-bleed');
    expect(panel.left, info.left, reason: 'no side margin on the panel');
    expect(panel.right, info.right);
  });

  testWidgets('deck content starts at the pane top', (tester) async {
    await pumpDeck(tester, size: const Size(600, 560));

    final info = tester.getTopLeft(find.byType(DeckTrackInfo));
    final rail = tester.getTopLeft(find.byType(DeckTempoPanel));

    expect(rail.dy, 0, reason: 'the rail spans the deck height');
    expect(info.dy, 0, reason: 'no 1 px margin above the deck content');
  });

  testWidgets('track info paints the card and overview background tokens', (
    tester,
  ) async {
    await pumpDeck(tester, size: const Size(600, 560));

    final theme = MixarThemeData.dark();
    final boxes = tester
        .widgetList<ColoredBox>(
          find.descendant(
            of: find.byType(DeckTrackInfo),
            matching: find.byType(ColoredBox),
          ),
        )
        .map((box) => box.color)
        .toSet();
    expect(boxes, contains(theme.colors.card));
    expect(boxes, contains(theme.colors.background));
  });

  testWidgets('deck toggles move into the track info card', (tester) async {
    await pumpDeck(tester, size: const Size(600, 560));

    final info = find.byType(DeckTrackInfo);

    expect(
      find.descendant(of: info, matching: find.text('ST')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: info, matching: find.byIcon(LucideIcons.crown)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: info, matching: find.text('FX')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: info, matching: find.byType(DeckKeyLockButton)),
      findsOneWidget,
      reason: 'the key joins the toggle cluster',
    );
    expect(
      find.text('ST'),
      findsOneWidget,
      reason: 'no second toggle cluster remains in a deck header',
    );
  });

  testWidgets('a narrow deck keeps the options button and key reachable', (
    tester,
  ) async {
    final transport = FakeEngineTransport();
    await pumpDeck(tester, size: const Size(205, 300), transport: transport);

    expect(find.byKey(const ValueKey('deck-options-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('deck-options-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('deck-options-menu')), findsOneWidget);
    await tester.tap(find.text('FX'));
    await tester.pumpAndSettle();

    expect(transport.deckFxRouted, [(0, true)]);
    expect(
      find.byKey(const ValueKey('deck-options-menu')),
      findsOneWidget,
      reason: 'the menu stays open while options change',
    );
  });

  testWidgets('the minimum desktop width keeps the title floor', (
    tester,
  ) async {
    await pumpDeck(tester, size: const Size(300, 560));

    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byKey(const ValueKey('deck-title-artist'))).width,
      greaterThanOrEqualTo(56),
    );
  });

  testWidgets('the grid tab fits without clipping in a real narrow deck', (
    tester,
  ) async {
    // A narrow deck leaves the performance panel 170 px beside its tool rail.
    await pumpDeck(tester, size: const Size(210, 400));
    await tester.tap(find.byIcon(LucideIcons.audioLines));
    await tester.pumpAndSettle();

    expect(find.text('Set downbeat'), findsOneWidget);
    expect(find.text('Tempo'), findsOneWidget);
    expect(find.text('Alignment'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The end button and the editable BPM share one pill row.
    final field = tester.getRect(find.byType(EditableText));
    final decrease = tester.getRect(find.bySemanticsLabel('Decrease BPM'));
    expect(decrease.center.dy, closeTo(field.center.dy, 1));
    expect(decrease.width, 56);

    final forward = find.bySemanticsLabel('Nudge grid forward');
    await tester.ensureVisible(forward);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
