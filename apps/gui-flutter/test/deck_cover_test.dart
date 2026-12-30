import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_cover.dart';
import 'package:gui_flutter/widgets/mixer/deck_drop_hover.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'support/bus_events.dart';
import 'support/fake_engine_transport.dart';
import 'support/mixar_material_app.dart';

const _deckId = 0;

/// A deck whose engine load is still running.
class _InFlightLoad extends DeckLoadInFlight {
  @override
  Map<int, int> build() => const {_deckId: 1};
}

/// Engine snapshot with `_deckId` loaded — the cover's loaded state.
class _LoadedEngineUi extends EngineUi {
  @override
  EngineUiSnapshot build() => applyEngineEvent(
    EngineUiSnapshot.empty,
    deckUpdatedEvent(
      update: deckUpdated(
        trackPath: '/music/a.wav',
        trackId: 't1',
        durationMs: 180000,
      ),
    ),
  );
}

/// Cover wired to real state, so unload flips it like in the app.
class _CoverHost extends ConsumerWidget {
  const new({this.dropHover = false});

  final bool dropHover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = SizedBox.square(
      dimension: 64,
      child: DeckCover(
        deckId: _deckId,
        hasTrack: ref.watch(deckHasTrackProvider(_deckId)),
      ),
    );
    return DeckDropHover(active: dropHover, child: cover);
  }
}

Widget _app({required Widget child}) => mixarTestMaterialApp(
  theme: MixarThemeData.dark(),
  home: Center(child: child),
);

/// Pumps one cover with the seams the feature needs.
Future<FakeEngineTransport> _pump(
  WidgetTester tester, {
  bool engineRunning = true,
  bool loaded = false,
  bool playing = false,
  bool dropHover = false,
  bool drawerMode = false,
  bool loadInFlight = false,
  FakeEngineTransport? engine,
}) async {
  final fakeEngine = engine ?? FakeEngineTransport();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineTransportProvider.overrideWith((ref) async => fakeEngine),
        engineRunningProvider.overrideWithValue(engineRunning),
        appSettingsProvider.overrideWith(
          (ref) async => copyAppSettings(
            defaultAppSettings(),
            libraryDrawerEnabled: drawerMode,
          ),
        ),
        if (loaded) engineUiProvider.overrideWith(_LoadedEngineUi.new),
        if (loadInFlight)
          deckLoadInFlightProvider.overrideWith(_InFlightLoad.new),
        if (playing) deckPlayingProvider.overrideWith((ref, deckId) => true),
      ],
      child: _app(child: _CoverHost(dropHover: dropHover)),
    ),
  );
  await tester.pumpAndSettle();
  return fakeEngine;
}

/// The cover's provider container, for reading the library providers.
ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(DeckCover)));

Future<TestGesture> _hoverCover(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer();
  addTearDown(mouse.removePointer);
  await mouse.moveTo(tester.getCenter(find.byType(DeckCover)));
  await tester.pumpAndSettle();
  return mouse;
}

