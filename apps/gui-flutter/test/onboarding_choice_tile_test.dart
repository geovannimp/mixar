import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_appearance_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_controllers_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  const previewKey = ValueKey('preview');

  Future<void> pumpTile(
    WidgetTester tester, {
    required OnboardingLayoutMode mode,
    required Widget tile,
    double maxWidth = 600,
    MixarThemeData? theme,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: theme ?? MixarThemeData.dark(),
        locale: locale,
        home: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: OnboardingLayoutScope(mode: mode, child: tile),
          ),
        ),
      ),
    );
  }

  Future<void> pumpBox(
    WidgetTester tester,
    Widget child, {
    required Size size,
  }) async {
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: Center(
          child: SizedBox.fromSize(size: size, child: child),
        ),
      ),
    );
  }

  Future<void> pumpStep(
    WidgetTester tester,
    Widget child, {
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: ProviderScope(
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: OnboardingLayoutScope(
                mode: onboardingLayoutModeFor(size),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const controllerFixtures = [
    DetectedController(
      portName: 'Deck A MIDI 1',
      mappingName: 'Pioneer DDJ-400',
      deviceId: 'pioneer.ddj-400',
    ),
    DetectedController(
      portName: 'Deck B MIDI 1',
      mappingName: 'Pioneer DDJ-SB3',
      deviceId: 'pioneer.ddj-sb3',
    ),
    DetectedController(
      portName: 'Deck C MIDI 1',
      mappingName: 'Pioneer DDJ-SX',
      deviceId: 'pioneer.ddj-sx',
    ),
    DetectedController(
      portName: 'Deck D MIDI 1',
      mappingName: 'Pioneer DDJ-FLX4',
      deviceId: 'pioneer.ddj-flx4',
    ),
  ];

  BoxDecoration? foregroundBorder(WidgetTester tester) {
    final boxes = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byType(DecoratedBox),
      ),
    );
    for (final box in boxes) {
      final decoration = box.decoration;
      if (decoration is BoxDecoration && decoration.border != null) {
        return decoration;
      }
    }
    return null;
  }

  Color? tileFill(WidgetTester tester) => tester
      .widgetList<ColoredBox>(
        find.descendant(
          of: find.byType(OnboardingChoiceTile),
          matching: find.byType(ColoredBox),
        ),
      )
      .first
      .color;

  Future<Uint8List> rasterize(
    WidgetTester tester,
    OnboardingAppPicturePainter painter,
    Size size,
  ) async {
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      painter.paint(ui.Canvas(recorder), size);
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(
          size.width.round(),
          size.height.round(),
        );
        try {
          final data = await image.toByteData();
          return data!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    });
    return bytes!;
  }

  ({int r, int g, int b, int a}) pixel(
    Uint8List bytes,
    int width,
    int x,
    int y,
  ) {
    final offset = (y * width + x) * 4;
    return (
      r: bytes[offset],
      g: bytes[offset + 1],
      b: bytes[offset + 2],
      a: bytes[offset + 3],
    );
  }

  double luminance(({int r, int g, int b, int a}) colour) =>
      0.2126 * colour.r + 0.7152 * colour.g + 0.0722 * colour.b;

  testWidgets('choice tile is a 372 card on wide windows', (tester) async {
    final theme = MixarThemeData.dark();
    var taps = 0;
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.wide,
      theme: theme,
      tile: OnboardingChoiceTile(
        title: 'Light',
        subtitle: 'For bright rooms',
        leadingIcon: LucideIcons.sun,
        preview: const SizedBox.expand(key: previewKey),
        onPress: () => taps++,
      ),
    );

    expect(
      tester.getSize(find.byType(OnboardingChoiceTile)),
      const Size(372, 288),
    );
    expect(tester.getSize(find.byKey(previewKey)), const Size(372, 200));
    expect(find.byIcon(LucideIcons.sun), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);

    expect(tileFill(tester), theme.colors.card);
    final border = foregroundBorder(tester)!;
    final side = (border.border! as Border).top;
    expect(side.color, MixarZinc.s700);
    expect(side.width, 1);

    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('choice tile honours a custom card width', (tester) async {
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.wide,
      maxWidth: 600,
      tile: OnboardingChoiceTile(
        title: 'Import',
        width: 460,
        preview: const SizedBox.expand(),
        onPress: () {},
      ),
    );
    expect(
      tester.getSize(find.byType(OnboardingChoiceTile)),
      const Size(460, 288),
    );
  });

  testWidgets('selected card uses tint, primary border and check mark', (
    tester,
  ) async {
    final theme = MixarThemeData.light();
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.wide,
      theme: theme,
      tile: OnboardingChoiceTile(
        title: 'Dark',
        subtitle: 'For dark booths',
        leadingIcon: LucideIcons.moon,
        preview: const SizedBox.expand(),
        selected: true,
        onPress: () {},
      ),
    );

    expect(tileFill(tester), theme.colors.primaryTint);
    final border = foregroundBorder(tester)!;
    final side = (border.border! as Border).top;
    expect(side.color, theme.colors.primary);
    expect(side.width, 2);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    final leading = tester.widget<Icon>(find.byIcon(LucideIcons.moon));
    expect(leading.color, theme.colors.primary);
    final title = tester.widget<Text>(find.text('Dark'));
    expect(title.style!.color, theme.colors.primary);
  });

  testWidgets('row layout is 88 high with a 134 preview and no leading icon', (
    tester,
  ) async {
    for (final mode in [
      OnboardingLayoutMode.narrow,
      OnboardingLayoutMode.short,
    ]) {
      await pumpTile(
        tester,
        mode: mode,
        maxWidth: 342,
        tile: OnboardingChoiceTile(
          title: 'System',
          subtitle: 'Follows your computer',
          leadingIcon: LucideIcons.monitor,
          preview: const SizedBox.expand(key: previewKey),
          onPress: () {},
        ),
      );
      expect(
        tester.getSize(find.byType(OnboardingChoiceTile)),
        const Size(342, 88),
      );
      expect(tester.getSize(find.byKey(previewKey)), const Size(134, 88));
      expect(find.byIcon(LucideIcons.monitor), findsNothing);
    }
  });

  testWidgets('row selected state shows the check after the text', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.narrow,
      maxWidth: 342,
      theme: theme,
      tile: OnboardingChoiceTile(
        title: 'Pioneer DDJ-400',
        subtitle: 'Trusted. Connects by itself.',
        preview: const SizedBox.expand(),
        selected: true,
        onPress: () {},
      ),
    );
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    expect(
      tester.getCenter(find.byIcon(LucideIcons.check)).dx,
      greaterThan(tester.getCenter(find.text('Pioneer DDJ-400')).dx),
    );
  });

  testWidgets('choice tile exposes one button label and selected semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.wide,
      tile: OnboardingChoiceTile(
        title: 'Light',
        subtitle: 'For bright rooms',
        preview: const SizedBox.expand(),
        selected: true,
        onPress: () {},
      ),
    );
    expect(find.bySemanticsLabel('Light. For bright rooms'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Light. For bright rooms')),
      isSemantics(
        label: 'Light. For bright rooms',
        isButton: true,
        isSelected: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('busy tile shows a loader and disables taps', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.wide,
      tile: OnboardingChoiceTile(
        title: 'Rekordbox',
        subtitle: 'Importing',
        preview: const SizedBox.expand(),
        selected: true,
        busy: true,
        onPress: () => taps++,
      ),
    );
    expect(find.byType(MLoader), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);
    expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
    expect(find.bySemanticsLabel('Rekordbox. Importing'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Loading…')),
      isSemantics(
        label: 'Loading…',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        isLiveRegion: true,
      ),
    );
    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump(const Duration(milliseconds: 50));
    expect(taps, 0);
    semantics.dispose();
  });

  testWidgets('busy tile uses localized loading semantics in Portuguese', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTile(
      tester,
      locale: const Locale('pt', 'BR'),
      mode: OnboardingLayoutMode.wide,
      tile: OnboardingChoiceTile(
        title: 'Rekordbox',
        subtitle: 'Importar',
        preview: const SizedBox.expand(),
        busy: true,
        onPress: () {},
      ),
    );
    expect(find.bySemanticsLabel('Carregando…'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading…'), findsNothing);
    semantics.dispose();
  });

  testWidgets('choice tile activates from the keyboard', (tester) async {
    var taps = 0;
    await pumpTile(
      tester,
      mode: OnboardingLayoutMode.wide,
      tile: OnboardingChoiceTile(
        title: 'Dark',
        subtitle: 'For dark booths',
        preview: const SizedBox.expand(),
        onPress: () => taps++,
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('appearance cards stay in one row and shrink to fit on wide', (
    tester,
  ) async {
    for (final (size, expectedWidth) in [
      (const Size(1360, 800), 372.0),
      (const Size(1280, 800), 1072 / 3),
      (const Size(1024, 768), 272.0),
    ]) {
      await pumpStep(
        tester,
        OnboardingAppearanceStep(
          draft: defaultAppSettings(),
          onChanged: (_) {},
        ),
        size: size,
      );

      final tiles = find.byType(OnboardingChoiceTile);
      expect(tiles, findsNWidgets(3));
      final rects = [
        for (var index = 0; index < 3; index++) tester.getRect(tiles.at(index)),
      ];
      for (var index = 0; index < 3; index++) {
        expect(rects[index].top, rects[0].top);
        expect(rects[index].width, closeTo(expectedWidth, 0.01));
        expect(rects[index].height, 288);
        if (index > 0) {
          expect(rects[index].left - rects[index - 1].right, closeTo(24, 0.01));
        }
      }
      expect(
        tester.getTopLeft(find.text('System')).dx,
        lessThan(tester.getTopLeft(find.text('Light')).dx),
      );
      expect(
        tester.getTopLeft(find.text('Light')).dx,
        lessThan(tester.getTopLeft(find.text('Dark')).dx),
      );
      expect(rects[0].left, closeTo(size.width - rects[2].right, 0.01));
      expect(rects[0].left, greaterThanOrEqualTo(80));
      expect(rects[2].right, lessThanOrEqualTo(size.width - 80));
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.maxScrollExtent, 0);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('controller cards fit up to three per row on wide windows', (
    tester,
  ) async {
    for (final (size, expectedWidth) in [
      (const Size(1280, 800), 1072 / 3),
      (const Size(1024, 768), 272.0),
    ]) {
      await pumpStep(
        tester,
        OnboardingControllersStep(
          draft: defaultAppSettings(),
          controllers: controllerFixtures.take(3).toList(),
          onChanged: (_) {},
        ),
        size: size,
      );

      final tiles = find.byType(OnboardingChoiceTile);
      expect(tiles, findsNWidgets(3));
      final rects = [
        for (var index = 0; index < 3; index++) tester.getRect(tiles.at(index)),
      ];
      for (var index = 0; index < 3; index++) {
        expect(rects[index].top, rects[0].top);
        expect(rects[index].width, closeTo(expectedWidth, 0.01));
        expect(rects[index].height, 288);
        if (index > 0) {
          expect(rects[index].left - rects[index - 1].right, closeTo(24, 0.01));
        }
      }
      expect(
        tester.getTopLeft(find.text('Pioneer DDJ-400')).dx,
        lessThan(tester.getTopLeft(find.text('Pioneer DDJ-SB3')).dx),
      );
      expect(
        tester.getTopLeft(find.text('Pioneer DDJ-SB3')).dx,
        lessThan(tester.getTopLeft(find.text('Pioneer DDJ-SX')).dx),
      );
      expect(rects[0].left, closeTo(size.width - rects[2].right, 0.01));
      expect(rects[0].left, greaterThanOrEqualTo(80));
      expect(rects[2].right, lessThanOrEqualTo(size.width - 80));
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.maxScrollExtent, 0);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('more than three controller cards wrap onto a centered row', (
    tester,
  ) async {
    await pumpStep(
      tester,
      OnboardingControllersStep(
        draft: defaultAppSettings(),
        controllers: controllerFixtures,
        onChanged: (_) {},
      ),
      size: const Size(1280, 800),
    );

    final tiles = find.byType(OnboardingChoiceTile);
    expect(tiles, findsNWidgets(4));
    final rects = [
      for (var index = 0; index < 4; index++) tester.getRect(tiles.at(index)),
    ];
    expect(rects[1].top, rects[0].top);
    expect(rects[2].top, rects[0].top);
    expect(rects[0].width, closeTo(1072 / 3, 0.01));
    expect(rects[1].width, closeTo(rects[0].width, 0.01));
    expect(rects[2].width, closeTo(rects[0].width, 0.01));
    expect(rects[3].top - rects[0].bottom, closeTo(24, 0.01));
    expect(rects[3].width, 372);
    expect(rects[3].center.dx, closeTo(640, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('controller without a device id renders disabled', (
    tester,
  ) async {
    var changes = 0;
    const controller = DetectedController(
      portName: 'Pioneer DDJ-400 MIDI 1',
      mappingName: 'Pioneer DDJ-400',
    );
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: OnboardingLayoutScope(
            mode: OnboardingLayoutMode.wide,
            child: OnboardingControllersStep(
              draft: defaultAppSettings(),
              controllers: const [controller],
              onChanged: (_) => changes++,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Pioneer DDJ-400'), findsOneWidget);
    expect(find.byType(OnboardingChoiceTile), findsOneWidget);
    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    expect(changes, 0);
    expect(find.byType(OnboardingAppPicture), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('app picture paints blocks and repaints for its inputs', (
    tester,
  ) async {
    await pumpBox(
      tester,
      const OnboardingAppPicture(accentPalette: MixarAccentPalette.teal),
      size: const Size(372, 200),
    );
    expect(tester.takeException(), isNull);
    final first =
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(OnboardingAppPicture),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as OnboardingAppPicturePainter;
    expect(first.accentPalette, MixarAccentPalette.teal);
    expect(first.brightness, Brightness.light);
    expect(first.systemSplit, isFalse);
    expect(
      find.descendant(
        of: find.byType(OnboardingAppPicture),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );

    await pumpBox(
      tester,
      const OnboardingAppPicture(
        accentPalette: MixarAccentPalette.violet,
        systemSplit: true,
      ),
      size: const Size(372, 200),
    );
    expect(tester.takeException(), isNull);
    final second =
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(OnboardingAppPicture),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as OnboardingAppPicturePainter;
    expect(second.accentPalette, MixarAccentPalette.violet);
    expect(second.systemSplit, isTrue);
    expect(second.shouldRepaint(first), isTrue);
    expect(
      second.shouldRepaint(
        const OnboardingAppPicturePainter(
          accentPalette: MixarAccentPalette.violet,
          brightness: Brightness.light,
          systemSplit: true,
        ),
      ),
      isFalse,
    );

    await pumpBox(
      tester,
      const OnboardingAppPicture(
        accentPalette: MixarAccentPalette.orange,
        brightness: Brightness.dark,
      ),
      size: const Size(134, 88),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('app picture letterboxes and centers the row preview', (
    tester,
  ) async {
    const painter = OnboardingAppPicturePainter(
      accentPalette: MixarAccentPalette.teal,
      brightness: Brightness.dark,
      systemSplit: false,
    );
    const width = 134;
    final bytes = await rasterize(tester, painter, const Size(134, 88));

    // 372x200 contained in 134x88 is 134x72, centered with 8px top and bottom.
    expect(pixel(bytes, width, 67, 2).a, 0);
    expect(pixel(bytes, width, 67, 85).a, 0);
    expect(pixel(bytes, width, 67, 44).a, 255);
    expect(pixel(bytes, width, 0, 44).a, 255);
    expect(pixel(bytes, width, 133, 44).a, 255);
  });

  testWidgets('system app picture splits at the centered row midpoint', (
    tester,
  ) async {
    const painter = OnboardingAppPicturePainter(
      accentPalette: MixarAccentPalette.teal,
      brightness: Brightness.light,
      systemSplit: true,
    );
    const width = 134;
    final bytes = await rasterize(tester, painter, const Size(134, 88));

    // The split sits at x = 67. At y = 74 the canonical picture is on an empty
    // library card: dark ink on the left, light ink on the right.
    final left = pixel(bytes, width, 40, 74);
    final justLeft = pixel(bytes, width, 60, 74);
    final justRight = pixel(bytes, width, 74, 74);
    final right = pixel(bytes, width, 94, 74);
    expect(left.a, 255);
    expect(right.a, 255);
    expect(luminance(left), lessThan(80));
    expect(luminance(justLeft), lessThan(80));
    expect(luminance(justRight), greaterThan(200));
    expect(luminance(right), greaterThan(200));

    // Letterboxing is still transparent above and below the contained art.
    expect(pixel(bytes, width, 67, 2).a, 0);
    expect(pixel(bytes, width, 67, 85).a, 0);
  });

  testWidgets('controller picture draws three muted glyphs and scales down', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpBox(
      tester,
      const OnboardingControllerPicture(),
      size: const Size(372, 200),
    );
    expect(find.byIcon(LucideIcons.disc3), findsNWidgets(2));
    expect(find.byIcon(LucideIcons.slidersVertical), findsOneWidget);
    final large = tester.widget<Icon>(find.byIcon(LucideIcons.disc3).first);
    expect(large.size, 72);
    expect(large.color, theme.colors.mutedForeground);
    expect(tester.takeException(), isNull);

    await pumpBox(
      tester,
      const OnboardingControllerPicture(),
      size: const Size(134, 88),
    );
    expect(tester.takeException(), isNull);
    expect(find.byIcon(LucideIcons.disc3), findsNWidgets(2));
    expect(find.byIcon(LucideIcons.slidersVertical), findsOneWidget);
    expect(
      tester.getSize(find.byType(OnboardingControllerPicture)),
      const Size(134, 88),
    );
    const rowScale = 134 / 372;
    final discs = find.byIcon(LucideIcons.disc3);
    final discRects = [
      tester.getRect(discs.at(0)),
      tester.getRect(discs.at(1)),
    ];
    for (final rect in discRects) {
      expect(rect.width, closeTo(72 * rowScale, 0.01));
      expect(rect.height, closeTo(72 * rowScale, 0.01));
    }
    final slidersRect = tester.getRect(
      find.byIcon(LucideIcons.slidersVertical),
    );
    expect(slidersRect.width, closeTo(64 * rowScale, 0.01));
    expect(slidersRect.height, closeTo(64 * rowScale, 0.01));
    final box = tester.getRect(find.byType(OnboardingControllerPicture));
    expect(discRects[0].left, greaterThanOrEqualTo(box.left));
    expect(discRects[1].right, lessThanOrEqualTo(box.right));
    expect(discRects[0].top, greaterThanOrEqualTo(box.top));
    expect(discRects[0].bottom, lessThanOrEqualTo(box.bottom));
  });
}
