import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_numeric_stepper.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/settings/settings_slider.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'support/load_font.dart';
import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpControl(
    WidgetTester tester,
    Widget control, {
    double width = 760,
    double textScale = 1,
    bool inRow = true,
    MixarThemeData? theme,
    Locale locale = const Locale('en'),
  }) async {
    final controlTheme = theme ?? MixarThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith((_) async => defaultAppSettings()),
        ],
        child: mixarTestMaterialApp(
          theme: controlTheme,
          locale: locale,
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: inRow
                      ? SettingsRow.raw(
                          titleOverride: 'Setting',
                          control: control,
                        )
                      : control,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('switch is a 42x24 track with semantics and toggles', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final theme = MixarThemeData.dark();
    bool? changed;
    await pumpControl(
      tester,
      SettingsHeaderSwitch(
        value: false,
        semanticsLabel: 'Demo switch',
        onChanged: (value) => changed = value,
      ),
    );

    final shadSwitch = find.byType(ShadSwitch);
    expect(tester.getSize(shadSwitch), const Size(42, 24));
    expect(tester.getSize(find.byType(SettingsHeaderSwitch)).height, 36);
    var widget = tester.widget<ShadSwitch>(shadSwitch);
    expect(widget.uncheckedTrackColor, theme.colors.border);
    expect(widget.checkedTrackColor, theme.colors.primary);
    expect(widget.thumbColor, theme.colors.foreground);
    expect(widget.width, 42);
    expect(widget.height, 24);
    expect(widget.margin, 3);

    final semantics = tester.getSemantics(find.bySemanticsLabel('Demo switch'));
    expect(semantics.hasFlag(SemanticsFlag.hasToggledState), isTrue);
    expect(semantics.hasFlag(SemanticsFlag.isToggled), isFalse);

    await tester.tap(find.byType(SettingsHeaderSwitch));
    await tester.pump();
    expect(changed, isTrue);

    await pumpControl(
      tester,
      SettingsHeaderSwitch(
        value: true,
        semanticsLabel: 'Demo switch',
        onChanged: (value) => changed = value,
      ),
    );
    widget = tester.widget<ShadSwitch>(find.byType(ShadSwitch));
    expect(widget.thumbColor, theme.colors.primaryTint);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Demo switch'))
          .hasFlag(SemanticsFlag.isToggled),
      isTrue,
    );
    handle.dispose();
  }, semanticsEnabled: false);

  testWidgets('switch edge taps hit the full wrapper and toggle once', (
    tester,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    final emitted = <bool>[];
    await pumpControl(
      tester,
      SettingsHeaderSwitch(value: false, onChanged: emitted.add),
    );
    final wrapper = tester.getRect(find.byType(SettingsHeaderSwitch));
    final visual = tester.getRect(find.byType(ShadSwitch));
    expect(wrapper.height, 44);
    expect(visual.top, greaterThan(wrapper.top));
    expect(visual.bottom, lessThan(wrapper.bottom));

    await tester.tapAt(Offset(wrapper.center.dx, wrapper.top + 2));
    await tester.pump();
    expect(emitted, [true]);
    await tester.tapAt(Offset(wrapper.center.dx, wrapper.bottom - 2));
    await tester.pump();
    expect(emitted, [true, true]);
  }, semanticsEnabled: false);

  testWidgets('switch uses a 44-high hit area on touch', (tester) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    await pumpControl(
      tester,
      SettingsHeaderSwitch(value: false, onChanged: (_) {}),
    );
    expect(tester.getSize(find.byType(SettingsHeaderSwitch)).height, 44);
    expect(tester.getSize(find.byType(ShadSwitch)), const Size(42, 24));
  }, semanticsEnabled: false);

  testWidgets('select is a secondary pill with border and row widths', (
    tester,
  ) async {
    await pumpControl(
      tester,
      SettingsSelect<UiLanguageSetting>(
        value: UiLanguageSetting.system,
        options: UiLanguageSetting.values,
        dialogTitle: 'Language',
        labelBuilder: (_) => 'System default',
        onChanged: (_) {},
      ),
    );
    final select = find.byType(SettingsSelect<UiLanguageSetting>);
    final rect = tester.getRect(select);
    expect(rect.width, 220);
    expect(rect.height, 36);
    final mixar = tester.widget<MixarSelect<UiLanguageSetting>>(
      find.byType(MixarSelect<UiLanguageSetting>),
    );
    final theme = MixarThemeData.dark();
    expect(mixar.borderRadius, theme.style.borderRadius.pill);
    expect(mixar.borderColor, theme.colors.border);
    expect(mixar.height, 36);
    expect(mixar.dialogTitle, 'Language');

    await pumpControl(
      tester,
      SettingsSelect<UiLanguageSetting>(
        width: 300,
        value: UiLanguageSetting.system,
        options: UiLanguageSetting.values,
        labelBuilder: (_) => 'System default',
        onChanged: (_) {},
      ),
    );
    expect(
      tester.getSize(find.byType(SettingsSelect<UiLanguageSetting>)).width,
      300,
    );
  }, semanticsEnabled: false);

  testWidgets('select uses touch height and device width can wrap', (
    tester,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    await pumpControl(
      tester,
      SettingsSelect<UiLanguageSetting>(
        width: 300,
        value: UiLanguageSetting.system,
        options: UiLanguageSetting.values,
        labelBuilder: (_) => 'System default',
        onChanged: (_) {},
      ),
      width: 390,
    );
    final rect = tester.getRect(find.byType(SettingsSelect<UiLanguageSetting>));
    expect(rect.height, 44);
    expect(rect.width, 390 - 2 * kSettingsRowSideInset);
  }, semanticsEnabled: false);

  testWidgets('slider uses a 240 rail, 6 track, 20 thumb and right readout', (
    tester,
  ) async {
    final emitted = <double>[];
    await pumpControl(
      tester,
      SettingsSlider(value: 0.5, readout: '512', onChanged: emitted.add),
    );
    final slider = find.byType(SettingsSlider);
    expect(tester.getRect(slider).width, 300);
    expect(tester.getRect(slider).height, 36);
    final mixar = tester.widget<MixarSlider>(find.byType(MixarSlider));
    expect(mixar.trackHeight, 6);
    expect(mixar.thumbRadius, 10);
    expect(mixar.readout, '512');
    expect(mixar.readoutPill, isFalse);
    expect(mixar.readoutMinWidth, 50);
    expect(mixar.readoutGap, 10);
    expect(tester.getSize(find.byType(ShadSlider)).width, closeTo(240, 0.01));
    final rail = tester.getRect(find.byType(ShadSlider));
    final readout = tester.getRect(find.text('512'));
    expect(readout.left, greaterThan(rail.right));
    expect(readout.center.dy, moreOrLessEquals(rail.center.dy));

    final box = tester.getRect(find.byType(ShadSlider));
    await tester.tapAt(Offset(box.left + box.width * 0.75, box.center.dy));
    await tester.pump(const Duration(milliseconds: 50));
    expect(emitted, isNotEmpty);
  }, semanticsEnabled: false);

  testWidgets('slider keeps a 240 rail with localized readout at 1.3 scale', (
    tester,
  ) async {
    await loadMixarFonts();
    final l10n = lookupAppLocalizations(const Locale('pt', 'BR'));
    final readout = l10n.settingsDeckEndWarningSecondsLabel('05');
    await pumpControl(
      tester,
      SettingsSlider(
        value: 5,
        min: 0,
        max: 60,
        readout: readout,
        onChanged: (_) {},
      ),
      width: 760,
      textScale: 1.3,
      locale: const Locale('pt', 'BR'),
    );
    expect(find.text(readout), findsOneWidget);
    final rail = tester.getRect(find.byType(ShadSlider));
    final slider = tester.getRect(find.byType(SettingsSlider));
    final label = tester.getRect(find.text(readout));
    expect(rail.width, closeTo(240, 0.01));
    expect(slider.width, greaterThan(300));
    expect(label.left, greaterThan(rail.right));
    expect(label.right, lessThanOrEqualTo(slider.right + 0.5));
    expect(
      tester
          .renderObject<RenderParagraph>(find.text(readout))
          .didExceedMaxLines,
      isFalse,
    );

    // On a phone-width row the slider wraps full width, still with a 240 rail
    // and a fully readable localized value.
    await pumpControl(
      tester,
      SettingsSlider(
        value: 5,
        min: 0,
        max: 60,
        readout: readout,
        onChanged: (_) {},
      ),
      width: 390,
      locale: const Locale('pt', 'BR'),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ShadSlider)).width, closeTo(240, 0.01));
    final wrapped = tester.getRect(find.byType(SettingsSlider));
    final wrappedLabel = tester.getRect(find.text(readout));
    expect(wrapped.width, 390 - 2 * kSettingsRowSideInset);
    expect(wrappedLabel.right, lessThanOrEqualTo(wrapped.right + 0.5));
    expect(
      tester
          .renderObject<RenderParagraph>(find.text(readout))
          .didExceedMaxLines,
      isFalse,
    );
    await drainFontRelayout(tester);
  }, semanticsEnabled: false);

  testWidgets('stepper keeps the Portuguese caption untruncated', (
    tester,
  ) async {
    await loadMixarFonts();
    final l10n = lookupAppLocalizations(const Locale('pt', 'BR'));
    await pumpControl(
      tester,
      SettingsNumericStepper(
        value: 5,
        min: 1,
        max: 10,
        step: 1,
        caption: l10n.settingsAudioChannelLeft,
        fieldLabel: l10n.settingsAudioLeftChannel,
        format: (value) => value.toStringAsFixed(0),
        onChanged: (_) {},
      ),
      locale: const Locale('pt', 'BR'),
    );
    expect(find.text(l10n.settingsAudioChannelLeft), findsOneWidget);
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.text(l10n.settingsAudioChannelLeft),
          )
          .didExceedMaxLines,
      isFalse,
    );
    expect(find.text('5'), findsOneWidget);
    await drainFontRelayout(tester);
  }, semanticsEnabled: false);

  testWidgets('controls follow the light theme and all five accent palettes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final palette in MixarAccentPalette.values) {
        final theme = MixarThemeData.of(palette, brightness);
        await pumpControl(
          tester,
          SettingsHeaderSwitch(value: true, onChanged: (_) {}),
          theme: theme,
        );
        final sw = tester.widget<ShadSwitch>(find.byType(ShadSwitch));
        expect(sw.checkedTrackColor, theme.colors.primary, reason: '$palette');
        expect(sw.thumbColor, theme.colors.primaryTint, reason: '$palette');

        await pumpControl(
          tester,
          SettingsSelect<UiLanguageSetting>(
            value: UiLanguageSetting.system,
            options: UiLanguageSetting.values,
            labelBuilder: (_) => 'System default',
            onChanged: (_) {},
          ),
          theme: theme,
        );
        final select = tester.widget<MixarSelect<UiLanguageSetting>>(
          find.byType(MixarSelect<UiLanguageSetting>),
        );
        expect(select.borderColor, theme.colors.border, reason: '$palette');
        expect(
          select.borderRadius,
          theme.style.borderRadius.pill,
          reason: '$palette',
        );
      }
    }
  }, semanticsEnabled: false);

  testWidgets('stepper is a pill with minus, value, plus and semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final l10n = lookupAppLocalizations(const Locale('en'));
    final emitted = <double>[];
    await pumpControl(
      tester,
      SettingsNumericStepper(
        value: 5,
        min: 1,
        max: 10,
        step: 1,
        caption: 'Left',
        fieldLabel: 'Threshold',
        format: (value) => value.toStringAsFixed(0),
        onChanged: emitted.add,
      ),
    );
    final stepper = find.byType(SettingsNumericStepper);
    expect(tester.getSize(stepper), const Size(160, 36));
    expect(find.text('Left'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('−'), findsOneWidget);
    expect(find.text('+'), findsOneWidget);
    expect(
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, '−'))
          .semanticsLabel,
      l10n.settingsStepperDecrease('Threshold'),
    );
    expect(
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, '+'))
          .semanticsLabel,
      l10n.settingsStepperIncrease('Threshold'),
    );

    await tester.tap(find.text('−'));
    await tester.pump();
    await tester.tap(find.text('+'));
    await tester.pump();
    expect(emitted, [4.0, 6.0]);

    await pumpControl(
      tester,
      SettingsNumericStepper(
        value: 10,
        min: 1,
        max: 10,
        step: 1,
        onChanged: (_) {},
      ),
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  }, semanticsEnabled: false);

  testWidgets('stepper clamps and disables at the bounds, touch is 44 high', (
    tester,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    final emitted = <double>[];
    await pumpControl(
      tester,
      SettingsNumericStepper(
        value: 1,
        min: 1,
        max: 10,
        step: 1,
        onChanged: emitted.add,
      ),
    );
    expect(tester.getSize(find.byType(SettingsNumericStepper)).height, 44);
    await tester.tap(find.text('−'));
    await tester.pump();
    expect(emitted, isEmpty);
  }, semanticsEnabled: false);

  testWidgets('disabled stepper refuses interaction', (tester) async {
    final emitted = <double>[];
    await pumpControl(
      tester,
      SettingsNumericStepper(
        value: 5,
        min: 1,
        max: 10,
        step: 1,
        enabled: false,
        onChanged: emitted.add,
      ),
    );
    await tester.tap(find.text('+'));
    await tester.pump();
    await tester.tap(find.text('−'));
    await tester.pump();
    expect(emitted, isEmpty);
  }, semanticsEnabled: false);

  testWidgets('touch hosts size slider and checkbox controls to 44', (
    tester,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    await pumpControl(
      tester,
      SettingsSlider(value: 0.5, readout: '512', onChanged: (_) {}),
    );
    expect(tester.getSize(find.byType(SettingsSlider)).height, 44);
    await pumpControl(
      tester,
      const SettingsCheckbox(label: 'Album', value: true, onChanged: _noop),
    );
    expect(tester.getSize(find.byType(SettingsCheckbox)).height, 44);
    await pumpControl(
      tester,
      AppButton(
        size: settingsButtonSize(),
        mainAxisSize: MainAxisSize.min,
        onPress: () {},
        child: const Text('Save'),
      ),
      inRow: false,
    );
    expect(tester.getSize(find.byType(AppButton)).height, 44);
  }, semanticsEnabled: false);

  testWidgets('checkbox full-height wrapper toggles once outside visual', (
    tester,
  ) async {
    debugOverrideDesktopWindow = false;
    addTearDown(() => debugOverrideDesktopWindow = null);
    final emitted = <bool>[];
    await pumpControl(
      tester,
      SettingsCheckbox(label: 'Album', value: false, onChanged: emitted.add),
      inRow: false,
    );
    final wrapper = tester.getRect(find.byType(SettingsCheckbox));
    final visual = tester.getRect(find.byType(ShadCheckbox));
    expect(wrapper.height, 44);
    expect(visual.top, greaterThan(wrapper.top));

    await tester.tapAt(Offset(wrapper.left + 2, wrapper.top + 2));
    await tester.pump();
    expect(emitted, [true]);

    await tester.tapAt(visual.center);
    await tester.pump();
    expect(emitted, [true, true]);
  }, semanticsEnabled: false);

  test('settings button sizing follows desktop and touch', () {
    final saved = debugOverrideDesktopWindow;
    addTearDown(() => debugOverrideDesktopWindow = saved);
    debugOverrideDesktopWindow = true;
    expect(settingsButtonSize(), MixarSize.md);
    debugOverrideDesktopWindow = false;
    expect(settingsButtonSize(), MixarSize.lg);
  });
}

void _noop(bool _) {}
