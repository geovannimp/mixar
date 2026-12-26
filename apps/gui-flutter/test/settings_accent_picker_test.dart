import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_accent_picker.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart' show HintTrigger;
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  const labels = ['Teal', 'Blue', 'Violet', 'Orange', 'Pink'];

  Future<void> pumpPanel(
    WidgetTester tester, {
    AppSettings? draft,
    ValueChanged<AppSettings>? onChanged,
  }) async {
    final settings = draft ?? defaultAppSettings();
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsUiPanel(
                draft: settings,
                onChanged: onChanged ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pumpPicker(
    WidgetTester tester, {
    double? width,
    MixarThemeData? theme,
    AccentPaletteSetting value = AccentPaletteSetting.teal,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme ?? MixarThemeData.dark(),
          locale: locale,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: SettingsAccentPicker(value: value, onChanged: (_) {}),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder targets() => find.descendant(
    of: find.byType(SettingsAccentPicker),
    matching: find.byType(MTappable),
  );

  DecoratedBox outerBox(WidgetTester tester, int index) => tester.widget(
    find
        .descendant(
          of: targets().at(index),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox && widget.decoration is BoxDecoration,
          ),
        )
        .first,
  );

  testWidgets('accent picker shows five 26 circles in 36 targets', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPanel(tester);
    await tester.pump();

    expect(find.text('Accent color'), findsOneWidget);
    final picker = find.byType(SettingsAccentPicker);
    expect(picker, findsOneWidget);
    expect(targets(), findsNWidgets(5));
    for (final label in labels) {
      final target = find.descendant(
        of: picker,
        matching: find.bySemanticsLabel(label),
      );
      expect(target, findsOneWidget, reason: label);
      expect(tester.getSize(target), const Size(36, 36), reason: label);
    }
    expect(find.text('Teal'), findsNothing);
    expect(find.text('Emerald'), findsNothing);

    // The selected palette carries a 2px foreground ring; unselected ones do
    // not.
    final selected = outerBox(tester, 0).decoration as BoxDecoration;
    expect(selected.border, isNotNull);
    expect((selected.border! as Border).top.width, 2);
    expect(
      (selected.border! as Border).top.color,
      MixarThemeData.dark().colors.foreground,
    );
    final unselected = outerBox(tester, 1).decoration as BoxDecoration;
    expect(unselected.border, isNull);

    // Selected semantics stay on the accordion for screen readers.
    final selectedSemantics = tester.getSemantics(
      find.bySemanticsLabel('Teal'),
    );
    expect(selectedSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(selectedSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Violet'))
          .hasFlag(SemanticsFlag.isSelected),
      isFalse,
    );
    handle.dispose();
  });

  testWidgets('tapping Violet emits the palette and leaves other fields', (
    tester,
  ) async {
    final baseline = defaultAppSettings();
    AppSettings? changed;
    await pumpPanel(
      tester,
      draft: baseline,
      onChanged: (settings) => changed = settings,
    );

    final violet = targets().at(2);
    await tester.ensureVisible(violet);
    await tester.pumpAndSettle();
    await tester.tap(violet);
    await tester.pump();

    expect(changed?.accentPalette, AccentPaletteSetting.violet);
    expect(changed?.theme, baseline.theme);
    expect(changed?.libraryRowFields, baseline.libraryRowFields);
    expect(changed?.showTooltips, baseline.showTooltips);
  }, semanticsEnabled: false);

  testWidgets(
    'a focused target shows a primary ring and the selected keeps its foreground ring',
    (tester) async {
      await pumpPicker(tester);
      final theme = MixarThemeData.dark();
      final selectedRing =
          (outerBox(tester, 0).decoration as BoxDecoration).border;
      expect((selectedRing! as Border).top.color, theme.colors.foreground);
      expect((outerBox(tester, 1).decoration as BoxDecoration).border, isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      // First focusable is still the selected Teal target; focusing keeps the
      // selected ring visible.
      expect(
        ((outerBox(tester, 0).decoration as BoxDecoration).border! as Border)
            .top
            .width,
        2,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focusedRing =
          (outerBox(tester, 1).decoration as BoxDecoration).border;
      expect(focusedRing, isNotNull);
      expect((focusedRing! as Border).top.width, 2);
      expect((focusedRing as Border).top.color, theme.colors.primary);
    },
    semanticsEnabled: false,
  );

  testWidgets('hovering a target paints the shared hover wash', (tester) async {
    final theme = MixarThemeData.dark();
    await pumpPicker(tester);

    final cell = targets().at(1);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await tester.pump();

    await gesture.moveTo(tester.getCenter(cell));
    await tester.pumpAndSettle();

    final box = outerBox(tester, 1);
    expect((box.decoration as BoxDecoration).color, theme.hoverWash);
  });

  testWidgets('touch hosts size accent targets to 44', (tester) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    await pumpPicker(tester);

    expect(tester.getSize(find.byType(SettingsAccentPicker)).height, 44);
    expect(targets(), findsNWidgets(5));
    for (var i = 0; i < labels.length; i++) {
      expect(
        tester.getSize(targets().at(i)),
        const Size(44, 44),
        reason: labels[i],
      );
    }
  }, semanticsEnabled: false);

  testWidgets('accent targets show their label on keyboard focus', (
    tester,
  ) async {
    await pumpPicker(tester);
    expect(find.text('Teal'), findsNothing);
    final tooltips = tester.widgetList<AppTooltip>(
      find.descendant(
        of: find.byType(SettingsAccentPicker),
        matching: find.byType(AppTooltip),
      ),
    );
    expect(tooltips, hasLength(5));
    expect(
      tooltips.every((tooltip) => tooltip.triggers.contains(HintTrigger.focus)),
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(find.text('Teal'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('every accent palette renders in light and dark themes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final palette in AccentPaletteSetting.values) {
        final theme = MixarThemeData.of(
          accentPaletteFromSettings(palette),
          brightness,
        );
        await pumpPicker(tester, theme: theme, value: palette);
        final selectedIndex = AccentPaletteSetting.values.indexOf(palette);
        for (var i = 0; i < AccentPaletteSetting.values.length; i++) {
          final box = tester.widget<DecoratedBox>(
            find
                .descendant(
                  of: find
                      .descendant(
                        of: targets().at(i),
                        matching: find.byType(SizedBox),
                      )
                      .last,
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          expect(
            (box.decoration as BoxDecoration).color,
            accentPaletteFromSettings(AccentPaletteSetting.values[i])
                .scale
                .s500,
            reason: '${palette.name} $brightness option $i',
          );
        }
        final selected =
            outerBox(tester, selectedIndex).decoration as BoxDecoration;
        expect(
          (selected.border! as Border).top.color,
          theme.colors.foreground,
          reason: '${palette.name} $brightness selected ring',
        );
      }
    }
  }, semanticsEnabled: false);

  testWidgets('the picker exposes its palette colors', (tester) async {
    await pumpPicker(tester);
    for (var i = 0; i < labels.length; i++) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find
                  .descendant(
                    of: targets().at(i),
                    matching: find.byType(SizedBox),
                  )
                  .last,
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final expected = accentPaletteFromSettings(AccentPaletteSetting.values[i])
          .scale
          .s500;
      expect(
        (box.decoration as BoxDecoration).color,
        expected,
        reason: labels[i],
      );
    }
  }, semanticsEnabled: false);
}
