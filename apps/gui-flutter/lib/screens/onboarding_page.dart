import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/onboarding/onboarding_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_appearance_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_backdrop.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_controllers_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_language_button.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_language_menu.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_layout.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_library_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_privacy_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_progress_dots.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ready_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_welcome_step.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/macos_title_bar_chrome.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:gui_flutter/widgets/shell/window_title_bar_controls.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:window_manager/window_manager.dart';

/// One page of the setup run, in order. The controller page is only in the
/// list when the host reported a MIDI input.
enum OnboardingStep {
  welcome,
  appearance,
  controllers,
  library,
  privacy,
  ready,
}

/// The run's pages, minus the ones that do not apply.
List<OnboardingStep> onboardingSteps({required bool hasController}) => [
  OnboardingStep.welcome,
  OnboardingStep.appearance,
  if (hasController) OnboardingStep.controllers,
  OnboardingStep.library,
  OnboardingStep.privacy,
  OnboardingStep.ready,
];

/// Keys the widget tests drive the flow with.
const ValueKey<String> kOnboardingNextKey = ValueKey('onboarding-next');
const ValueKey<String> kOnboardingBackKey = ValueKey('onboarding-back');
const ValueKey<String> kOnboardingSkipKey = ValueKey('onboarding-skip');

/// First-run setup: a full-window stage that replaces the mixer until setup is
/// finished or skipped.
///
/// Step edits stay in a local draft and are published to
/// `onboardingDraftProvider`, so the window itself previews the chosen theme,
/// accent and language. Only Finish writes them; Skip marks setup done and
/// drops them, which is what a user clicking past the flow expects.
class OnboardingPage extends ConsumerStatefulWidget {
  const new({required this.appTitle, super.key});

  final String appTitle;

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  int _index = 0;
  AppSettings? _draft;
  List<DetectedController> _controllers = const [];
  List<OnboardingStep> _steps = onboardingSteps(hasController: false);
  bool _busy = false;
  bool _languageMenuOpen = false;
  final _keyboardFocus = FocusNode(debugLabel: 'onboarding');
  final _languageFocus = FocusNode(debugLabel: 'onboarding-language');
  final _languageLink = LayerLink();

  @override
  void initState() {
    super.initState();
    unawaited(_seed());
  }

  @override
  void dispose() {
    _keyboardFocus.dispose();
    _languageFocus.dispose();
    super.dispose();
  }

  Future<void> _seed() async {
    AppSettings settings;
    try {
      settings = await ref.read(appSettingsProvider.future);
    } on Object catch (error) {
      // An unreadable settings file must not trap setup on a spinner. Saving
      // still re-reads the same provider, so this fallback cannot overwrite
      // whatever is on disk: the save fails with the toast instead.
      debugPrint('mixar: setup could not read settings: $error');
      settings = defaultAppSettings();
    }
    // The read above can resume after the page is gone; every call below uses
    // `ref`, which dies with the element.
    if (!mounted) {
      return;
    }
    // A fresh setup starts with no library result carried over from a previous
    // run in the same process.
    ref.read(onboardingLibraryProgressProvider.notifier).reset();
    // Probe fresh: a provider read before this page opened keeps its first
    // answer, and the hardware may have changed since.
    ref.invalidate(onboardingControllersProvider);
    // A failed MIDI probe means "no controller", never a blocked setup.
    // Only a controller Mixar has a mapping for gets a setup step: a bare MIDI
    // port (or the ALSA "Midi Through" virtual device) would be a dead row.
    final detected = await ref
        .read(onboardingControllersProvider.future)
        .catchError((Object _) => const <DetectedController>[]);
    // One row per device: a controller that exposes several MIDI ports is
    // still one controller, and trust is stored per device id anyway.
    // A row without a device id could not be trusted, so it would be a dead
    // card here; the host reports an id for every mapped bundle it returns.
    final byDevice = <String, DetectedController>{};
    for (final controller in detected) {
      final deviceId = controller.deviceId;
      if (deviceId != null) {
        byDevice.putIfAbsent(deviceId, () => controller);
      }
    }
    final controllers = byDevice.values.toList();
    if (!mounted) {
      return;
    }
    setState(() {
      _draft = settings;
      _controllers = controllers;
      _steps = onboardingSteps(hasController: controllers.isNotEmpty);
    });
    ref.read(onboardingDraftProvider.notifier).set(settings);
    _keyboardFocus.requestFocus();
  }

