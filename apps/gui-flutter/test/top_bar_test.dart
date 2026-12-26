import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/shell_tab.dart';
import 'package:gui_flutter/core/utils/fx_params.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/header_panel_provider.dart';
import 'package:gui_flutter/widgets/mixer/beat_fx_panel.dart';
import 'package:gui_flutter/widgets/mixer/levels_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_search_field.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/header_beat_fx_group.dart';
import 'package:gui_flutter/widgets/shell/header_drag_area.dart';
import 'package:gui_flutter/widgets/shell/header_library_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/window_title_bar_controls.dart';

import 'support/fx_events.dart';
import 'support/header_harness.dart';
import 'support/load_font.dart';

bool focusIsInside<T extends Widget>() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context is Element &&
      context.findAncestorWidgetOfExactType<T>() != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder inGroup(Finder matching) =>
      find.descendant(of: find.byType(HeaderBeatFxGroup), matching: matching);

  void setShowFxBar(HeaderHarness harness, bool value) {
    harness.updateSettings(
      copyAppSettings(
        defaultAppSettings(),
        showFxBar: value,
        libraryDrawerEnabled: true,
      ),
    );
  }

  testWidgets('the top bar fits every window and text scale without overlap', (
    tester,
  ) async {
    await loadMixarFonts();
    final matrix =
        <({double width, bool desktop, bool library, double scale, int decks})>[
          (width: 640, desktop: false, library: false, scale: 1, decks: 2),
          (width: 640, desktop: false, library: true, scale: 1.3, decks: 4),
          (width: 640, desktop: true, library: true, scale: 1, decks: 2),
          (width: 932, desktop: false, library: true, scale: 1, decks: 2),
          (width: 932, desktop: true, library: true, scale: 1.3, decks: 4),
          (width: 1024, desktop: true, library: true, scale: 1, decks: 4),
          (width: 1024, desktop: false, library: false, scale: 1.3, decks: 2),
          (width: 1280, desktop: true, library: true, scale: 1, decks: 2),
          (width: 1280, desktop: false, library: true, scale: 1.3, decks: 4),
          (width: 1641, desktop: true, library: true, scale: 1, decks: 4),
          (width: 1641, desktop: false, library: true, scale: 1.3, decks: 2),
        ];

    for (final c in matrix) {
      await pumpAppHeader(
        tester,
        width: c.width,
        height: 600,
        desktop: c.desktop,
        libraryDrawerEnabled: c.library,
        textScale: c.scale,
        numDecks: c.decks,
        fxSlots: [echoSlot(enabled: true)],
      );

      expect(tester.takeException(), isNull, reason: '${c.width} overflowed');
      final barHeight = kAppHeaderHeight;
      expect(
        tester.getSize(find.byType(AppHeader)).height,
        barHeight,
        reason: 'bar height at ${c.width}',
      );
      final pages = tester.getRect(pagesMenuButton());
      final levels = headerTappable('Master levels');
      expect(levels, findsOneWidget);
      final levelsRect = tester.getRect(levels);
      expect(
        levelsRect.right,
        lessThanOrEqualTo(pages.left),
        reason: 'Levels touches pages at ${c.width} ${c.desktop}',
      );
      expect(levelsRect.height, barHeight);

      // The one sanctioned fallback in this matrix: a synthetic desktop
      // width below the app's 1024×768 minimum, with window controls and the
      // Library button both present, still cannot fit Beat FX after all four
      // prescribed reductions.
      final sanctionedFallback = c.desktop && c.library && c.width <= 640;
      if (sanctionedFallback) {
        expect(
          find.byType(HeaderBeatFxGroup),
          findsNothing,
          reason: 'fallback only in the synthetic 640 desktop case',
        );
      } else {
        expect(
          find.byType(HeaderBeatFxGroup),
          findsOneWidget,
          reason: 'Beat FX must stay visible at ${c.width} ${c.desktop}',
        );
        final fx = tester.getRect(find.byType(HeaderBeatFxGroup));
        expect(
          fx.left,
          greaterThanOrEqualTo(pages.right),
          reason: 'Beat FX touches pages at ${c.width} ${c.desktop}',
        );
        expect(tester.getSize(headerTappable('FX on')).height, barHeight);
        expect(
          tester.getSize(headerTappable('Beat FX settings')).height,
          barHeight,
        );
      }
      expect(
        find.byType(HeaderLibraryButton),
        c.library ? findsOneWidget : findsNothing,
        reason: 'Library presence at ${c.width} ${c.desktop}',
      );
      if (c.library) {
        final lib = tester.getRect(find.byType(HeaderLibraryButton));
        expect(
          lib.left,
          greaterThanOrEqualTo(pages.right),
          reason: 'Library touches pages at ${c.width} ${c.desktop}',
        );
        expect(tester.getSize(headerTappable('Library')).height, barHeight);
        expect(lib.right, lessThanOrEqualTo(c.width));
      }
      expect(
        find.byType(WindowTitleBarControls),
        c.desktop ? findsOneWidget : findsNothing,
        reason: 'window controls presence at ${c.width}',
      );
      if (c.desktop) {
        final controls = tester.getRect(find.byType(WindowTitleBarControls));
        expect(
          controls.left,
          greaterThanOrEqualTo(pages.right),
          reason: 'window controls touch pages at ${c.width}',
        );
        expect(controls.right, lessThanOrEqualTo(c.width));
      }
    }
    await drainFontRelayout(tester);
  });

  testWidgets('the synthetic desktop fallback only triggers below 1024', (
    tester,
  ) async {
    await loadMixarFonts();
    for (final width in [640.0, 932.0, 1024.0, 1280.0, 1641.0]) {
      await pumpAppHeader(
        tester,
        width: width,
        desktop: true,
        libraryDrawerEnabled: true,
        fxSlots: [echoSlot(enabled: true)],
      );
      expect(tester.takeException(), isNull, reason: 'width $width');
      expect(headerTappable('Master levels'), findsOneWidget);
      expect(find.byType(WindowTitleBarControls), findsOneWidget);
      expect(find.byType(HeaderLibraryButton), findsOneWidget);
      expect(
        find.byType(HeaderBeatFxGroup),
        width == 640 ? findsNothing : findsOneWidget,
        reason: 'Beat FX fallback presence at $width',
      );
    }

    await pumpAppHeader(
      tester,
      width: 640,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(HeaderBeatFxGroup), findsOneWidget);
    expect(find.byType(HeaderLibraryButton), findsOneWidget);
    expect(find.byType(WindowTitleBarControls), findsNothing);
    await drainFontRelayout(tester);
  });

  testWidgets('932 phone matches the frame with nothing removed', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(
      tester,
      width: 932,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );

    expect(inGroup(find.text('FX')), findsOneWidget);
    expect(inGroup(find.text('Echo')), findsOneWidget);
    expect(inGroup(find.text('1/2')), findsOneWidget);
    expect(inGroup(find.text('50%')), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.byType(HeaderLibraryButton), findsOneWidget);
    expect(find.byKey(const ValueKey('master-meter')), findsOneWidget);
    final levels = tester.getRect(headerTappable('Master levels'));
    final pages = tester.getRect(pagesMenuButton());
    final group = tester.getRect(find.byType(HeaderBeatFxGroup));
    final library = tester.getRect(find.byType(HeaderLibraryButton));
    expect(levels.left, 8);
    expect(library.right, 932 - 8);
    expect(group.right, lessThanOrEqualTo(library.left - 8));
    expect(group.left, greaterThanOrEqualTo(pages.right));
    expect(levels.right, lessThanOrEqualTo(pages.left));
    await drainFontRelayout(tester);
  });

  testWidgets('1024 desktop with library and window controls needs a cut', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(
      tester,
      width: 1024,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(WindowTitleBarControls), findsOneWidget);
    expect(find.byType(HeaderLibraryButton), findsOneWidget);
    final pages = tester.getRect(pagesMenuButton());
    final group = tester.getRect(find.byType(HeaderBeatFxGroup));
    expect(group.left, greaterThanOrEqualTo(pages.right));
    expect(
      inGroup(find.text('50%')),
      findsNothing,
      reason: 'the level percentage is the first thing removed at 1024',
    );
    // Library text is kept after only the percentage goes.
    expect(find.text('Library'), findsOneWidget);
    await drainFontRelayout(tester);
  });

  testWidgets('toggling FX at a constrained width never resets fit state', (
    tester,
  ) async {
    await loadMixarFonts();
    final harness = await pumpAppHeader(
      tester,
      width: 1024,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    expect(tester.takeException(), isNull);
    expect(
      inGroup(find.text('50%')),
      findsNothing,
      reason: '1024 desktop + Library + controls starts at fit step 1',
    );
    final fxOnRect = tester.getRect(headerTappable('FX on'));
    final settingsRect = tester.getRect(headerTappable('Beat FX settings'));
    final groupRect = tester.getRect(find.byType(HeaderBeatFxGroup));

    await tester.tap(headerTappable('FX on'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      expect(
        inGroup(find.text('50%')),
        findsNothing,
        reason: 'turning FX off must not flash the removed percentage ($i)',
      );
      expect(tester.getRect(find.byType(HeaderBeatFxGroup)), groupRect);
    }
    await tester.pumpAndSettle();
    expect(harness.container.read(fxSlotsProvider).single.enabled, isFalse);
    expect(tester.getRect(headerTappable('FX off')), fxOnRect);
    expect(tester.getRect(headerTappable('Beat FX settings')), settingsRect);
    expect(tester.getRect(find.byType(HeaderBeatFxGroup)), groupRect);

    await tester.tap(headerTappable('FX off'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      expect(
        inGroup(find.text('50%')),
        findsNothing,
        reason: 'turning FX on must not flash the removed percentage ($i)',
      );
    }
    await tester.pumpAndSettle();
    expect(harness.container.read(fxSlotsProvider).single.enabled, isTrue);
    expect(tester.getRect(headerTappable('FX on')), fxOnRect);
    expect(tester.getRect(headerTappable('Beat FX settings')), settingsRect);
    expect(tester.getRect(find.byType(HeaderBeatFxGroup)), groupRect);
    await drainFontRelayout(tester);
  });

  testWidgets('fit step 2 drops beat length but keeps Library text and meter', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(
      tester,
      width: 960,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true, divisionNorm: 0)],
    );
    expect(tester.takeException(), isNull);
    expect(inGroup(find.text('50%')), findsNothing);
    expect(inGroup(find.text('1/16')), findsNothing);
    expect(find.text('Library'), findsOneWidget);
    expect(find.byKey(const ValueKey('master-meter')), findsOneWidget);
    expect(find.byType(HeaderBeatFxGroup), findsOneWidget);
    await drainFontRelayout(tester);
  });

  testWidgets('shorter beat division restores beat length at fit step 2', (
    tester,
  ) async {
    await loadMixarFonts();
    final harness = await pumpAppHeader(
      tester,
      width: 1000,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true, divisionNorm: 0)],
    );
    expect(inGroup(find.text('1/16')), findsNothing);
    expect(inGroup(find.text('50%')), findsNothing);
    expect(find.text('Library'), findsOneWidget);

    // '2' is narrower than '1/16': recompute fit and restore beat length.
    applyDeckFx(harness.container, [echoSlot(enabled: true, divisionNorm: 1)]);
    await tester.pumpAndSettle();
    expect(inGroup(find.text('2')), findsOneWidget);
    expect(inGroup(find.text('1/16')), findsNothing);
    expect(
      inGroup(find.text('50%')),
      findsNothing,
      reason: 'step 1 still hides the percentage',
    );
    expect(find.text('Library'), findsOneWidget);

    // Going back to the wide label needs beat length removed again.
    applyDeckFx(harness.container, [echoSlot(enabled: true, divisionNorm: 0)]);
    await tester.pumpAndSettle();
    expect(inGroup(find.text('1/16')), findsNothing);
    expect(inGroup(find.text('50%')), findsNothing);
    expect(find.text('Library'), findsOneWidget);
    await drainFontRelayout(tester);
  });

  testWidgets('fit step 3 drops Library text but keeps the Levels meter', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(
      tester,
      width: 850,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    expect(tester.takeException(), isNull);
    expect(inGroup(find.text('50%')), findsNothing);
    expect(inGroup(find.text('1/2')), findsNothing);
    expect(find.text('Library'), findsNothing);
    expect(find.byType(HeaderLibraryButton), findsOneWidget);
    expect(tester.getSize(find.byType(HeaderLibraryButton)).width, 44);
    expect(find.byKey(const ValueKey('master-meter')), findsOneWidget);
    expect(find.byType(HeaderBeatFxGroup), findsOneWidget);
    await drainFontRelayout(tester);
  });

  testWidgets('fit step 4 drops the Levels meter when the left side is tight', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(tester, width: 250, showFxBar: false);
    expect(tester.takeException(), isNull);
    final levels = headerTappable('Master levels');
    expect(levels, findsOneWidget);
    expect(tester.getSize(levels).width, 40);
    expect(find.byKey(const ValueKey('master-meter')), findsNothing);
    final pages = tester.getRect(pagesMenuButton());
    expect(tester.getRect(levels).right, lessThanOrEqualTo(pages.left));
    expect(find.byType(HeaderBeatFxGroup), findsNothing);
    await drainFontRelayout(tester);
  });

  testWidgets('widening the window restores reduced controls in order', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(
      tester,
      width: 850,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    expect(inGroup(find.text('50%')), findsNothing);
    expect(inGroup(find.text('1/2')), findsNothing);
    expect(find.text('Library'), findsNothing);
    expect(find.byType(HeaderLibraryButton), findsOneWidget);

    tester.view.physicalSize = const Size(1024, 600);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Library'), findsOneWidget);
    expect(inGroup(find.text('1/2')), findsOneWidget);
    expect(inGroup(find.text('50%')), findsNothing);

    tester.view.physicalSize = const Size(1280, 600);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(inGroup(find.text('50%')), findsOneWidget);
    expect(inGroup(find.text('1/2')), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    await drainFontRelayout(tester);
  });

  testWidgets('Levels is always shown, even with Beat FX turned off', (
    tester,
  ) async {
    final seeded = echoSlot(enabled: true, wet: 0.3, divisionNorm: 1);
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      showFxBar: false,
      libraryDrawerEnabled: true,
      fxSlots: [seeded],
    );
    expect(headerTappable('Master levels'), findsOneWidget);
    expect(find.byType(HeaderBeatFxGroup), findsNothing);
    expect(find.byType(HeaderLibraryButton), findsOneWidget);
    int divisionIndex() {
      final slot = harness.container.read(fxSlotsProvider).single;
      return fxDivisionIndexFrom(slot.params);
    }

    final beforeDivision = divisionIndex();
    expect(harness.container.read(fxSlotsProvider).single.enabled, isTrue);
    expect(
      harness.container.read(fxSlotsProvider).single.wet,
      closeTo(0.3, 1e-6),
    );
    expect(beforeDivision, fxDivisionIndexFrom([1.0]));
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    final after = harness.container.read(fxSlotsProvider).single;
    expect(after.enabled, isTrue);
    expect(after.wet, closeTo(0.3, 1e-6));
    expect(divisionIndex(), beforeDivision);
    expect(after.kind, FxKind.echo);
    expect(harness.engine.fxUnitSlotEnabled, isEmpty);
    expect(harness.engine.fxUnitSlots, isEmpty);
    expect(harness.engine.fxUnitWets, isEmpty);
    expect(harness.engine.fxUnitParams, isEmpty);
  });

  testWidgets('header height follows desktop versus touch', (tester) async {
    await pumpAppHeader(tester, width: 932, desktop: true);
    expect(kAppHeaderHeight, 40);
    expect(tester.getSize(find.byType(AppHeader)).height, 40);

    await pumpAppHeader(tester, width: 932);
    expect(kAppHeaderHeight, 48);
    expect(tester.getSize(find.byType(AppHeader)).height, 48);
  });

  testWidgets('panels switch with one press and other buttons still work', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );

    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    expect(find.byType(BeatFxPanel), findsNothing);

    // One press closes Levels and opens Beat FX.
    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(find.byType(BeatFxPanel), findsOneWidget);

    // One press switches back.
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    expect(find.byType(BeatFxPanel), findsNothing);

    // The FX arm button works and closes the panel in the same press.
    await tester.tap(headerTappable('FX on'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(harness.engine.fxUnitSlotEnabled, [(0, false)]);

    // Opening the library drawer closes the panel and still opens the drawer.
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    await tester.tap(headerTappable('Library'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(harness.container.read(libraryDrawerOpenProvider), isTrue);

    // Opening the pages menu closes the panel and still opens the menu.
    harness.container.read(libraryDrawerOpenProvider.notifier).set(false);
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    await tester.tap(pagesMenuButton());
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(find.byType(MixarMenuPanel), findsOneWidget);
  });

  testWidgets('opening the library from code closes a panel too', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      libraryDrawerEnabled: true,
    );
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);

    harness.container.read(libraryDrawerOpenProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
  });

  testWidgets('pointer-opened panel focused into it returns focus on Escape', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 932, height: 600);
    final trigger = headerTappable('Master levels');
    final triggerNode = tester.widget<MTappable>(trigger).focusNode!;
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    expect(triggerNode.hasFocus, isFalse);

    final panelFocus = tester
        .widget<Focus>(
          find.descendant(
            of: find.byType(LevelsPanel),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Focus &&
                  widget.focusNode?.debugLabel == 'Levels panel',
            ),
          ),
        )
        .focusNode!;
    panelFocus.requestFocus();
    await tester.pump();
    expect(panelFocus.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(triggerNode.hasFocus, isTrue);

    // Outside presses with focus inside the panel restore the trigger too.
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    panelFocus.requestFocus();
    await tester.pump();
    await tester.tapAt(const Offset(900, 500));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(triggerNode.hasFocus, isTrue);
  });

  testWidgets('turning showFxBar off closes an open Beat FX panel', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsOneWidget);

    setShowFxBar(harness, false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(BeatFxPanel), findsNothing);
    expect(find.byType(HeaderBeatFxGroup), findsNothing);
    expect(headerTappable('Master levels'), findsOneWidget);

    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning showFxBar off moves Beat FX focus to Levels', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    final settingsTrigger = headerTappable('Beat FX settings');
    final settingsNode = tester.widget<MTappable>(settingsTrigger).focusNode!;
    settingsNode.requestFocus();
    await tester.pump();
    expect(settingsNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsOneWidget);
    expect(focusIsInside<BeatFxPanel>(), isTrue);

    setShowFxBar(harness, false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(BeatFxPanel), findsNothing);
    expect(find.byType(HeaderBeatFxGroup), findsNothing);
    final levelsNode = tester
        .widget<MTappable>(headerTappable('Master levels'))
        .focusNode!;
    expect(levelsNode.hasFocus, isTrue);
    expect(focusIsInside<BeatFxPanel>(), isFalse);

    // Turning Beat FX back on rebuilds the group cleanly and can open again.
    setShowFxBar(harness, true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(headerTappable('Beat FX settings'), findsOneWidget);
    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('outside press and Escape close the open panel', (tester) async {
    await pumpAppHeader(tester, width: 932, height: 600);

    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    await tester.tapAt(const Offset(900, 500));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);

    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsOneWidget);
    await tester.tapAt(const Offset(900, 500));
    await tester.pumpAndSettle();
    expect(find.byType(BeatFxPanel), findsNothing);

    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
  });

  testWidgets(
    'keyboard open focuses the panel and Escape restores the trigger',
    (tester) async {
      await pumpAppHeader(tester, width: 932, height: 600);

      final levelsTrigger = tester.widget<MTappable>(
        headerTappable('Master levels'),
      );
      final levelsNode = levelsTrigger.focusNode!;
      levelsNode.requestFocus();
      await tester.pump();
      expect(levelsNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(LevelsPanel), findsOneWidget);
      expect(focusIsInside<LevelsPanel>(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(LevelsPanel), findsNothing);
      expect(levelsNode.hasFocus, isTrue);

      final fxSettingsNode = tester
          .widget<MTappable>(headerTappable('Beat FX settings'))
          .focusNode!;
      fxSettingsNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(BeatFxPanel), findsOneWidget);
      expect(focusIsInside<BeatFxPanel>(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(BeatFxPanel), findsNothing);
      expect(fxSettingsNode.hasFocus, isTrue);
    },
  );

  testWidgets('panel geometry matches the frames and stays inside the window', (
    tester,
  ) async {
    await pumpAppHeader(
      tester,
      width: 932,
      height: 600,
      fxSlots: [echoSlot(enabled: true)],
    );
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    final levels = tester.getRect(find.byType(LevelsPanel));
    expect(levels.left, 8);
    expect(levels.top, 54);
    expect(levels.width, 360);
    expect(levels.height, closeTo(296, 0.5));

    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    final fx = tester.getRect(find.byType(BeatFxPanel));
    expect(fx.top, 54);
    expect(fx.width, 360);
    expect(fx.right, 932 - 8);
    expect(fx.left, 932 - 8 - 360);
    expect(fx.height, closeTo(302, 0.5));
  });

  testWidgets('desktop panel keeps the shared right edge margin', (
    tester,
  ) async {
    await pumpAppHeader(
      tester,
      width: 932,
      height: 600,
      desktop: true,
      libraryDrawerEnabled: true,
      fxSlots: [echoSlot(enabled: true)],
    );
    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    final desktopFx = tester.getRect(find.byType(BeatFxPanel));
    expect(desktopFx.top, 46);
    expect(desktopFx.right, 932 - 8);
    expect(desktopFx.width, 360);
    expect(tester.getRect(find.byType(WindowTitleBarControls)).right, 932);
  });

  testWidgets('a narrow window clamps a panel inside both margins', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 320, height: 600);
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    final narrow = tester.getRect(find.byType(LevelsPanel));
    expect(tester.takeException(), isNull);
    expect(narrow.left, greaterThanOrEqualTo(8));
    expect(narrow.right, lessThanOrEqualTo(320 - 8));
  });

  testWidgets('panel scrolls when the window leaves less room below the bar', (
    tester,
  ) async {
    await pumpAppHeader(tester, width: 932, height: 240);
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    final panel = find.byType(LevelsPanel);
    expect(panel, findsOneWidget);
    final rect = tester.getRect(panel);
    expect(tester.takeException(), isNull);
    expect(rect.top, 54);
    expect(rect.bottom, lessThanOrEqualTo(240 - 8));
    expect(
      find.descendant(of: panel, matching: find.byType(SingleChildScrollView)),
      findsOneWidget,
    );
    final cue = find.descendant(of: panel, matching: find.text('Cue'));
    final before = tester.getRect(cue).top;
    await tester.drag(find.text('Master').first, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getRect(cue).top, lessThan(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'desktop drag area moves and maximizes the window without stealing buttons',
    (tester) async {
      var starts = 0;
      var doubles = 0;
      final hooks = HeaderWindowDragHooks(
        startDragging: () => starts++,
        performTitleBarDoubleClick: () => doubles++,
      );
      await pumpAppHeader(
        tester,
        width: 932,
        desktop: true,
        libraryDrawerEnabled: true,
        fxSlots: [echoSlot(enabled: true)],
        dragHooks: hooks,
      );
      expect(find.byType(HeaderDragArea), findsOneWidget);

      // Button presses and drags never move the window.
      await tester.tap(headerTappable('FX on'));
      await tester.pumpAndSettle();
      await tester.tap(headerTappable('Master levels'));
      await tester.pumpAndSettle();
      expect(find.byType(LevelsPanel), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final buttonDrag = await tester.startGesture(
        tester.getCenter(headerTappable('Master levels')),
      );
      await buttonDrag.moveBy(const Offset(30, 0));
      await tester.pump();
      await buttonDrag.up();
      await tester.pumpAndSettle();
      expect(starts, 0);
      expect(doubles, 0);

      final levels = tester.getRect(headerTappable('Master levels'));
      final pages = tester.getRect(pagesMenuButton());
      final empty = Offset(
        (levels.right + pages.left) / 2,
        tester.getRect(find.byType(AppHeader)).center.dy,
      );
      expect(empty.dx, greaterThan(levels.right));
      expect(empty.dx, lessThan(pages.left));

      final drag = await tester.startGesture(empty);
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(starts, 1);
      await drag.up();
      await tester.pump();
      expect(doubles, 0);

      // A drag past the threshold clears the click history: the next single
      // press does not pair with the drag's pointer-down as a double-click.
      await tester.tapAt(empty);
      await tester.pump(const Duration(milliseconds: 50));
      expect(doubles, 0);
      await tester.tapAt(empty);
      await tester.pump(const Duration(milliseconds: 50));
      expect(doubles, 1);
      expect(starts, 1);
    },
  );

  testWidgets('panels hold four decks at text scale 1.3 in 360px', (
    tester,
  ) async {
    await loadMixarFonts();
    await pumpAppHeader(
      tester,
      width: 932,
      textScale: 1.3,
      libraryDrawerEnabled: true,
      numDecks: 4,
      fxSlots: [echoSlot(enabled: true)],
    );
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    final levelsPanel = find.byType(LevelsPanel);
    expect(levelsPanel, findsOneWidget);
    expect(tester.takeException(), isNull);
    final levelsRect = tester.getRect(levelsPanel);
    expect(levelsRect.width, 360);
    final divider = tester.getRect(
      find.byKey(const ValueKey('levels-divider')),
    );
    expect(divider.left, levelsRect.left);
    expect(divider.width, levelsRect.width);

    await tester.tap(headerTappable('Beat FX settings'));
    await tester.pumpAndSettle();
    final fxPanel = find.byType(BeatFxPanel);
    expect(fxPanel, findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(fxPanel).width, 360);
    for (final letter in ['A', 'B', 'C', 'D']) {
      expect(headerTappable('FX route Deck $letter'), findsOneWidget);
    }
    expect(
      find.descendant(of: fxPanel, matching: find.text('50%')),
      findsOneWidget,
    );
    await drainFontRelayout(tester);
  });

  testWidgets('narrow clamped panels hold four decks at text scale 1.3', (
    tester,
  ) async {
    await loadMixarFonts();
    final harness = await pumpAppHeader(
      tester,
      width: 320,
      textScale: 1.3,
      numDecks: 4,
      fxSlots: [echoSlot(enabled: true)],
    );
    await tester.tap(headerTappable('Master levels'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
    final levels = tester.getRect(find.byType(LevelsPanel));
    expect(levels.width, 320 - 16);
    expect(levels.left, greaterThanOrEqualTo(8));
    expect(levels.right, lessThanOrEqualTo(320 - 8));

    harness.container
        .read(headerPanelProvider.notifier)
        .open(HeaderPanel.beatFx);
    await tester.pumpAndSettle();
    expect(find.byType(LevelsPanel), findsNothing);
    expect(find.byType(BeatFxPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
    final fx = tester.getRect(find.byType(BeatFxPanel));
    expect(fx.width, 320 - 16);
    expect(fx.left, greaterThanOrEqualTo(8));
    expect(fx.right, lessThanOrEqualTo(320 - 8));
    for (final letter in ['A', 'B', 'C', 'D']) {
      expect(headerTappable('FX route Deck $letter'), findsOneWidget);
    }
    await drainFontRelayout(tester);
  });

  testWidgets('a non-mixer page keeps the back button in the Levels slot', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      tab: ShellTab.settings,
    );
    expect(headerTappable('Master levels'), findsNothing);
    expect(find.byType(HeaderBeatFxGroup), findsNothing);
    expect(find.byType(HeaderLibraryButton), findsNothing);
    expect(harness.container.read(engineRunningProvider), isTrue);
  });

  testWidgets(
    'settings search field exists only on Settings at 640 and wider',
    (tester) async {
      await pumpAppHeader(tester, width: 639, tab: ShellTab.settings);
      expect(find.byType(SettingsSearchField), findsNothing);

      await pumpAppHeader(tester, width: 640, tab: ShellTab.settings);
      expect(find.byType(SettingsSearchField), findsOneWidget);

      await pumpAppHeader(tester, width: 1280);
      expect(find.byType(SettingsSearchField), findsNothing);
    },
  );

  testWidgets(
    'settings search field sits right and never overlaps the pages menu',
    (tester) async {
      await loadMixarFonts();
      for (final width in [640.0, 932.0, 1280.0]) {
        for (final desktop in [false, true]) {
          await pumpAppHeader(
            tester,
            width: width,
            desktop: desktop,
            tab: ShellTab.settings,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '$width desktop=$desktop',
          );
          final search = tester.getRect(find.byType(SettingsSearchField));
          final pages = tester.getRect(pagesMenuButton());
          expect(
            search.left,
            greaterThanOrEqualTo(pages.right),
            reason: '$width desktop=$desktop',
          );
          expect(search.width, lessThanOrEqualTo(220));
          expect(
            search.width,
            greaterThanOrEqualTo(140),
            reason: '$width desktop=$desktop',
          );
          if (desktop) {
            final controls = tester.getRect(
              find.byType(WindowTitleBarControls),
            );
            expect(
              search.right,
              moreOrLessEquals(controls.left - 12),
              reason: '$width desktop',
            );
            expect(search.height, 32);
            expect(
              find.text('Ctrl F'),
              findsOneWidget,
              reason: 'desktop hint stays visible while empty at $width',
            );
          } else {
            expect(search.right, moreOrLessEquals(width - 8));
            expect(search.height, 36);
          }
          if (width >= 932) {
            expect(search.width, 220, reason: '$width desktop=$desktop');
          }
        }
      }
    },
  );

  testWidgets('Ctrl and Cmd F focus the settings search field', (tester) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      desktop: true,
      tab: ShellTab.settings,
    );
    final field = tester.widget<SettingsSearchField>(
      find.byType(SettingsSearchField),
    );
    expect(field.focusNode.hasFocus, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(field.focusNode.hasFocus, isTrue);
    expect(harness.container.read(settingsSearchProvider).focused, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(field.focusNode.hasFocus, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(field.focusNode.hasFocus, isTrue);
  });

  testWidgets(
    'search text gets primary outline and a clear button; Esc clears then leaves',
    (tester) async {
      final harness = await pumpAppHeader(
        tester,
        width: 932,
        desktop: true,
        tab: ShellTab.settings,
      );
      final l10n = lookupAppLocalizations(const Locale('en'));
      final field = tester.widget<SettingsSearchField>(
        find.byType(SettingsSearchField),
      );
      field.focusNode.requestFocus();
      await tester.pump();

      expect(find.text('Ctrl F'), findsOneWidget);
      expect(find.bySemanticsLabel(l10n.settingsSearchClear), findsNothing);

      await tester.enterText(find.byType(MixarInput), 'theme');
      await tester.pumpAndSettle();
      expect(harness.container.read(settingsSearchProvider).query, 'theme');
      expect(find.text('Ctrl F'), findsNothing);
      expect(find.bySemanticsLabel(l10n.settingsSearchClear), findsOneWidget);

      final decoration =
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: find.byType(SettingsSearchField),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(decoration.color, MixarThemeData.dark().colors.fieldRaised);
      expect(
        (decoration.border! as Border).top.color,
        MixarThemeData.dark().colors.primary,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(harness.container.read(settingsSearchProvider).query, isEmpty);
      expect(field.focusNode.hasFocus, isTrue);
      expect(find.text('Ctrl F'), findsOneWidget);
      expect(find.bySemanticsLabel(l10n.settingsSearchClear), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field.focusNode.hasFocus, isFalse);
      expect(harness.container.read(settingsSearchProvider).focused, isFalse);
    },
  );

  testWidgets('the clear button clears the query and keeps focus', (
    tester,
  ) async {
    final harness = await pumpAppHeader(
      tester,
      width: 932,
      tab: ShellTab.settings,
    );
    final l10n = lookupAppLocalizations(const Locale('en'));
    final field = tester.widget<SettingsSearchField>(
      find.byType(SettingsSearchField),
    );
    field.focusNode.requestFocus();
    await tester.pump();
    await tester.enterText(find.byType(MixarInput), 'buffer');
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel(l10n.settingsSearchClear));
    await tester.pumpAndSettle();

    expect(harness.container.read(settingsSearchProvider).query, isEmpty);
    expect(field.controller.text, isEmpty);
    expect(field.focusNode.hasFocus, isTrue);
    expect(find.bySemanticsLabel(l10n.settingsSearchClear), findsNothing);
    expect(find.text('Ctrl F'), findsNothing, reason: 'touch bar has no hint');
  });

  testWidgets(
    'settings search field fits pt_BR at text scale 1.3 without overflow',
    (tester) async {
      await loadMixarFonts();
      for (final desktop in [false, true]) {
        await pumpAppHeader(
          tester,
          width: 640,
          desktop: desktop,
          textScale: 1.3,
          tab: ShellTab.settings,
          locale: const Locale('pt', 'BR'),
        );
        expect(tester.takeException(), isNull, reason: 'desktop=$desktop');
        final search = tester.getRect(find.byType(SettingsSearchField));
        final pages = tester.getRect(pagesMenuButton());
        expect(search.left, greaterThanOrEqualTo(pages.right));
        expect(search.width, greaterThanOrEqualTo(140));
        expect(find.text('Pesquisar configurações'), findsOneWidget);
        expect(find.text('Ctrl F'), desktop ? findsOneWidget : findsNothing);
      }
    },
  );

  testWidgets('settings search placeholder follows pt_BR', (tester) async {
    await pumpAppHeader(
      tester,
      width: 932,
      tab: ShellTab.settings,
      locale: const Locale('pt', 'BR'),
    );
    expect(find.text('Pesquisar configurações'), findsOneWidget);
  });

  test('title bar search fill token is lighter than the dark bar', () {
    expect(MixarThemeData.dark().colors.fieldRaised, const Color(0xFF232328));
    expect(
      MixarThemeData.light().colors.fieldRaised,
      const Color(0xFFFAF9F6),
    );
  });
}