void main() {
  testWidgets('the empty cover opens the library drawer', (tester) async {
    await _pump(tester, drawerMode: true);

    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
    expect(find.byIcon(LucideIcons.eject), findsNothing);

    await tester.tap(find.byType(DeckCover));
    await tester.pumpAndSettle();

    expect(_container(tester).read(libraryDrawerOpenProvider), isTrue);
    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
  });

  testWidgets('with the docked library, the cover does nothing', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.byType(DeckCover));
    await tester.pumpAndSettle();

    // The docked library is already on screen and the body does not scroll,
    // so a cover click has nowhere to bring it.
    expect(_container(tester).read(libraryDrawerOpenProvider), isFalse);
  });

  testWidgets('a loaded cover keeps an 18 px eject inside a 32 px hit area', (
    tester,
  ) async {
    await _pump(tester, loaded: true);

    expect(
      tester.getSize(find.byKey(const ValueKey('deck-cover-eject'))),
      const Size(18, 18),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('deck-cover-eject-hit'))),
      const Size(32, 32),
    );
    expect(find.byIcon(LucideIcons.libraryBig), findsNothing);

    await _hoverCover(tester);

    // Hover does not grow the eject chip over the load surface.
    expect(
      tester.getSize(find.byKey(const ValueKey('deck-cover-eject'))),
      const Size(18, 18),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('deck-cover-eject-hit'))),
      const Size(32, 32),
    );
    expect(find.byIcon(LucideIcons.libraryBig), findsNothing);
  });

  testWidgets('eject is a focusable button with semantics and keyboard keys', (
    tester,
  ) async {
    bool focusInEject() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) {
        return false;
      }
      var found = false;
      context.visitAncestorElements((element) {
        if (element.widget.key == const ValueKey('deck-cover-eject-hit')) {
          found = true;
          return false;
        }
        return true;
      });
      return found;
    }

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await tester.pumpWidget(const SizedBox());
      final engine = await _pump(tester, loaded: true);
      expect(find.bySemanticsLabel('Replace track on Deck A'), findsOneWidget);
      expect(find.bySemanticsLabel('Unload Deck A'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('deck-cover-eject-hit'))),
        const Size(32, 32),
      );

      for (var i = 0; i < 6 && !focusInEject(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focusInEject(), isTrue);
      final focusedVisual = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(const ValueKey('deck-cover-eject')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(
        (focusedVisual.decoration as BoxDecoration).border!.top.color,
        MixarThemeData.dark().colors.primary,
      );

      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(engine.unloads, [_deckId]);
    }
  });

  testWidgets('tapping the eject button unloads the deck', (tester) async {
    final engine = await _pump(tester, loaded: true);

    await tester.tap(find.byKey(const ValueKey('deck-cover-eject-hit')));
    await tester.pumpAndSettle();

    expect(engine.unloads, [_deckId]);
    expect(find.byIcon(LucideIcons.eject), findsNothing);
    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
  });

  testWidgets('a loaded cover stays the load surface and opens the library', (
    tester,
  ) async {
    await _pump(tester, loaded: true, drawerMode: true);

    final cover = tester.getRect(find.byType(DeckCover));
    await tester.tapAt(cover.bottomLeft + const Offset(8, -8));
    await tester.pumpAndSettle();

    expect(_container(tester).read(libraryDrawerOpenProvider), isTrue);
  });

  testWidgets('a playing deck asks before it is unloaded', (tester) async {
    final engine = await _pump(tester, loaded: true, playing: true);

    await tester.tap(find.byKey(const ValueKey('deck-cover-eject-hit')));
    await tester.pumpAndSettle();

    expect(find.text('Unload Deck A?'), findsOneWidget);
    expect(engine.unloads, isEmpty);

    await tester.tap(find.text('Unload deck'));
    await tester.pumpAndSettle();

    expect(engine.unloads, [_deckId]);
    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
  });

  testWidgets('cancelling the confirm keeps a playing deck loaded', (
    tester,
  ) async {
    final engine = await _pump(tester, loaded: true, playing: true);

    await tester.tap(find.byKey(const ValueKey('deck-cover-eject-hit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(engine.unloads, isEmpty);
    expect(find.byIcon(LucideIcons.eject), findsOneWidget);
    expect(find.text('Unload Deck A?'), findsNothing);
  });

  testWidgets('a load started during the confirm still blocks the unload', (
    tester,
  ) async {
    final engine = await _pump(tester, loaded: true, playing: true);

    await tester.tap(find.byKey(const ValueKey('deck-cover-eject-hit')));
    await tester.pumpAndSettle();
    expect(find.text('Unload Deck A?'), findsOneWidget);

    // A controller can start a load while the dialog is up.
    _container(tester)
        .read(deckLoadInFlightProvider.notifier)
        .set(_deckId, true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Unload deck'));
    await tester.pumpAndSettle();

    expect(engine.unloads, isEmpty);
    expect(find.text('Deck is busy — unload cancelled'), findsOneWidget);
  });

  testWidgets('a drag over the deck paints the drop hint on the artwork', (
    tester,
  ) async {
    await _pump(tester, loaded: true, dropHover: true);

    expect(find.byIcon(LucideIcons.arrowDownToLine), findsOneWidget);
  });

  testWidgets('an empty cover shows the drop hint too', (tester) async {
    await _pump(tester, dropHover: true);

    expect(find.byIcon(LucideIcons.arrowDownToLine), findsOneWidget);
    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
  });

  testWidgets('a load in flight blocks unload until it lands', (tester) async {
    final engine = await _pump(tester, loaded: true, loadInFlight: true);

    await tester.tap(find.byKey(const ValueKey('deck-cover-eject-hit')));
    await tester.pumpAndSettle();

    expect(engine.unloads, isEmpty);
    expect(find.text('Unload Deck A?'), findsNothing);
  });

  testWidgets('a stopped engine leaves the loaded cover inert', (tester) async {
    final engine = await _pump(tester, loaded: true, engineRunning: false);

    await tester.tap(find.byType(DeckCover));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('deck-cover-eject-hit')));
    await tester.pumpAndSettle();

    expect(engine.unloads, isEmpty);
    expect(find.text('Unload Deck A?'), findsNothing);
    expect(find.byIcon(LucideIcons.eject), findsOneWidget);
  });

  testWidgets('a stopped engine still lets an empty cover open the library', (
    tester,
  ) async {
    await _pump(tester, engineRunning: false, drawerMode: true);

    // The deck installs no drop target while stopped, so the tip must not
    // invite a drag that would go nowhere.
    final tip = tester.widget<AppTooltip>(
      find.descendant(
        of: find.byType(DeckCover),
        matching: find.byType(AppTooltip),
      ),
    );
    expect(tip.description, 'Opens the library.');

    await tester.tap(find.byType(DeckCover));
    await tester.pumpAndSettle();

    expect(_container(tester).read(libraryDrawerOpenProvider), isTrue);
  });

  testWidgets('a running engine invites the drag in the cover tip', (
    tester,
  ) async {
    await _pump(tester);

    final tip = tester.widget<AppTooltip>(
      find.descendant(
        of: find.byType(DeckCover),
        matching: find.byType(AppTooltip),
      ),
    );
    expect(
      tip.description,
      'Opens the library. Drag a track here, or drop one.',
    );
  });
}