  void _apply(AppSettings next) {
    setState(() => _draft = next);
    ref.read(onboardingDraftProvider.notifier).set(next);
    // Some controls (the analytics switch) drop the window focus when a
    // pointer press lands while they are unfocused. The wizard's Enter and
    // arrow shortcuts live on [_keyboardFocus]; give them back once the press
    // has finished, but only when nothing else claimed focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _keyboardFocus.hasPrimaryFocus) {
        return;
      }
      final focused = FocusManager.instance.primaryFocus;
      if (focused == null || focused is FocusScopeNode) {
        _keyboardFocus.requestFocus();
      }
    });
  }

  void _closeLanguageMenu({bool returnFocus = false}) {
    if (_languageMenuOpen) {
      setState(() => _languageMenuOpen = false);
    }
    if (returnFocus && mounted) {
      _languageFocus.requestFocus();
    }
  }

  void _toggleLanguageMenu() {
    if (_busy) {
      return;
    }
    if (_languageMenuOpen) {
      _closeLanguageMenu(returnFocus: true);
    } else {
      setState(() => _languageMenuOpen = true);
    }
  }

  /// Dismiss any picker opened by a step before the run leaves the page.
  ///
  /// A select's dialog is a route above the page, and the onboarding title bar
  /// stays clickable above the dialog's scrim, so Skip (or Finish) can land
  /// with a picker still open; without this the dialog would outlive setup and
  /// hang over the mixer. Only dialogs are popped: a flow that pushed a page of
  /// its own keeps it, so this cannot cancel work it does not own.
  void _dismissOpenPanels() {
    _closeLanguageMenu();
    final pageRoute = ModalRoute.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    if (pageRoute == null || !navigator.canPop()) {
      return;
    }
    navigator.popUntil(
      (route) => route == pageRoute || route is! RawDialogRoute,
    );
  }

  bool get _last => _index == _steps.length - 1;

  void _next() {
    _closeLanguageMenu();
    if (_last) {
      unawaited(_finish());
      return;
    }
    setState(() => _index++);
  }

  void _back() {
    _closeLanguageMenu();
    if (_index == 0) {
      return;
    }
    setState(() => _index--);
  }

  Future<void> _finish() async {
    _dismissOpenPanels();
    final result = await _save(_draft!);
    if (result == null || !mounted) {
      // No page left to preview on or toast on: the mixer is already up.
      return;
    }
    // Hand the saved settings to the preview so the mixer swaps in on the
    // theme setup just used instead of flashing the previous one.
    ref.read(onboardingDraftProvider.notifier).set(result.saved);
    _reportOutcome(result);
  }

  void _reportSaveFailure(Object error) {
    showMixarToast(
      context: context,
      title: Text(AppLocalizations.of(context)!.onboardingSaveFailedToast),
      description: Text('$error'),
      variant: MixarToastVariant.destructive,
    );
  }

  /// The apply warning Settings shows when a kept-alive save failed to reach
  /// the running library or engine.
  void _reportOutcome(SaveAppSettingsResult result) {
    final error = result.applyError;
    if (error == null) {
      return;
    }
    showMixarToast(
      context: context,
      title: Text(AppLocalizations.of(context)!.settingsSavedNotAppliedToast),
      description: Text(error),
      variant: MixarToastVariant.destructive,
    );
  }

  Future<void> _skip() async {
    if (_busy) {
      return;
    }
    _dismissOpenPanels();
    // Lock the page before the first await: the settings read can take a
    // frame, and a second click would enter `_save` twice.
    setState(() => _busy = true);
    // Skip means "not now": persist the saved settings, not the step edits.
    final AppSettings saved;
    try {
      saved = await ref.read(appSettingsProvider.future);
    } on Object catch (e) {
      // Skip keeps what is already saved; without a readable save there is
      // nothing to keep. Report it instead of failing with an unhandled error.
      if (mounted) {
        setState(() => _busy = false);
        _reportSaveFailure(e);
      }
      return;
    }
    // The read above can resume after the page is gone (fast skip, or a slow
    // settings load), and `_save` opens with `setState`.
    if (!mounted) {
      return;
    }
    final result = await _save(saved);
    if (!mounted) {
      return;
    }
    // Skip keeps no step edits, but the save it makes can still fail to apply.
    if (result != null) {
      _reportOutcome(result);
    }
  }

  /// Persist [settings] with setup marked done. Returns `null` on failure.
  ///
  /// The save's own invalidation can swap `home` for the mixer mid-flight,
  /// which kills this page's `ref`. Everything after that point therefore runs
  /// on a container captured while the page is still mounted.
  Future<SaveAppSettingsResult?> _save(AppSettings settings) async {
    _closeLanguageMenu();
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _busy = true);
    final SaveAppSettingsResult result;
    try {
      result = await saveAppSettings(
        ref,
        copyAppSettings(settings, onboardingCompleted: true),
        container: container,
      );
    } on Object catch (e) {
      if (mounted) {
        // Back/Next/Skip and the keyboard all read `_busy`: leaving it set
        // after a failure would lock the page until a restart.
        setState(() => _busy = false);
        _reportSaveFailure(e);
      }
      return null;
    }
    if (result.trustedControllersChanged) {
      // A running controller host keeps the old trust list until these refresh,
      // and it has to happen even when this page is already gone.
      container
        ..invalidate(controllerTransportProvider)
        ..invalidate(controllerMappingsProvider)
        ..invalidate(controllerDevicesProvider);
    }
    if (mounted) {
      setState(() => _busy = false);
    }
    container.read(onboardingLibraryProgressProvider.notifier).reset();
    return result;
  }

  /// Enter advances, arrows walk the flow. Buttons keep their own focus order;
  /// this only fires when no control has taken the key.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape && _languageMenuOpen) {
      _closeLanguageMenu(returnFocus: true);
      return KeyEventResult.handled;
    }
    if (_busy || _draft == null) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.arrowRight) {
      _next();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final draft = _draft;
    if (draft == null) {
      return ColoredBox(
        color: theme.colors.background,
        child: Center(
          child: MLoader(
            semanticsLabel: AppLocalizations.of(context)!.commonLoading,
          ),
        ),
      );
    }
    final duration = onboardingMotionDisabled(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layoutMode = onboardingLayoutModeFor(constraints.biggest);
        return OnboardingLayoutScope(
          mode: layoutMode,
          child: Focus(
            focusNode: _keyboardFocus,
            onKeyEvent: _onKey,
            child: Stack(
              fit: StackFit.expand,
              children: [
                OnboardingBackdrop(
                  accentPalette: accentPaletteFromSettings(draft.accentPalette),
                ),
                Column(
                  children: [
                    _TopBar(
                      appTitle: widget.appTitle,
                      layoutMode: layoutMode,
                      showSkip: !_last,
                      busy: _busy,
                      languageValue: draft.uiLanguage,
                      languageLink: _languageLink,
                      languageFocus: _languageFocus,
                      onLanguagePressed: _toggleLanguageMenu,
                      onSkip: _skip,
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: duration,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.015),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.center,
                          fit: StackFit.expand,
                          children: [...previous, ?current],
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(_index),
                          child: _step(draft),
                        ),
                      ),
                    ),
                    _Footer(
                      index: _index,
                      total: _steps.length,
                      last: _last,
                      busy: _busy,
                      layoutMode: layoutMode,
                      onBack: _back,
                      onNext: _next,
                    ),
                  ],
                ),
                if (_languageMenuOpen) ...[
                  // Leave the title bar reachable while the menu is open so
                  // Skip and the language trigger stay live; the rest of the
                  // stage dismisses the menu on an outside press.
                  Positioned.fill(
                    child: Column(
                      children: [
                        const SizedBox(height: kOnboardingTitleBarHeight),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _closeLanguageMenu(returnFocus: true),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    child: OnboardingLanguageMenu(
                      link: _languageLink,
                      value: draft.uiLanguage,
                      onSelected: (language) {
                        _apply(copyAppSettings(draft, uiLanguage: language));
                        _closeLanguageMenu(returnFocus: true);
                      },
                      onClose: () => _closeLanguageMenu(returnFocus: true),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _step(AppSettings draft) => switch (_steps[_index]) {
    OnboardingStep.welcome => const OnboardingWelcomeStep(),
    OnboardingStep.appearance => OnboardingAppearanceStep(
      draft: draft,
      onChanged: _apply,
    ),
    OnboardingStep.controllers => OnboardingControllersStep(
      draft: draft,
      controllers: _controllers,
      onChanged: _apply,
    ),
    OnboardingStep.library => const OnboardingLibraryStep(),
    OnboardingStep.privacy => OnboardingPrivacyStep(
      draft: draft,
      onChanged: _apply,
    ),
    OnboardingStep.ready => const OnboardingReadyStep(),
  };
}

/// Brand, language, skip, window controls.
class _TopBar extends StatelessWidget {
  const new({
    required this.appTitle,
    required this.layoutMode,
    required this.showSkip,
    required this.busy,
    required this.languageValue,
    required this.languageLink,
    required this.languageFocus,
    required this.onLanguagePressed,
    required this.onSkip,
  });

  final String appTitle;
  final OnboardingLayoutMode layoutMode;
  final bool showSkip;
  final bool busy;
  final UiLanguageSetting languageValue;
  final LayerLink languageLink;
  final FocusNode languageFocus;
  final VoidCallback onLanguagePressed;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final desktop = isDesktopWindow;
    final compact = layoutMode != OnboardingLayoutMode.wide;
    Widget maybeDrag(Widget child) =>
        desktop ? DragToMoveArea(child: child) : child;

    final logoPadding = compact ? 8.0 : 16.0;

    return MacOSTitleBarChrome(
      child: SizedBox(
        height: kOnboardingTitleBarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final leadingWidth =
                  (usesMacOSTitleBarLayout ? kMacOSWindowControlsInset : 0.0) +
                  66 +
                  logoPadding * 2;
              final rightMax = constraints.maxWidth - leadingWidth - 2;
              return Row(
                children: [
                  // The macOS layout keeps its traffic lights in the leading
                  // corner; the row starts to their right, not under them.
                  if (usesMacOSTitleBarLayout)
                    const SizedBox(width: kMacOSWindowControlsInset),
                  maybeDrag(
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: logoPadding),
                      child: Center(
                        child: Semantics(
                          label: appTitle,
                          image: true,
                          child: ColorFiltered(
                            colorFilter: ColorFilter.mode(
                              theme.colors.foreground,
                              BlendMode.srcIn,
                            ),
                            child: Image.asset(kMixarLogoAsset, height: 14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: maybeDrag(const SizedBox.expand())),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: rightMax > 0 ? rightMax : 0,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Flexible(
                          flex: 2,
                          child: OnboardingLanguageButton(
                            value: languageValue,
                            link: languageLink,
                            focusNode: languageFocus,
                            onPressed: busy ? null : onLanguagePressed,
                          ),
                        ),
                        if (!busy && showSkip)
                          Flexible(
                            child: AppButton(
                              key: kOnboardingSkipKey,
                              variant: MixarButtonVariant.ghost,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              mainAxisSize: MainAxisSize.min,
                              shrinkContent: true,
                              onPress: onSkip,
                              child: Text(
                                l10n.onboardingSkip,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                        else
                          const SizedBox(height: 36, width: 84),
                        if (desktop && !usesMacOSTitleBarLayout)
                          const WindowTitleBarControls(),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Back, progress dots and the primary action, fixed at the bottom of the
/// stage while the step content above scrolls.
class _Footer extends StatelessWidget {
  const new({
    required this.index,
    required this.total,
    required this.last,
    required this.busy,
    required this.layoutMode,
    required this.onBack,
    required this.onNext,
  });

  final int index;
  final int total;
  final bool last;
  final bool busy;
  final OnboardingLayoutMode layoutMode;
  final VoidCallback onBack;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    Widget backButton() => AppButton(
      key: kOnboardingBackKey,
      variant: MixarButtonVariant.ghost,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      mainAxisSize: MainAxisSize.min,
      shrinkContent: true,
      onPress: busy ? null : onBack,
      child: _FooterActionLabel(
        label: l10n.onboardingBack,
        icon: LucideIcons.arrowLeft,
        iconSize: 18,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
    Widget nextButton({required bool expand}) => AppButton(
      key: kOnboardingNextKey,
      size: MixarSize.xl,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      shrinkContent: true,
      onPress: busy ? null : onNext,
      child: _FooterActionLabel(
        label: last ? l10n.onboardingStart : l10n.onboardingNext,
        icon: LucideIcons.arrowRight,
        iconSize: 20,
        iconTrailing: true,
        labelStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
      ),
    );

    if (layoutMode == OnboardingLayoutMode.narrow) {
      return SizedBox(
        height: 128,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OnboardingProgressDots(step: index, total: total),
              const SizedBox(height: 24),
              Row(
                spacing: 12,
                children: [
                  if (index > 0) backButton(),
                  Expanded(child: nextButton(expand: true)),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final wide = layoutMode == OnboardingLayoutMode.wide;
    final horizontal = wide ? 80.0 : 24.0;
    final bottom = wide ? 40.0 : 16.0;
    return SizedBox(
      height: wide ? 88 : 64,
      child: Padding(
        padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, bottom),
        child: Row(
          children: [
            SizedBox(
              width: 180,
              child: Align(
                alignment: Alignment.centerLeft,
                child: index > 0 ? backButton() : const SizedBox.shrink(),
              ),
            ),
            Expanded(
              child: Center(
                child: OnboardingProgressDots(step: index, total: total),
              ),
            ),
            SizedBox(
              width: 180,
              child: Align(
                alignment: Alignment.centerRight,
                child: nextButton(expand: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Icon + label row shared by both footer actions, so their sizing and
/// ellipsis behaviour cannot drift apart.
class _FooterActionLabel extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.iconSize,
    required this.labelStyle,
    this.iconTrailing = false,
  });

  final String label;
  final IconData icon;
  final double iconSize;
  final TextStyle labelStyle;
  final bool iconTrailing;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon, size: iconSize);
    final text = Flexible(
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: labelStyle,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: iconTrailing ? [text, glyph] : [glyph, text],
    );
  }
}
