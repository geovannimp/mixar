import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_controllers_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'support/mixar_material_app.dart';

void main() {
  const previewKey = ValueKey('preview');

  Future<void> pumpTile(
    WidgetTester tester, {
    required OnboardingLayoutMode mode,
    required Widget tile,
    double maxWidth = 600,
    MixarThemeData? theme,
  }) async {
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: theme ?? MixarThemeData.dark(),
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
    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump(const Duration(milliseconds: 50));
    expect(taps, 0);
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
  });
}
