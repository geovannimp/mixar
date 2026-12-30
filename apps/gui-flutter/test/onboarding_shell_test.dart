import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/onboarding/onboarding_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/screens/onboarding_page.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_backdrop.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_welcome_step.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart';
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart';
import 'package:gui_flutter/widgets/shell/macos_title_bar_chrome.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_transport.dart';
import 'support/mixar_material_app.dart';

void main() {
  setUp(() {
    debugOverrideDesktopWindow = false;
    debugOverrideMacOSChromePreview = false;
  });
  tearDown(() {
    debugOverrideDesktopWindow = null;
    debugOverrideMacOSChromePreview = null;
  });

  List<Override> appOverrides(FakeSettingsTransport settings) => [
    settingsTransportProvider.overrideWith((_) async => settings),
    audioDevicesProvider.overrideWith((_) async => const []),
    samplerBanksProvider.overrideWith((_) async => const []),
    controllerTransportProvider.overrideWith((_) async => null),
    onboardingControllersProvider.overrideWith((_) async => const []),
    mixxxDatabasePathProvider.overrideWith((_) async => null),
    rekordboxDatabasePathProvider.overrideWith((_) async => null),
  ];

  Future<void> pumpSetup(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    bool motion = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue = motion
        ? const FakeAccessibilityFeatures()
        : const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final container = ProviderContainer(
      overrides: appOverrides(FakeSettingsTransport(defaultAppSettings())),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: mixarTestMaterialApp(
          theme: MixarThemeData.dark(),
          home: const OnboardingPage(appTitle: 'Mixar'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('the step model drops language and adds controllers when found', () {
    expect(OnboardingStep.values.map((step) => step.name), [
      'welcome',
      'appearance',
      'controllers',
      'library',
      'privacy',
      'ready',
    ]);
    expect(onboardingSteps(hasController: false), [
      OnboardingStep.welcome,
      OnboardingStep.appearance,
      OnboardingStep.library,
      OnboardingStep.privacy,
      OnboardingStep.ready,
    ]);
    expect(onboardingSteps(hasController: true), [
      OnboardingStep.welcome,
      OnboardingStep.appearance,
      OnboardingStep.controllers,
      OnboardingStep.library,
      OnboardingStep.privacy,
      OnboardingStep.ready,
    ]);
  });

  testWidgets('progress dots show completed, current and future steps', (
    tester,
  ) async {
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: OnboardingProgressDots(step: 1, total: 4)),
        ),
      ),
    );

    expect(find.bySemanticsLabel('Step 2 of 4'), findsOneWidget);
    double width(int i) => tester
        .getSize(find.byKey(ValueKey('onboarding-progress-dot-$i')))
        .width;
    expect(width(0), 8);
    expect(width(1), 32);
    expect(width(2), 8);
    expect(width(3), 8);

    final theme = MixarThemeData.dark();
    final reduced = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('onboarding-progress-dot-0')),
    );
    expect(reduced.duration, Duration.zero);
    expect((reduced.decoration! as BoxDecoration).color, theme.colors.primary);
    final future = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('onboarding-progress-dot-2')),
    );
    expect((future.decoration! as BoxDecoration).color, MixarZinc.s700);

    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.light(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: OnboardingProgressDots(step: 1, total: 4)),
        ),
      ),
    );
    final lightFuture = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('onboarding-progress-dot-2')),
    );
    expect((lightFuture.decoration! as BoxDecoration).color, MixarBone.s300);

    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: theme,
        home: const Center(child: OnboardingProgressDots(step: 1, total: 4)),
      ),
    );
    expect(
      tester
          .widget<AnimatedContainer>(
            find.byKey(const ValueKey('onboarding-progress-dot-1')),
          )
          .duration,
      const Duration(milliseconds: 260),
    );
  });

  testWidgets('welcome copy is vertically centered with no phantom child gap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: OnboardingLayoutScope(
              mode: OnboardingLayoutMode.wide,
              child: OnboardingWelcomeStep(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final body = tester.widget<OnboardingBody>(find.byType(OnboardingBody));
    expect(body.child, isNull);
    final title = tester.getRect(find.text('Welcome to Mixar'));
    final description = tester.getRect(
      find.text('Just a few steps to get Mixar in your style.'),
    );
    expect((title.top + description.bottom) / 2, closeTo(300, 0.5));
    expect(find.text('Welcome to Mixar'), findsOneWidget);
  });

  testWidgets('the backdrop is static and colors its glow from the palette', (
    tester,
  ) async {
    final theme = MixarThemeData.of(MixarAccentPalette.violet, Brightness.dark);
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: theme,
        home: const MediaQuery(
          data: MediaQueryData(),
          child: OnboardingLayoutScope(
            mode: OnboardingLayoutMode.wide,
            child: OnboardingBackdrop(accentPalette: MixarAccentPalette.violet),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'the backdrop has no animation of its own',
    );

    final glow = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(OnboardingBackdrop),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((decoration) => decoration.gradient is RadialGradient);
    final gradient = glow.gradient! as RadialGradient;
    expect(gradient.colors.first, MixarAccentPalette.violet.scale.s800);
    expect(gradient.colors.last.a, 0);
    expect(
      tester
          .widgetList<Opacity>(
            find.descendant(
              of: find.byType(OnboardingBackdrop),
              matching: find.byType(Opacity),
            ),
          )
          .first
          .opacity,
      0.6,
    );
  });

  testWidgets('welcome shows 14 words on desktop and 11 on a phone', (
    tester,
  ) async {
    await pumpSetup(tester);
    expect(find.byType(OnboardingLayoutScope), findsOneWidget);
    expect(
      tester
          .widget<OnboardingLayoutScope>(find.byType(OnboardingLayoutScope))
          .mode,
      OnboardingLayoutMode.wide,
    );
    expect(
      find.descendant(
        of: find.byType(OnboardingFloatingHero),
        matching: find.byType(Text),
      ),
      findsNWidgets(14),
    );
    expect(find.text('Analyze'), findsOneWidget);
    expect(find.text('BPM'), findsOneWidget);
    expect(find.text('Cue'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Welcome to Mixar')).style!.fontSize,
      64,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSetup(tester, size: const Size(390, 844));
    expect(
      tester
          .widget<OnboardingLayoutScope>(find.byType(OnboardingLayoutScope))
          .mode,
      OnboardingLayoutMode.narrow,
    );
    expect(
      find.descendant(
        of: find.byType(OnboardingFloatingHero),
        matching: find.byType(Text),
      ),
      findsNWidgets(11),
    );
    expect(find.text('Analyze'), findsNothing);
    expect(find.text('BPM'), findsNothing);
    expect(find.text('Cue'), findsNothing);
    expect(find.text('Two decks'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Welcome to Mixar')).style!.fontSize,
      36,
    );
    expect(tester.getSize(find.byType(MacOSTitleBarChrome)).height, 48);
    expect(find.bySemanticsLabel('Language, System language'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kOnboardingLanguageButtonKey),
        matching: find.text('Language'),
      ),
      findsNothing,
      reason: 'the phone button drops the visual "Language" label',
    );
    expect(tester.getSize(find.byKey(kOnboardingLanguageButtonKey)).height, 36);
  });

  testWidgets('short welcome uses the compact cloud inside the window', (
    tester,
  ) async {
    await pumpSetup(tester, size: const Size(932, 430));
    expect(
      tester
          .widget<OnboardingLayoutScope>(find.byType(OnboardingLayoutScope))
          .mode,
      OnboardingLayoutMode.short,
    );
    final texts = find.descendant(
      of: find.byType(OnboardingFloatingHero),
      matching: find.byType(Text),
    );
    expect(texts, findsNWidgets(11));
    expect(find.text('Analyze'), findsNothing);
    expect(find.text('BPM'), findsNothing);
    expect(find.text('Cue'), findsNothing);
    expect(find.text('Two decks'), findsOneWidget);
    for (var index = 0; index < 11; index++) {
      final rect = tester.getRect(texts.at(index));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(932));
      expect(rect.bottom, lessThanOrEqualTo(430));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('short windows use horizontal footer spacing and a 28 title', (
    tester,
  ) async {
    await pumpSetup(tester, size: const Size(932, 430));
    expect(
      tester
          .widget<OnboardingLayoutScope>(find.byType(OnboardingLayoutScope))
          .mode,
      OnboardingLayoutMode.short,
    );
    await tester.tap(find.byKey(kOnboardingNextKey));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('Make it yours')).style!.fontSize, 28);
    final next = tester.getRect(find.byKey(kOnboardingNextKey));
    expect(next.bottom, 430 - 16);
    expect(next.right, 932 - 24);
    expect(tester.getSize(find.byType(MacOSTitleBarChrome)).height, 48);
  });

  testWidgets('the phone footer stacks progress over a full-width Continue', (
    tester,
  ) async {
    await pumpSetup(tester, size: const Size(390, 844));
    final dots = tester.getRect(find.byType(OnboardingProgressDots));
    final next = tester.getRect(find.byKey(kOnboardingNextKey));
    expect(dots.bottom, lessThan(next.top));
    expect(next.left, 24);
    expect(next.right, 390 - 24);
    expect(next.height, 48);

    await tester.tap(find.byKey(kOnboardingNextKey));
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingBackKey), findsOneWidget);
    expect(tester.getSize(find.byKey(kOnboardingBackKey)).height, 36);
  });

  testWidgets('the language menu closes on escape, outside press and back', (
    tester,
  ) async {
    await pumpSetup(tester);
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);

    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsOneWidget);
    await tester.tapAt(const Offset(640, 360));
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);

    // Arrow + Enter picks an option; ArrowLeft from an open menu closes it
    // and walks back to the previous step.
    await tester.tap(find.byKey(kOnboardingNextKey));
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingBackKey), findsOneWidget);
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);
    expect(find.byKey(kOnboardingBackKey), findsNothing);
  });

  testWidgets('the language menu works from the keyboard', (tester) async {
    await pumpSetup(tester);
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);
    expect(find.bySemanticsLabel('Language, English'), findsOneWidget);
  });

  testWidgets('keyboard focus paints a visible outline on language rows', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();
    await pumpSetup(tester);
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();

    Border? rowBorder(Finder row) {
      for (final box in tester.widgetList<DecoratedBox>(
        find.descendant(of: row, matching: find.byType(DecoratedBox)),
      )) {
        final decoration = box.decoration;
        if (decoration is BoxDecoration && decoration.border != null) {
          return decoration.border! as Border;
        }
      }
      return null;
    }

    Color rowFill(Finder row) => tester
        .widgetList<ColoredBox>(
          find.descendant(of: row, matching: find.byType(ColoredBox)),
        )
        .first
        .color;

    final systemRow = find.byKey(
      kOnboardingLanguageOptionKey(UiLanguageSetting.system),
    );
    final englishRow = find.byKey(
      kOnboardingLanguageOptionKey(UiLanguageSetting.en),
    );
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'onboarding-language-system',
    );
    expect(rowBorder(systemRow)?.top.color, theme.colors.primary);
    expect(rowBorder(systemRow)?.top.width, 2);
    expect(rowFill(systemRow), theme.colors.primaryTint);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'onboarding-language-en',
    );
    expect(rowBorder(systemRow), isNull);
    expect(rowBorder(englishRow)?.top.color, theme.colors.primary);
    expect(rowBorder(englishRow)?.top.width, 2);
    expect(rowFill(englishRow), theme.colors.primaryTint);
  });

  testWidgets('language menu rows expose one exact label and selected state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpSetup(tester);
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();

    for (final (value, label) in [
      (UiLanguageSetting.system, 'System language'),
      (UiLanguageSetting.en, 'English'),
      (UiLanguageSetting.ptBr, 'Português (Brasil)'),
    ]) {
      final row = find.byKey(kOnboardingLanguageOptionKey(value));
      expect(
        find.descendant(
          of: find.byKey(kOnboardingLanguageMenuKey),
          matching: find.bySemanticsLabel(label),
        ),
        findsOneWidget,
        reason: '$label appears once',
      );
      expect(
        tester.getSemantics(row),
        isSemantics(
          label: label,
          isButton: true,
          isSelected: value == UiLanguageSetting.system,
        ),
      );
      expect(tester.getSize(row).height, kMixarMenuRowHeight);
      expect(
        find.descendant(of: row, matching: find.byIcon(LucideIcons.check)),
        value == UiLanguageSetting.system ? findsOneWidget : findsNothing,
      );
    }
    semantics.dispose();
  });

  testWidgets('a short-window menu keeps Skip reachable with compact copy', (
    tester,
  ) async {
    await pumpSetup(tester, size: const Size(932, 430));
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsOneWidget);
    expect(find.bySemanticsLabel('Language, System language'), findsOneWidget);
    expect(find.byKey(kOnboardingSkipKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kOnboardingLanguageButtonKey),
        matching: find.text('Language'),
      ),
      findsNothing,
      reason: 'short windows use the compact language pill',
    );
  });
}
