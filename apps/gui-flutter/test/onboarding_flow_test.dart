import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/utils/android_media_access.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/library_import_actions.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/onboarding/onboarding_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/screens/app_shell.dart';
import 'package:gui_flutter/screens/application.dart';
import 'package:gui_flutter/screens/onboarding_page.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_backdrop.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_floating_hero.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/settings/mixxx_import_panel.dart'
    show mixxxDatabasePathProvider;
import 'package:gui_flutter/widgets/settings/rekordbox_import_panel.dart'
    show rekordboxDatabasePathProvider;
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/macos_title_bar_chrome.dart';
import 'package:gui_flutter/widgets/shell/mixar_switch.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/window_title_bar_controls.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'support/fake_library_transport.dart';
import 'support/fake_settings_transport.dart';
import 'support/mixar_material_app.dart';

/// The shipped bundle's `display_name()` ("vendor_name product_name");
/// both fixtures below are that one device.
const _ddjMappingName = 'Pioneer DDJ-400';
const _ddjDeviceId = 'pioneer.ddj-400';

/// A second MIDI port of the same physical device.
const _ddjPortTwo = DetectedController(
  portName: 'DDJ-400:DDJ-400 Control 40:0',
  mappingName: _ddjMappingName,
  deviceId: _ddjDeviceId,
);

const _ddj = DetectedController(
  portName: 'Pioneer DJ DDJ-400 MIDI 1',
  mappingName: _ddjMappingName,
  deviceId: _ddjDeviceId,
);

