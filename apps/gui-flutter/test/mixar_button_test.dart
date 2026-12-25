import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_grid_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/settings/settings_numeric_stepper.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester, Widget child) async {
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }

  testWidgets('MTappable invokes onPress', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      MTappable(onPress: () => taps++, builder: (_, _) => const Text('Tap')),
    );
    await tester.tap(find.text('Tap'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('MTappable.child invokes onPress', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      MTappable.child(onPress: () => taps++, child: const Text('Child')),
    );
    await tester.tap(find.text('Child'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('MTappable disabled ignores presses', (tester) async {
    const taps = 0;
    await pumpApp(
      tester,
      MTappable(builder: (_, state) => Text(state.disabled ? 'Off' : 'On')),
    );
    expect(find.text('Off'), findsOneWidget);
    await tester.tap(find.text('Off'));
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets('AppButton and MixerButton fire onPress', (tester) async {
    var app = 0;
    var mix = 0;
    await pumpApp(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppButton(onPress: () => app++, child: const Text('App')),
          MixerButton(onPress: () => mix++, child: const Text('Mix')),
        ],
      ),
    );
    await tester.tap(find.text('App'));
    await tester.tap(find.text('Mix'));
    await tester.pump();
    expect(app, 1);
    expect(mix, 1);
  });

  testWidgets('MixerButton.icon is tappable', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      MixerButton.icon(
        semanticsLabel: 'Gear',
        onPress: () => taps++,
        child: const Icon(LucideIcons.settings),
      ),
    );
    await tester.tap(find.byIcon(LucideIcons.settings));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('selected latched button reports Semantics.selected', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpApp(
        tester,
        MixerButton(
          selected: true,
          onPress: () {},
          semanticsLabel: 'Cue',
          child: const Text('Cue'),
        ),
      );
      final flags = tester
          .getSemantics(find.text('Cue'))
          .getSemanticsData()
          .flagsCollection;
      expect(flags.isSelected, Tristate.isTrue);
      expect(flags.isButton, isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('disabled ignores secondary press', (tester) async {
    var secondary = 0;
    await pumpApp(
      tester,
      MTappable(
        onSecondaryPress: () => secondary++,
        builder: (_, _) => const Text('Chip'),
      ),
    );
    await tester.tap(find.text('Chip'), buttons: kSecondaryMouseButton);
    await tester.pump();
    expect(secondary, 0);
  });

  test('ghost hover paints the shared accent-picker wash', () {
    final theme = MixarThemeData.dark();
    final look = resolveMixarButtonLook(
      theme: theme,
      variant: MixarButtonVariant.ghost,
      size: MixarSize.sm,
      density: MixarButtonDensity.app,
      state: const MTappableState(
        hovered: true,
        pressed: false,
        focused: false,
        disabled: false,
        selected: false,
      ),
      icon: false,
    );
    expect(look.decoration.color, theme.hoverWash);
    expect(look.decoration.color, isNot(theme.colors.selection));
  });

  testWidgets('tonal MixerButton paints primary tint, border and text', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpApp(
      tester,
      MixerButton(variant: .tonal, onPress: () {}, child: const Text('Tonal')),
    );

    final surface = surfaceDecorations(tester, find.byType(MixerButton)).last;
    expect(surface.color, theme.colors.primaryTint);
    expect((surface.border! as Border).top.color, theme.colors.primary);
    expect(
      DefaultTextStyle.of(tester.element(find.text('Tonal'))).style.color,
      theme.colors.primary,
    );
  });

  test('tonal keeps WCAG AA text contrast in every interactive state', () {
    // WCAG 2.1 relative-luminance contrast.
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    const states = <String, MTappableState>{
      'idle': MTappableState(
        hovered: false,
        pressed: false,
        focused: false,
        disabled: false,
        selected: false,
      ),
      'hovered': MTappableState(
        hovered: true,
        pressed: false,
        focused: false,
        disabled: false,
        selected: false,
      ),
      'pressed': MTappableState(
        hovered: false,
        pressed: true,
        focused: false,
        disabled: false,
        selected: false,
      ),
      'selected': MTappableState(
        hovered: false,
        pressed: false,
        focused: false,
        disabled: false,
        selected: true,
      ),
    };

    for (final theme in [MixarThemeData.dark(), MixarThemeData.light()]) {
      final name = theme.colors.brightness.name;
      for (final MapEntry(key: label, value: state) in states.entries) {
        final look = resolveMixarButtonLook(
          theme: theme,
          variant: MixarButtonVariant.tonal,
          size: MixarSize.sm,
          density: MixarButtonDensity.app,
          state: state,
          icon: false,
        );
        final ratio = contrast(look.foreground, look.decoration.color!);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: 'tonal $name $label is ${ratio.toStringAsFixed(2)}:1',
        );
      }

      final disabled = resolveMixarButtonLook(
        theme: theme,
        variant: MixarButtonVariant.tonal,
        size: MixarSize.sm,
        density: MixarButtonDensity.app,
        state: const MTappableState(
          hovered: false,
          pressed: false,
          focused: false,
          disabled: true,
          selected: false,
        ),
        icon: false,
      );
      final border = (disabled.decoration.border! as Border).top.color;
      expect(border, theme.colors.disable(theme.colors.primary));
      expect(border, isNot(theme.colors.primary));
    }
  });

  testWidgets('AppButton.icon paints a circle and keeps its hit box', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    var presses = 0;
    await pumpApp(
      tester,
      AppButton.icon(
        variant: .outline,
        size: .sm,
        semanticsLabel: 'Gear',
        onPress: () => presses++,
        child: const Icon(LucideIcons.settings, size: 16),
      ),
    );
    final button = find.byType(AppButton);
    expect(tester.getSize(button), const Size(32, 32));

    expectCircularSurface(tester, button);
    var decorations = surfaceDecorations(tester, button);
    expect(decorations, hasLength(1));
    expect(decorations.single.border, isNotNull);
    expect(decorations.single.color, theme.colors.card);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await tester.pump();
    await gesture.moveTo(tester.getCenter(button));
    await tester.pumpAndSettle();

    expectCircularSurface(tester, button);
    expect(
      surfaceDecorations(tester, button).single.color,
      theme.colors.secondary,
    );

    Focus.of(tester.element(find.byIcon(LucideIcons.settings))).requestFocus();
    await tester.pumpAndSettle();

    decorations = surfaceDecorations(tester, button);
    expect(decorations, hasLength(2));
    final focus = decorations.first;
    expect(focus.shape, BoxShape.circle);
    expect(focus.borderRadius, isNull);
    expect((focus.border! as Border).top.width, 2);
    expectCircularSurface(tester, button);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(presses, 1);

    await tester.tapAt(tester.getTopLeft(button) + const Offset(2, 2));
    await tester.pump();
    expect(presses, 2);
  });

  testWidgets('MixerButton.icon is circular, labeled MixerButton is a pill', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpApp(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MixerButton.icon(
            semanticsLabel: 'Gear',
            onPress: () {},
            child: const Icon(LucideIcons.settings),
          ),
          MixerButton(onPress: () {}, child: const Text('Mix')),
        ],
      ),
    );

    final iconButton = find.ancestor(
      of: find.byIcon(LucideIcons.settings),
      matching: find.byType(MixerButton),
    );
    expect(tester.getSize(iconButton), const Size(36, 36));
    expectCircularSurface(tester, iconButton);

    final labeled = find.ancestor(
      of: find.text('Mix'),
      matching: find.byType(MixerButton),
    );
    final labeledSurface = surfaceDecorations(tester, labeled).last;
    expect(labeledSurface.shape, BoxShape.rectangle);
    expect(labeledSurface.borderRadius, theme.style.borderRadius.pill);
  });

  testWidgets('deck grid rows sit in a pill with 56 px end cells', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    var bpmUps = 0;
    await pumpApp(
      tester,
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((ref) async => defaultAppSettings()),
        ],
        child: DeckGridPanel(
          bpm: 120,
          hasTrack: true,
          bordered: false,
          onSetDownbeat: () {},
          onNudgeBack: () {},
          onNudgeForward: () {},
          onBpmDown: () {},
          onBpmUp: () => bpmUps++,
          onBpmSubmit: (_) {},
        ),
      ),
    );

    Finder gridControl(String label) => find.byWidgetPredicate(
      (widget) => widget is MTappable && widget.semanticsLabel == label,
    );

    for (final label in const [
      'Decrease BPM',
      'Increase BPM',
      'Nudge grid back',
      'Nudge grid forward',
    ]) {
      final side = gridControl(label);
      expect(side, findsOneWidget, reason: label);
      expect(tester.getSize(side), const Size(56, 48), reason: label);
      final surface = surfaceDecorations(tester, side).last;
      expect(surface.shape, BoxShape.rectangle, reason: label);
      expect(
        surface.borderRadius,
        theme.style.borderRadius.pill,
        reason: label,
      );
    }

    final setDownbeat = gridControl('Set downbeat at playhead');
    expect(setDownbeat, findsOneWidget);
    final setDownbeatSurface = surfaceDecorations(tester, setDownbeat).last;
    expect(setDownbeatSurface.shape, BoxShape.rectangle);
    expect(setDownbeatSurface.borderRadius, theme.style.borderRadius.pill);

    await tester.tap(gridControl('Increase BPM'));
    await tester.pump();
    expect(bpmUps, 1);
  });

  testWidgets('settings numeric stepper step buttons are circular', (
    tester,
  ) async {
    final emitted = <double>[];
    await pumpApp(
      tester,
      SettingsNumericStepper(
        value: 0,
        min: 0,
        max: 2,
        step: 1,
        onChanged: emitted.add,
      ),
    );

    for (final glyph in const ['−', '+']) {
      final step = find.widgetWithText(AppButton, glyph);
      expect(step, findsOneWidget, reason: glyph);
      expectCircularSurface(tester, step, reason: glyph);
    }

    await tester.tap(find.widgetWithText(AppButton, '−'));
    await tester.pump();
    expect(emitted, isEmpty);

    await tester.tap(find.widgetWithText(AppButton, '+'));
    await tester.pump();
    expect(emitted, [1.0]);
  });

  testWidgets('labelled and icon buttons match every palette height', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    for (final size in MixarSize.values) {
      final expected = theme.style.sizes.height(size);
      final name = size.name;
      await pumpApp(
        tester,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppButton(
              size: size,
              mainAxisSize: MainAxisSize.min,
              semanticsLabel: 'app-$name',
              onPress: () {},
              child: const Text('App'),
            ),
            AppButton.icon(
              size: size,
              semanticsLabel: 'app-icon-$name',
              onPress: () {},
              child: const Icon(LucideIcons.settings),
            ),
            MixerButton(
              size: size,
              mainAxisSize: MainAxisSize.min,
              semanticsLabel: 'mixer-$name',
              onPress: () {},
              child: const Text('Mix'),
            ),
            MixerButton.icon(
              size: size,
              semanticsLabel: 'mixer-icon-$name',
              onPress: () {},
              child: const Icon(LucideIcons.settings),
            ),
          ],
        ),
      );

      for (final kind in const ['app', 'app-icon', 'mixer', 'mixer-icon']) {
        final box = tester.getSize(_buttonBySemantics('$kind-$name'));
        expect(box.height, expected, reason: '$kind ${size.name}');
        if (kind.endsWith('icon')) {
          expect(box.width, expected, reason: '$kind ${size.name}');
        }
      }
    }
  });

  testWidgets('labelled buttons grow with text scaling without overflow', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    for (final size in MixarSize.values) {
      final token = theme.style.sizes.height(size);
      final name = size.name;
      await pumpApp(
        tester,
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(4)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppButton(
                size: size,
                mainAxisSize: MainAxisSize.min,
                semanticsLabel: 'scaled-app-$name',
                onPress: () {},
                child: const Text('Scale'),
              ),
              MixerButton(
                size: size,
                mainAxisSize: MainAxisSize.min,
                semanticsLabel: 'scaled-mixer-$name',
                onPress: () {},
                child: const Text('Scale'),
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: name);
      for (final kind in const ['scaled-app', 'scaled-mixer']) {
        expect(
          tester.getSize(_buttonBySemantics('$kind-$name')).height,
          greaterThan(token),
          reason: '$kind ${size.name} grows',
        );
      }
    }
  });
}

/// Asserts [ancestor]'s painted surface is a circle with no corner radius.
void expectCircularSurface(
  WidgetTester tester,
  Finder ancestor, {
  String? reason,
}) {
  final surface = surfaceDecorations(tester, ancestor).last;
  expect(surface.shape, BoxShape.circle, reason: reason);
  expect(surface.borderRadius, isNull, reason: reason);
}

/// Box decorations painted inside [ancestor], outermost first.
List<BoxDecoration> surfaceDecorations(WidgetTester tester, Finder ancestor) =>
    [
      for (final box in tester.widgetList<DecoratedBox>(
        find.descendant(of: ancestor, matching: find.byType(DecoratedBox)),
      ))
        box.decoration as BoxDecoration,
    ];

/// The [MixerButton] carrying [label] as its semantics label.
Finder mixerButton(String label) => find.byWidgetPredicate(
  (widget) => widget is MixerButton && widget.semanticsLabel == label,
);

/// Either button type carrying [label] as its semantics label.
Finder _buttonBySemantics(String label) => find.byWidgetPredicate(
  (widget) =>
      (widget is AppButton && widget.semanticsLabel == label) ||
      (widget is MixerButton && widget.semanticsLabel == label),
);
