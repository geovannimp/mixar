import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart' show HintTrigger;
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpChoice(
    WidgetTester tester,
    List<String> labels, {
    String value = 'One',
    ValueChanged<String>? onChanged,
    double width = 900,
    bool iconOnly = false,
    double textScale = 1,
    MixarThemeData? theme,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: mixarTestMaterialApp(
          theme: theme ?? MixarThemeData.dark(),
          locale: locale,
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Center(
                child: SizedBox(
                  width: width,
                  child: SettingsSegmentedChoice<String>(
                    value: value,
                    options: [
                      for (final label in labels)
                        SettingsSegmentedOption<String>(
                          value: label,
                          label: label,
                          description: iconOnly ? null : '$label option',
                          leading: iconOnly
                              ? const SizedBox(
                                  key: ValueKey('picture'),
                                  width: 36,
                                  height: 20,
                                )
                              : null,
                          iconOnly: iconOnly,
                        ),
                    ],
                    onChanged: onChanged ?? (_) {},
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

  Finder cellFor(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(MTappable));

  BoxDecoration cellDecoration(WidgetTester tester, Finder cell) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: cell,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.position == DecorationPosition.background,
            ),
          )
          .first,
    );
    return box.decoration as BoxDecoration;
  }

  testWidgets('choices join in one 36-high pill with the selected tinted', (
    tester,
  ) async {
    await pumpChoice(tester, const ['One', 'Two', 'Three', 'Four']);

    final choice = find.byType(SettingsSegmentedChoice<String>);
    expect(tester.getSize(choice).height, 36);
    final track = tester.widget<DecoratedBox>(
      find.descendant(of: choice, matching: find.byType(DecoratedBox)).first,
    );
    final trackDecoration = track.decoration as BoxDecoration;
    expect(trackDecoration.color, MixarThemeData.dark().colors.secondary);
    expect(
      trackDecoration.borderRadius,
      MixarThemeData.dark().style.borderRadius.pill,
    );
    expect((trackDecoration.border! as Border).top.width, 1);

    final theme = MixarThemeData.dark();
    final selected = cellDecoration(tester, cellFor('One'));
    expect(selected.color, theme.colors.primaryTint);
    expect(selected.borderRadius, theme.style.borderRadius.pill);
    expect(
      tester.widget<Text>(find.text('One')).style?.color,
      theme.colors.primary,
    );
    expect(
      tester.widget<Text>(find.text('One')).style?.fontWeight,
      FontWeight.w600,
    );
    final unselected = cellDecoration(tester, cellFor('Two'));
    expect(unselected.color, const Color(0x00000000));
    expect(
      tester.widget<Text>(find.text('Two')).style?.color,
      theme.colors.mutedForeground,
    );

    // All cells sit on one line.
    final centres = {
      for (final label in const ['One', 'Two', 'Three', 'Four'])
        tester.getCenter(find.text(label)).dy.round(),
    };
    expect(centres, hasLength(1));
  }, semanticsEnabled: false);

  testWidgets('tapping an option emits its value and announces selection', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    String? changed;
    await pumpChoice(tester, const [
      'One',
      'Two',
      'Three',
    ], onChanged: (value) => changed = value);

    final two = cellFor('Two');
    expect(
      tester.getSemantics(find.bySemanticsLabel('One. One option')),
      isSemantics(label: 'One. One option', isSelected: true, isButton: true),
    );
    await tester.tap(two);
    await tester.pump();

    expect(changed, 'Two');
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Two. Two option'))
          .hasFlag(SemanticsFlag.isSelected),
      isFalse,
    );
    handle.dispose();
  });

  testWidgets('keyboard focus shows a 2px primary outline', (tester) async {
    await pumpChoice(tester, const ['One', 'Two', 'Three']);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    final cell = cellFor('One');
    final foreground = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: cell,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.position == DecorationPosition.foreground,
            ),
          )
          .first,
    );
    final border = ((foreground.decoration as BoxDecoration).border! as Border);
    expect(border.top.width, 2);
    expect(border.top.color, MixarThemeData.dark().colors.primary);
  }, semanticsEnabled: false);

  testWidgets(
    'icon-only choices show pictures with tooltip and semantic labels',
    (tester) async {
      final handle = tester.ensureSemantics();
      String? changed;
      await pumpChoice(
        tester,
        const ['Top', 'Middle horizontal', 'Middle vertical', 'Bottom'],
        iconOnly: true,
        onChanged: (value) => changed = value,
      );

      expect(find.byKey(const ValueKey('picture')), findsNWidgets(4));
      for (final label in const [
        'Top',
        'Middle horizontal',
        'Middle vertical',
        'Bottom',
      ]) {
        expect(find.text(label), findsNothing);
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      final tooltips = tester.widgetList<AppTooltip>(
        find.descendant(
          of: find.byType(SettingsSegmentedChoice<String>),
          matching: find.byType(AppTooltip),
        ),
      );
      expect(tooltips, hasLength(4));
      expect(
        tooltips.every(
          (tooltip) => tooltip.triggers.contains(HintTrigger.focus),
        ),
        isTrue,
      );
      await tester.tap(find.bySemanticsLabel('Bottom'));
      await tester.pump();
      expect(changed, 'Bottom');
      handle.dispose();
    },
  );

  testWidgets('icon-only choice shows its label on keyboard focus', (
    tester,
  ) async {
    await pumpChoice(tester, const [
      'Top',
      'Middle horizontal',
    ], iconOnly: true);
    expect(find.text('Top'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(find.text('Top'), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('joined choices follow light theme and all five palettes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final palette in MixarAccentPalette.values) {
        final theme = MixarThemeData.of(palette, brightness);
        await pumpChoice(tester, const ['One', 'Two'], theme: theme);
        expect(
          cellDecoration(tester, cellFor('One')).color,
          theme.colors.primaryTint,
          reason: '$palette $brightness',
        );
        expect(
          tester.widget<Text>(find.text('One')).style?.color,
          theme.colors.primary,
          reason: '$palette $brightness',
        );
        expect(
          tester.widget<Text>(find.text('Two')).style?.color,
          theme.colors.mutedForeground,
          reason: '$palette $brightness',
        );
      }
    }
  }, semanticsEnabled: false);

  testWidgets('touch hosts grow the joined pill to 44 high', (tester) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    await pumpChoice(tester, const ['One', 'Two']);
    expect(
      tester.getSize(find.byType(SettingsSegmentedChoice<String>)).height,
      44,
    );
  }, semanticsEnabled: false);

  testWidgets('long labels and 1.3 text scale stay inside the pill', (
    tester,
  ) async {
    await pumpChoice(
      tester,
      const ['Constant power curve', 'Linear', 'Fast cut'],
      width: 280,
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(SettingsSegmentedChoice<String>), findsOneWidget);
  }, semanticsEnabled: false);
}