void main() {
  // Application builds DesktopChrome, which touches window_manager when the
  // host looks like a desktop. Widget tests have no window manager.
  setUp(() {
    debugOverrideDesktopWindow = false;
    debugOverrideMacOSChromePreview = false;
  });
  tearDown(() {
    debugOverrideDesktopWindow = null;
    debugOverrideMacOSChromePreview = null;
    debugDefaultTargetPlatformOverride = null;
  });

  /// Runs [body] as a [platform] host with the desktop-window and macOS
  /// preview overrides set, restoring all three before the framework's
  /// end-of-test invariant check — that check runs before `addTearDown`.
  Future<void> withHost(
    TargetPlatform platform, {
    required bool desktop,
    required Future<void> Function() body,
    bool macOSPreview = false,
  }) async {
    debugOverrideDesktopWindow = desktop;
    debugOverrideMacOSChromePreview = macOSPreview;
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body();
    } finally {
      debugOverrideDesktopWindow = false;
      debugOverrideMacOSChromePreview = false;
      debugDefaultTargetPlatformOverride = null;
    }
  }

  /// The wordmark in the setup header — the bar's leading content, so its x
  /// measures the corner the window controls own.
  Finder topBarLogo() => find.descendant(
    of: find.byType(MacOSTitleBarChrome),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == kMixarLogoAsset,
    ),
  );

  double logoLeft(WidgetTester tester) => tester.getTopLeft(topBarLogo()).dx;

  /// The preview's reference lights, if any were painted.
  Finder previewLights() => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.label == 'macOS title-bar layout preview',
  );

  /// Drops the tree so window listeners let go before the mocks are cleared.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  /// A desktop window, not the 800x600 test default: the steps are designed
  /// for the real minimum window and the narrow form would hide the columns.
  ///
  /// Motion off by default: the stage animates forever by design, so a
  /// settling test would never settle. This is also the OS "reduce motion"
  /// path; `motion: true` exercises the animated one.
  void configureTestSurface(WidgetTester tester, {bool motion = false}) {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue = motion
        ? const FakeAccessibilityFeatures()
        : const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  /// The providers every setup screen needs, with the host's probes stubbed.
  ///
  /// [settings] is optional so a test can supply its own settings override (a
  /// failing host, for example) instead of depending on list order.
  List<Override> setupOverrides({
    FakeSettingsTransport? settings,
    List<DetectedController> controllers = const [],
    String? mixxxPath,
    String? rekordboxPath,
  }) => [
    if (settings != null)
      settingsTransportProvider.overrideWith((_) async => settings),
    audioDevicesProvider.overrideWith((_) async => const []),
    samplerBanksProvider.overrideWith((_) async => const []),
    controllerTransportProvider.overrideWith((_) async => null),
    onboardingControllersProvider.overrideWith((_) async => controllers),
    mixxxDatabasePathProvider.overrideWith((_) async => mixxxPath),
    rekordboxDatabasePathProvider.overrideWith((_) async => rekordboxPath),
  ];

  /// Pump the setup page on its own, for the cases `Application` cannot reach
  /// (it falls back to the mixer whenever settings are not resolved).
  Future<void> pumpSetupPage(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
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

  /// Pump the setup page on a host whose settings read throws.
  /// Pump the setup page with the host's probes stubbed.
  ///
  /// [settingsUnreadable] models a host whose settings read fails; [settings]
  /// lets a test supply its own host (a failing save, for example).
  Future<void> pumpSetup(
    WidgetTester tester, {
    FakeSettingsTransport? settings,
    bool settingsUnreadable = false,
    void Function(ProviderContainer container)? onContainer,
  }) async {
    configureTestSurface(tester);
    final container = ProviderContainer(
      overrides: [
        ...setupOverrides(settings: settings),
        if (settingsUnreadable)
          settingsTransportProvider.overrideWith(
            (_) async => throw StateError('settings unavailable'),
          ),
      ],
    );
    addTearDown(container.dispose);
    onContainer?.call(container);
    await pumpSetupPage(tester, container);
  }

  /// Pumps the setup page and returns the wordmark's x — the baseline every
  /// host case measures its own leading inset against.
  ///
  /// Called once off-desktop for the baseline and again inside each host, so
  /// the fixture and the measurement cannot drift apart.
  Future<double> pumpSetupBaseline(WidgetTester tester) async {
    await pumpSetup(
      tester,
      settings: FakeSettingsTransport(defaultAppSettings()),
    );
    return logoLeft(tester);
  }

  /// Boot the real app tree on top of a stored settings file.
  ///
  /// Settings are preloaded exactly as `main()` does, so frame one already
  /// knows whether setup is done. Without it the first frame builds the mixer
  /// shell, whose notice bridge would toast bridge errors over the wizard.
  Future<FakeSettingsTransport> pumpApp(
    WidgetTester tester, {
    bool onboardingCompleted = false,
    bool motion = false,
    List<DetectedController> controllers = const [],
    String? mixxxPath,
    String? rekordboxPath,
    List<Override> extraOverrides = const [],
  }) async {
    configureTestSurface(tester, motion: motion);
    final settings = FakeSettingsTransport(
      copyAppSettings(
        defaultAppSettings(),
        onboardingCompleted: onboardingCompleted,
      ),
    );
    final overrides = setupOverrides(
      settings: settings,
      controllers: controllers,
      mixxxPath: mixxxPath,
      rekordboxPath: rekordboxPath,
    )..addAll(extraOverrides);
    final container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    await preloadAppSettings(container);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const Application(appTitle: 'Mixar'),
      ),
    );
    // One frame paints the wizard; the page then seeds its draft from the
    // already-resolved settings future. With motion on, settling would never
    // finish, so pump a fixed number of frames instead.
    await tester.pump();
    if (motion) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
    } else {
      await tester.pumpAndSettle();
    }
    return settings;
  }

  Future<void> tapNext(WidgetTester tester) async {
    await tester.tap(find.byKey(kOnboardingNextKey));
    await tester.pumpAndSettle();
  }

  /// Walk to the appearance step and pick Violet: the step order lives here,
  /// not in every test that needs a non-default accent.
  Future<void> pickVioletAccent(WidgetTester tester) async {
    await tapNext(tester); // Appearance.
    final violet = find.bySemanticsLabel('Violet');
    await tester.ensureVisible(violet);
    await tester.pumpAndSettle();
    await tester.tap(violet);
    await tester.pumpAndSettle();
  }

  /// Open the title-bar language menu.
  Future<void> openLanguageMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(kOnboardingLanguageButtonKey));
    await tester.pumpAndSettle();
  }

  /// Press Continue/Finish [times] times: the run's length lives in the flow,
  /// not in each test.
  Future<void> tapNextTimes(WidgetTester tester, int times) async {
    for (var press = 0; press < times; press++) {
      await tapNext(tester);
    }
  }

  testWidgets('the welcome words drift unless motion is reduced', (
    tester,
  ) async {
    await pumpApp(tester, motion: true);

    expect(find.byType(OnboardingBackdrop), findsOneWidget);
    expect(find.byType(OnboardingFloatingHero), findsOneWidget);
    final moving = tester.getTopLeft(find.text('Two decks'));
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.getTopLeft(find.text('Two decks')),
      isNot(moving),
      reason: 'the welcome cloud drifts on a normal boot',
    );
    // A scheduled frame without any input means the cloud is still ticking.
    expect(
      tester.binding.hasScheduledFrame,
      isTrue,
      reason: 'the welcome words animate on a normal boot',
    );

    // Drop the animated tree so the test ends with no live ticker.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    await pumpApp(tester);
    final still = tester.getTopLeft(find.text('Two decks'));
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.getTopLeft(find.text('Two decks')),
      still,
      reason: 'reduced motion leaves the words still',
    );
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'reduced motion leaves no stage ticker running',
    );
  });

  testWidgets('a fresh install opens setup instead of the mixer', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(find.text('Welcome to Mixar'), findsOneWidget);
  });

  testWidgets('the progress dots keep their place while pages change', (
    tester,
  ) async {
    await pumpApp(tester);
    final dots = find.byType(OnboardingProgressDots);
    final first = tester.getRect(dots);
    expect(find.bySemanticsLabel('Step 1 of 5'), findsOneWidget);

    await tapNext(tester);
    await tapNext(tester);
    expect(
      tester.getRect(dots),
      first,
      reason: 'the dots live outside the step switcher, so they cannot move',
    );
    // They still track the step they are on.
    expect(find.bySemanticsLabel('Step 3 of 5'), findsOneWidget);
  });

  testWidgets('without a controller the run is five steps and Start mixing '
      'opens the mixer', (tester) async {
    final settings = await pumpApp(tester);

    for (var step = 1; step <= 5; step++) {
      expect(
        find.bySemanticsLabel('Step $step of 5'),
        findsOneWidget,
        reason: 'step $step of the controller-less run',
      );
      if (step < 5) {
        await tapNext(tester);
      }
    }
    // The last page is the "ready" one, not a controller page.
    expect(find.text('You’re all set'), findsOneWidget);
    expect(find.text('Start mixing'), findsOneWidget);
    expect(
      find.byKey(kOnboardingSkipKey),
      findsNothing,
      reason: 'Skip is hidden on the last step',
    );

    await tapNext(tester);
    await tester.pumpAndSettle();

    expect(settings.stored.onboardingCompleted, isTrue);
    expect(find.byType(OnboardingPage), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('a detected controller adds its setup step and can be trusted', (
    tester,
  ) async {
    final settings = await pumpApp(tester, controllers: const [_ddj]);

    await tapNext(tester); // Appearance.
    await tapNext(tester); // Controller setup.
    expect(find.bySemanticsLabel('Step 3 of 6'), findsOneWidget);
    expect(find.text(_ddjMappingName), findsOneWidget);
    expect(
      find.textContaining('MIDI 1'),
      findsNothing,
      reason: 'the raw ALSA port name is not shown',
    );
    expect(find.text('Trust'), findsNothing);
    expect(find.text('Click to trust it.'), findsOneWidget);
    expect(
      find.bySemanticsLabel('$_ddjMappingName. Click to trust it.'),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons.check), findsNothing);

    await tester.tap(find.text(_ddjMappingName));
    await tester.pumpAndSettle();
    expect(find.text('Trusted. Connects by itself.'), findsOneWidget);
    expect(
      find.bySemanticsLabel('$_ddjMappingName. Trusted. Connects by itself.'),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons.check), findsOneWidget);

    // A second tap stops trusting the controller again.
    await tester.tap(find.text(_ddjMappingName));
    await tester.pumpAndSettle();
    expect(find.text('Click to trust it.'), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);

    await tester.tap(find.text(_ddjMappingName));
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.check), findsOneWidget);

    // Walk to the end and finish: 4 → … → 7, then the finish tap.
    await tapNextTimes(tester, 4);
    await tester.pumpAndSettle();

    expect(settings.stored.trustedControllerDeviceIds, [_ddjDeviceId]);
    expect(settings.stored.onboardingCompleted, isTrue);
  });

  testWidgets('more than three controllers wrap onto the next line', (
    tester,
  ) async {
    const controllers = [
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
    await pumpApp(tester, controllers: controllers);
    await tapNext(tester); // Appearance.
    await tapNext(tester); // Controller setup.
    expect(find.bySemanticsLabel('Step 3 of 6'), findsOneWidget);

    final tiles = find.byType(OnboardingChoiceTile);
    expect(tiles, findsNWidgets(controllers.length));
    final rects = [
      for (var index = 0; index < controllers.length; index++)
        tester.getRect(tiles.at(index)),
    ];
    expect(rects[1].top, rects[0].top);
    expect(rects[2].top, rects[0].top);
    expect(rects[2].width, closeTo(rects[0].width, 0.01));
    expect(rects[0].width, lessThan(372));
    expect(rects[3].top - rects[0].bottom, closeTo(24, 0.01));
    expect(rects[3].width, 372);
    expect(rects[3].center.dx, closeTo(640, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a port without a mapping does not create the controller step', (
    tester,
  ) async {
    await pumpApp(
      tester,
      controllers: const [
        DetectedController(portName: 'Midi Through:Midi Through Port-0 14:0'),
      ],
    );

    // Five steps, and the controller page is not one of them.
    expect(find.bySemanticsLabel('Step 1 of 5'), findsOneWidget);
    await tapNext(tester); // Appearance.
    await tapNext(tester); // Straight to the library.
    expect(find.textContaining('Midi Through'), findsNothing);
  });

  testWidgets('only libraries found on this machine get an import card', (
    tester,
  ) async {
    await pumpApp(tester, mixxxPath: '/home/someone/.mixxx/mixxxdb.sqlite');

    await tapNext(tester); // Appearance.
    await tapNext(tester); // Library.

    expect(find.text('Bring your library'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Mixxx. Found on this computer. Click to import.'),
      findsOneWidget,
    );
    expect(
      find.text('Rekordbox'),
      findsNothing,
      reason: 'a library that is not on disk gets no import card',
    );
    expect(
      find.textContaining('Rekordbox'),
      findsNothing,
      reason: 'the missing library is not named',
    );
    expect(
      find.text(
        'No other mixing software library was found on this computer. '
        'You can check this in Settings.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('one device with several MIDI ports is one controller', (
    tester,
  ) async {
    await pumpApp(
      tester,
      controllers: const [
        DetectedController(portName: 'Midi Through:Midi Through Port-0 14:0'),
        _ddj,
        _ddjPortTwo,
      ],
    );

    await tapNext(tester); // Appearance.
    await tapNext(tester); // Controller setup.

    expect(
      find.textContaining('One controller found'),
      findsOneWidget,
      reason: 'the count is devices, not MIDI ports',
    );
    expect(
      find.text(_ddjMappingName),
      findsOneWidget,
      reason: 'two ports of one device get a single row',
    );
    expect(
      find.textContaining('Midi Through'),
      findsNothing,
      reason: 'an unmapped port never reaches the step',
    );
  });

  testWidgets('the title-bar language menu switches live and Finish saves it', (
    tester,
  ) async {
    final settings = await pumpApp(tester);
    expect(find.bySemanticsLabel('Language, System language'), findsOneWidget);

    await openLanguageMenu(tester);
    expect(find.byKey(kOnboardingLanguageMenuKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kOnboardingLanguageMenuKey),
        matching: find.text('System language'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(kOnboardingLanguageOptionKey(UiLanguageSetting.ptBr)),
    );
    await tester.pumpAndSettle();
    // The draft drives the app: the page itself switches language immediately.
    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);
    expect(find.text('Bem-vindo ao Mixar'), findsOneWidget);
    expect(find.text('Welcome to Mixar'), findsNothing);
    expect(find.bySemanticsLabel('Idioma, Português (Brasil)'), findsOneWidget);
    // Accessibility copy is localized too: the dots announce Portuguese.
    expect(find.bySemanticsLabel('Passo 1 de 5'), findsOneWidget);

    // Walk to the end and finish with the language saved (1 → … → 5, finish).
    await tapNextTimes(tester, 5);
    await tester.pumpAndSettle();
    expect(settings.stored.uiLanguage, UiLanguageSetting.ptBr);
  });

  testWidgets('an accent picked during setup is what Finish saves', (
    tester,
  ) async {
    final settings = await pumpApp(tester);
    final semantics = tester.ensureSemantics();

    await pickVioletAccent(tester);

    expect(
      tester.getSemantics(find.bySemanticsLabel('Violet')),
      isSemantics(label: 'Violet', isButton: true, isSelected: true),
    );
    expect(
      find.text(
        'Pick a theme and an accent color. '
        'The whole app changes as you choose.',
      ),
      findsOneWidget,
    );
    final pictures = tester.widgetList<OnboardingAppPicture>(
      find.byType(OnboardingAppPicture),
    );
    expect(pictures, isNotEmpty);
    expect(
      pictures.every(
        (picture) => picture.accentPalette == MixarAccentPalette.violet,
      ),
      isTrue,
      reason: 'the theme previews rebuild with the chosen accent',
    );

    // The first tap reaches appearance; four more reach ready and finish.
    await tapNextTimes(tester, 4);
    await tester.pumpAndSettle();

    expect(settings.stored.accentPalette, AccentPaletteSetting.violet);
    expect(settings.stored.onboardingCompleted, isTrue);
    semantics.dispose();
  });

  testWidgets('Enter advances the flow and the theme segment previews live', (
    tester,
  ) async {
    final settings = await pumpApp(tester);
    final semantics = tester.ensureSemantics();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Step 2 of 5'), findsOneWidget);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('System. Follows your computer'),
      ),
      isSemantics(
        label: 'System. Follows your computer',
        isButton: true,
        isSelected: true,
      ),
    );

    await tester.tap(find.bySemanticsLabel('Dark. For dark booths'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Dark. For dark booths')),
      isSemantics(
        label: 'Dark. For dark booths',
        isButton: true,
        isSelected: true,
      ),
    );
    // The draft, not the saved file, drives the window: it is already dark.
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );

    await tapNext(tester); // Appearance → library.
    expect(find.bySemanticsLabel('Step 3 of 5'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Step 2 of 5'), findsOneWidget);

    await tapNextTimes(tester, 4);
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(settings.stored.theme, ThemeSetting.dark);
    semantics.dispose();
  });

  testWidgets('Skip marks setup done and drops the step edits', (tester) async {
    final settings = await pumpApp(tester);

    await pickVioletAccent(tester);
    expect(
      find.bySemanticsLabel('Violet'),
      findsOneWidget,
      reason: 'the edit must preview before Skip is pressed',
    );

    await tester.tap(find.byKey(kOnboardingSkipKey));
    await tester.pumpAndSettle();

    expect(settings.stored.onboardingCompleted, isTrue);
    expect(settings.stored.accentPalette, AccentPaletteSetting.teal);
    expect(find.byType(OnboardingPage), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('the privacy choice defaults to private and keeps shortcuts', (
    tester,
  ) async {
    await pumpApp(tester);
    // Welcome → appearance → library → privacy.
    await tapNextTimes(tester, 3);
    expect(find.bySemanticsLabel('Step 4 of 5'), findsOneWidget);

    expect(
      find.bySemanticsLabel(
        'Share nothing. No usage data or error reports are sent.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'Share anonymous data. App launches and error reports.',
      ),
      findsOneWidget,
    );
    expect(find.text('Your data, your choice'), findsOneWidget);
    expect(
      find.text(
        'Your music is never uploaded, and absolute file paths are removed '
        'from error reports. You can change this in Settings.',
      ),
      findsOneWidget,
    );
    expect(find.byType(MixarSwitch), findsNothing);

    await tester.tap(find.text('Share anonymous data'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Step 5 of 5'), findsOneWidget);
  });

  testWidgets('sharing picked in setup is what Finish saves', (tester) async {
    final settings = await pumpApp(tester);
    await tapNextTimes(tester, 3); // Privacy.
    await tester.tap(find.text('Share anonymous data'));
    await tester.pumpAndSettle();

    await tapNext(tester); // Ready.
    await tapNext(tester); // Start mixing.

    expect(settings.stored.analyticsEnabled, isTrue);
    expect(settings.stored.onboardingCompleted, isTrue);
  });

  testWidgets('Skip closes the language menu before leaving setup', (
    tester,
  ) async {
    final settings = await pumpApp(tester);
    await openLanguageMenu(tester);
    expect(find.byKey(kOnboardingLanguageMenuKey), findsOneWidget);

    // Skip stays reachable in the title bar while the menu is open and must
    // not leave the menu hanging over the mixer.
    await tester.tap(find.byKey(kOnboardingSkipKey));
    await tester.pumpAndSettle();

    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);
    expect(find.byType(OnboardingPage), findsNothing);
    expect(settings.stored.onboardingCompleted, isTrue);
  });

  testWidgets('Skip closes an open import confirmation dialog', (tester) async {
    final settings = await pumpApp(
      tester,
      mixxxPath: '/home/me/.mixxx/mixxxdb.sqlite',
      extraOverrides: [
        mixxxImportPreviewProvider.overrideWithValue(
          ({required dbPath}) async => MixxxImportPreview(
            dbPath: dbPath,
            trackCount: 3,
            missingFileCount: 0,
            playlistCount: 1,
            crateCount: 0,
            folderCount: 0,
          ),
        ),
      ],
    );
    await tapNext(tester); // Appearance.
    await tapNext(tester); // Library.
    await tester.tap(find.byType(OnboardingChoiceTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Import from Mixxx?'), findsOneWidget);

    // The dialog route's barrier starts below the title bar, so Skip stays
    // clickable and must pop the dialog before leaving setup.
    await tester.tap(find.byKey(kOnboardingSkipKey));
    await tester.pumpAndSettle();

    expect(find.text('Import from Mixxx?'), findsNothing);
    expect(find.byType(OnboardingPage), findsNothing);
    expect(settings.stored.onboardingCompleted, isTrue);
  });

  testWidgets('library success survives stepping to Privacy and back', (
    tester,
  ) async {
    const mediaChannel = MethodChannel(androidMediaAccessChannel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mediaChannel, (_) async => true);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(mediaChannel, null),
    );
    final transport = FakeLibraryTransport(
      addFolderCollectionHandler:
          ({required folderPath, required scanFolderTree, name}) async =>
              AddFolderCollectionResult(
                collection: LibraryCollectionSummary(
                  id: 'collection-1',
                  name: 'Summer Mix',
                  kind: 'folder',
                  path: folderPath,
                  trackCount: 5,
                ),
                added: 5,
                updated: 0,
                skipped: 0,
                failed: 0,
              ),
    );
    addTearDown(transport.dispose);
    await pumpApp(
      tester,
      extraOverrides: [
        libraryTransportProvider.overrideWith((_) async => transport),
        directoryPickerProvider.overrideWithValue(
          ({dialogTitle}) async => '/home/me/Music',
        ),
      ],
    );
    await tapNext(tester); // Appearance.
    await tapNext(tester); // Library.
    await tester.tap(find.text('Choose a music folder'));
    await tester.pumpAndSettle();
    expect(
      find.text('Added “Summer Mix”. Pick another folder if you want more.'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsOneWidget,
    );
    // Let the success toast clear so it cannot cover the footer action.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    await tapNext(tester); // Privacy.
    expect(find.text('Your data, your choice'), findsOneWidget);
    await tester.tap(find.byKey(kOnboardingBackKey));
    await tester.pumpAndSettle();

    expect(
      find.text('Added “Summer Mix”. Pick another folder if you want more.'),
      findsOneWidget,
    );
    final tile = tester.widget<OnboardingChoiceTile>(
      find.byType(OnboardingChoiceTile),
    );
    expect(tile.selected, isTrue);
    expect(tile.busy, isFalse);
    expect(
      find.descendant(
        of: find.byType(OnboardingChoiceTile),
        matching: find.byIcon(LucideIcons.check),
      ),
      findsOneWidget,
    );
    expect(transport.addFolderCollectionCalls, hasLength(1));
  });

  testWidgets('the language trigger is disabled while Start is saving', (
    tester,
  ) async {
    final gate = Completer<void>();
    final settings = FakeSettingsTransport(
      defaultAppSettings(),
      saveGate: gate.future,
    );
    await pumpSetup(tester, settings: settings);
    await tapNextTimes(tester, 4);
    expect(find.text('Start mixing'), findsOneWidget);

    final semantics = tester.ensureSemantics();
    await tester.tap(find.byKey(kOnboardingNextKey));
    await tester.pump();
    await tester.pump();

    expect(
      tester.getSemantics(find.bySemanticsLabel('Language, System language')),
      isSemantics(
        label: 'Language, System language',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    await tester.tap(
      find.byKey(kOnboardingLanguageButtonKey),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(find.byKey(kOnboardingLanguageMenuKey), findsNothing);
    expect(find.text('Welcome to Mixar'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(settings.stored.onboardingCompleted, isTrue);
    semantics.dispose();
  });

  testWidgets('An unreadable settings file still starts setup', (tester) async {
    // No preload: the page's own seed is the read that fails.
    await pumpSetup(tester, settingsUnreadable: true);

    expect(
      find.text('Welcome to Mixar'),
      findsOneWidget,
      reason: 'a failed load falls back to defaults instead of a spinner',
    );
    expect(find.byKey(kOnboardingNextKey), findsOneWidget);
  });

  testWidgets('Skip reports a failing settings read instead of throwing', (
    tester,
  ) async {
    await pumpSetup(tester, settingsUnreadable: true);

    await tester.tap(find.byKey(kOnboardingSkipKey));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(OnboardingPage), findsOneWidget, reason: 'still stuck');
  });

  testWidgets('A failed save leaves the flow usable', (tester) async {
    await pumpSetup(
      tester,
      settings: FakeSettingsTransport(
        defaultAppSettings(),
        saveError: Exception('disk full'),
      ),
    );

    // Walk to the last step and press Finish; the save throws.
    await tapNextTimes(tester, 5);
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingPage), findsOneWidget);
    // Skip is hidden on the last step, so Finish is the control that proves
    // the page is out of its busy lock.
    expect(
      tester.widget<AppButton>(find.byKey(kOnboardingNextKey)).onPress,
      isNotNull,
      reason: 'a failed save must not leave every control disabled',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Step 4 of 5'), findsOneWidget);
  });

  testWidgets('Finishing leaves no preview draft behind', (tester) async {
    late ProviderContainer container;
    final settings = FakeSettingsTransport(defaultAppSettings());
    await pumpSetup(
      tester,
      settings: settings,
      onContainer: (value) => container = value,
    );

    await tapNextTimes(tester, 5);
    await tester.pumpAndSettle();

    expect(settings.stored.onboardingCompleted, isTrue);
    // Settings can schedule setup for a later launch; a draft left here would
    // preview itself over the settings it is editing.
    expect(container.read(onboardingDraftProvider), isNull);
  });

  testWidgets('macOS leaves the setup corner to its traffic lights', (
    tester,
  ) async {
    // Baseline: not a desktop window, so nothing sits before the wordmark.
    final baseline = await pumpSetupBaseline(tester);

    await withHost(
      TargetPlatform.macOS,
      desktop: true,
      body: () async {
        await pumpSetupBaseline(tester);

        expect(
          logoLeft(tester),
          baseline + kMacOSWindowControlsInset,
          reason: 'the wordmark clears the system buttons by the same inset',
        );
        expect(find.byType(WindowTitleBarControls), findsNothing);
        expect(find.byType(WindowCaptionButton), findsNothing);
        expect(
          previewLights(),
          findsNothing,
          reason: 'a Mac draws real controls, never the preview markers',
        );
        for (final label in ['Close', 'Minimize', 'Zoom']) {
          expect(
            find.byWidgetPredicate(
              (widget) => widget is MTappable && widget.semanticsLabel == label,
            ),
            findsOneWidget,
            reason: 'the setup header owns the $label light',
          );
        }
        expect(
          tester.getSize(find.byType(MacOSTitleBarChrome)).height,
          48,
          reason: 'the top bar keeps its height',
        );
        expect(
          find.byType(DragToMoveArea),
          findsNWidgets(2),
          reason: 'the wordmark and the empty middle still move the window',
        );
        expect(
          find.byKey(kOnboardingSkipKey),
          findsOneWidget,
          reason: 'Skip stays reachable beside the reserved corner',
        );
        expect(tester.takeException(), isNull);

        await unmount(tester);
      },
    );
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('a ${platform.name} setup keeps the app buttons', (
      tester,
    ) async {
      await pumpSetup(
        tester,
        settings: FakeSettingsTransport(defaultAppSettings()),
      );
      final baseline = logoLeft(tester);

      await withHost(
        platform,
        desktop: true,
        body: () async {
          await pumpSetup(
            tester,
            settings: FakeSettingsTransport(defaultAppSettings()),
          );

          expect(
            logoLeft(tester),
            baseline,
            reason: 'no system buttons there, so nothing is reserved',
          );
          expect(find.byType(WindowTitleBarControls), findsOneWidget);
          expect(find.byType(WindowCaptionButton), findsNWidgets(3));
          expect(previewLights(), findsNothing);
          expect(tester.getSize(find.byType(MacOSTitleBarChrome)).height, 48);
          expect(find.byType(DragToMoveArea), findsNWidgets(2));
          expect(tester.takeException(), isNull);

          await unmount(tester);
        },
      );
    });
  }

  testWidgets('the Linux preview draws the setup reference lights', (
    tester,
  ) async {
    final baseline = await pumpSetupBaseline(tester);

    await withHost(
      TargetPlatform.linux,
      desktop: true,
      macOSPreview: true,
      body: () async {
        await pumpSetupBaseline(tester);

        expect(logoLeft(tester), baseline + kMacOSWindowControlsInset);
        expect(find.byType(WindowTitleBarControls), findsNothing);
        expect(find.byType(WindowCaptionButton), findsNothing);
        expect(previewLights(), findsOneWidget);
        expect(tester.getSize(find.byType(MacOSTitleBarChrome)).height, 48);
        expect(
          find.byKey(kOnboardingSkipKey),
          findsOneWidget,
          reason: 'Skip stays reachable beside the reserved corner',
        );
        expect(tester.takeException(), isNull);

        await unmount(tester);
      },
    );
  });
}
