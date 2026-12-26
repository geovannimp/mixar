import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/shell_tab.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/fx_params.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/header_panel_provider.dart';
import 'package:gui_flutter/widgets/mixer/beat_fx_panel.dart';
import 'package:gui_flutter/widgets/mixer/levels_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_command.dart';
import 'package:gui_flutter/widgets/settings/settings_insets.dart';
import 'package:gui_flutter/widgets/settings/settings_search_field.dart';
import 'package:gui_flutter/widgets/shell/app_back_button.dart';
import 'package:gui_flutter/widgets/shell/app_pages_menu.dart';
import 'package:gui_flutter/widgets/shell/header_beat_fx_group.dart';
import 'package:gui_flutter/widgets/shell/header_drag_area.dart';
import 'package:gui_flutter/widgets/shell/header_levels_button.dart';
import 'package:gui_flutter/widgets/shell/header_library_button.dart';
import 'package:gui_flutter/widgets/shell/header_panel_surface.dart';
import 'package:gui_flutter/widgets/shell/macos_title_bar_chrome.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/window_title_bar_controls.dart';

/// Height of the app header strip: 40 on desktop windows, 48 on touch.
///
/// Its body below is the stage for full-window overlays: the mixer's library
/// drawer is inset by this, so it never covers the window controls.
double get kAppHeaderHeight => isDesktopWindow ? 40 : 48;

typedef _FitKey = ({
  double width,
  double barHeight,
  double textScale,
  ShellTab tab,
  bool showFxBar,
  bool drawerAvailable,
  bool controlsVisible,
  FxKind fxKind,
  String fxDivision,
});

/// Pages title (centre) | levels / back | Beat FX, library, window controls.
class AppHeader extends ConsumerStatefulWidget {
  const new({
    required this.appTitle,
    required this.tab,
    required this.onTabChanged,
    this.windowDragHooks,
    super.key,
  });

  final String appTitle;
  final ShellTab tab;
  final Future<void> Function(ShellTab) onTabChanged;

  /// Window drag hooks; defaults to the desktop host window.
  final HeaderWindowDragHooks? windowDragHooks;

  @override
  ConsumerState<AppHeader> createState() => _AppHeaderState();
}

class _AppHeaderState extends ConsumerState<AppHeader> {
  final _panelPortal = OverlayPortalController();
  final _pagesKey = GlobalKey();
  final _leftGroupKey = GlobalKey();
  final _rightGroupKey = GlobalKey();
  final _backKey = GlobalKey();
  final _controlsKey = GlobalKey();
  final _levelsTriggerKey = GlobalKey();
  final _fxSettingsTriggerKey = GlobalKey();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Settings search');
  final _levelsFocus = FocusNode(debugLabel: 'Header Levels');
  final _fxSettingsFocus = FocusNode(debugLabel: 'Header Beat FX settings');
  final _levelsPanelFocus = FocusNode(debugLabel: 'Levels panel');
  final _beatFxPanelFocus = FocusNode(debugLabel: 'Beat FX panel');
  final _levelsGroup = Object();
  final _beatFxGroup = Object();

  FocusNode? _panelTriggerFocus;
  var _panelKeyboardOpened = false;
  var _panelFocusEngaged = false;
  var _suppressFocusReturn = false;
  var _fitStep = 0;
  var _forceHideBeatFx = false;
  var _forceHideLibrary = false;
  var _searchWidth = kSettingsSearchMaxWidth;
  var _searchFieldAvailable = false;
  var _pagesShiftLeft = 0.0;
  double? _settingsBackMaxWidth;
  _FitKey? _lastFitKey;
  late final HeaderWindowDragHooks _windowDragHooks;

  @override
  void initState() {
    super.initState();
    _windowDragHooks =
        widget.windowDragHooks ?? HeaderWindowDragHooks.fromWindow();
    _searchController.text = ref.read(settingsSearchProvider).query;
    _searchFocus.addListener(_onSearchFocusChanged);
    _levelsPanelFocus.addListener(_rememberPanelFocus);
    _beatFxPanelFocus.addListener(_rememberPanelFocus);
    _panelPortal.show();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    ref.listenManual<SettingsSearchState>(settingsSearchProvider, (
      previous,
      next,
    ) {
      if (_searchController.text != next.query) {
        _searchController.value = TextEditingValue(
          text: next.query,
          selection: TextSelection.collapsed(offset: next.query.length),
        );
      }
      if (previous != null && previous.focusRequest != next.focusRequest) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _searchFieldAvailable) {
            _searchFocus.requestFocus();
          }
        });
      }
      if (!next.focused && _searchFocus.hasFocus) {
        _searchFocus.unfocus();
      }
    });
    ref.listenManual<HeaderPanel>(headerPanelProvider, (previous, next) {
      if (next == HeaderPanel.none && previous != HeaderPanel.none) {
        _handlePanelClosed();
      }
    });
    ref.listenManual<bool>(libraryDrawerOpenProvider, (previous, next) {
      if (next && !(previous ?? false)) {
        _suppressAndClosePanel();
      }
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _searchFocus.removeListener(_onSearchFocusChanged);
    _levelsPanelFocus.removeListener(_rememberPanelFocus);
    _beatFxPanelFocus.removeListener(_rememberPanelFocus);
    _searchController.dispose();
    _searchFocus.dispose();
    _levelsFocus.dispose();
    _fxSettingsFocus.dispose();
    _levelsPanelFocus.dispose();
    _beatFxPanelFocus.dispose();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    if (!mounted) {
      return;
    }
    final focused = _searchFocus.hasFocus;
    if (ref.read(settingsSearchProvider).focused != focused) {
      ref.read(settingsSearchProvider.notifier).setFocused(focused);
    }
  }

  void _clearSearchText() {
    _searchController.clear();
    ref.read(settingsSearchProvider.notifier).clearQuery();
  }

  void _handleSearchEscape() {
    if (_searchController.text.isNotEmpty) {
      _clearSearchText();
      return;
    }
    _searchFocus.unfocus();
  }

  bool get _panelHasFocus =>
      _levelsPanelFocus.hasFocus || _beatFxPanelFocus.hasFocus;

  void _rememberPanelFocus() {
    if (_panelHasFocus) {
      _panelFocusEngaged = true;
    }
  }

  void _capturePanelFocusBeforeClose() {
    if (_panelHasFocus) {
      _panelKeyboardOpened = true;
      _panelFocusEngaged = true;
    }
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent) {
      final keyboard = HardwareKeyboard.instance;
      if (widget.tab == ShellTab.settings &&
          _searchFieldAvailable &&
          !keyboard.isAltPressed &&
          !keyboard.isShiftPressed &&
          (keyboard.isControlPressed || keyboard.isMetaPressed) &&
          event.logicalKey == LogicalKeyboardKey.keyF) {
        ref.read(settingsSearchProvider.notifier).requestFocus();
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        final panel = ref.read(headerPanelProvider);
        if (panel != HeaderPanel.none) {
          _capturePanelFocusBeforeClose();
          ref.read(headerPanelProvider.notifier).close();
          return true;
        }
      }
    }
    return false;
  }

  void _handlePanelClosed() {
    final trigger = _panelTriggerFocus;
    final shouldReturn = _panelKeyboardOpened || _panelFocusEngaged;
    final suppress = _suppressFocusReturn;
    _panelTriggerFocus = null;
    _panelKeyboardOpened = false;
    _panelFocusEngaged = false;
    _suppressFocusReturn = false;
    if (!shouldReturn || suppress || trigger == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (ref.read(headerPanelProvider) != HeaderPanel.none) {
        return;
      }
      if (trigger.context != null && trigger.canRequestFocus) {
        trigger.requestFocus();
      }
    });
  }

  void _togglePanel(HeaderPanel panel, FocusNode trigger) {
    final keyboard = trigger.hasFocus;
    if (ref.read(headerPanelProvider) == panel) {
      _capturePanelFocusBeforeClose();
      ref.read(headerPanelProvider.notifier).close();
      return;
    }
    _panelTriggerFocus = trigger;
    _panelKeyboardOpened = keyboard;
    _panelFocusEngaged = false;
    ref.read(headerPanelProvider.notifier).open(panel);
    if (keyboard) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(headerPanelProvider) != panel) {
          return;
        }
        final target = panel == HeaderPanel.levels
            ? _levelsPanelFocus
            : _beatFxPanelFocus;
        target.requestFocus();
      });
    }
  }

  void _suppressAndClosePanel() {
    if (ref.read(headerPanelProvider) == HeaderPanel.none) {
      return;
    }
    _suppressFocusReturn = true;
    ref.read(headerPanelProvider.notifier).close();
  }

  void _closeBeatFxPanelIfOpen() {
    if (ref.read(headerPanelProvider) != HeaderPanel.beatFx) {
      return;
    }
    final trigger = _panelTriggerFocus;
    final heldFocus =
        _panelKeyboardOpened ||
        _panelFocusEngaged ||
        _panelHasFocus ||
        (trigger?.hasFocus ?? false);
    if (heldFocus) {
      // The Beat FX trigger is about to disappear with showFxBar; hand focus
      // to the always-available Levels trigger and let the close path restore
      // it there.
      _panelTriggerFocus = _levelsFocus;
      _panelKeyboardOpened = true;
      _panelFocusEngaged = true;
      _suppressFocusReturn = false;
      if (_levelsFocus.context != null) {
        _levelsFocus.requestFocus();
      }
      ref.read(headerPanelProvider.notifier).close();
      return;
    }
    _suppressAndClosePanel();
  }

  void _dismissOutside(HeaderPanel panel) {
    if (ref.read(headerPanelProvider) == panel) {
      _capturePanelFocusBeforeClose();
      ref.read(headerPanelProvider.notifier).close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final desktop = isDesktopWindow;
    final barHeight = kAppHeaderHeight;
    final panel = ref.watch(headerPanelProvider);
    final searchState = ref.watch(settingsSearchProvider);
    final narrowSettingsSection = ref.watch(settingsNarrowNavProvider);
    final drawerAvailable =
        ref.watch(
          appSettingsProvider.select(
            (settings) => settings.maybeWhen(
              data: (s) => s.libraryDrawerEnabled,
              orElse: () => defaultAppSettings().libraryDrawerEnabled,
            ),
          ),
        ) ||
        ref.watch(mixerLibraryForcedDrawerProvider);
    final showFxBarSelection = appSettingsProvider.select<bool>(
      (settings) => settings.maybeWhen(
        data: (s) => s.showFxBar,
        orElse: () => defaultAppSettings().showFxBar,
      ),
    );
    final showFxBar = ref.watch(showFxBarSelection);
    ref.listen<bool>(showFxBarSelection, (previous, next) {
      if ((previous ?? false) && !next) {
        _closeBeatFxPanelIfOpen();
      }
    });
    final fx = ref.watch(
      fxSlotsProvider.select((slots) {
        final slot = slots.length > kBeatFxSlot ? slots[kBeatFxSlot] : null;
        return (
          kind: slot?.kind ?? FxKind.echo,
          enabled: slot?.enabled ?? false,
          divisionIndex: fxDivisionIndexFrom(slot?.params),
        );
      }),
    );
    final running = ref.watch(engineRunningProvider);
    final libraryOpen = ref.watch(libraryDrawerOpenProvider);
    final divisions = fxDivisionLabels(fx.kind);
    final fxDivisionLabel = divisions.isEmpty
        ? ''
        : fxDivisionDisplayLabel(
            divisions[fx.divisionIndex.clamp(0, divisions.length - 1)],
          );
    final leadingInset =
        (usesMacOSTitleBarLayout ? kMacOSWindowControlsInset : 0.0) + 8;
    const itemGap = 8.0;
    const fitGap = 0.0;
    final booth = widget.tab == ShellTab.mixer;
    final beatFxVisible = booth && showFxBar;
    final libraryVisible = booth && drawerAvailable;
    final controlsVisible = desktop && !usesMacOSTitleBarLayout;
    // The window controls sit flush to the right edge, as native chrome; with
    // no controls the bar keeps the shared 8px edge margin.
    final trailingInset = controlsVisible ? 0.0 : kHeaderPanelEdgeMargin;
    final step = _fitStep;
    final showPercent = step < 1;
    final showBeatLength = step < 2;
    final showLibraryText = step < 3;
    final showLevelsMeter = step < 4;
    final hideBeatFx = _forceHideBeatFx;
    final hideLibrary = _forceHideLibrary;

    // Card, not the app canvas: the header sits directly on the decks/mixer
    // panel, so both read as one piece of chrome in every theme.
    //
    // The bottom hairline is painted in the foreground so it lands on top of
    // the card fill. It lives here, not on the waveform pane, so Settings gets
    // the same separation under the tab bar.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
        ),
      ),
      child: ColoredBox(
        color: theme.colors.card,
        child: MacOSTitleBarChrome(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final showSearch =
                  widget.tab == ShellTab.settings &&
                  width >= kSettingsNarrowBreakpoint;
              _searchFieldAvailable = showSearch;
              final searchHeight = barHeight <= 40 ? 32.0 : 36.0;
              final fitKey = (
                width: width,
                barHeight: barHeight,
                textScale: textScale,
                tab: widget.tab,
                showFxBar: showFxBar,
                drawerAvailable: drawerAvailable,
                controlsVisible: controlsVisible,
                fxKind: fx.kind,
                fxDivision: fxDivisionLabel,
              );

              final narrowSettingsHeader =
                  widget.tab == ShellTab.settings &&
                  width < kSettingsNarrowBreakpoint;
              if (narrowSettingsHeader) {
                _scheduleSettingsBackFitCheck(width: width);
              } else if (_settingsBackMaxWidth != null) {
                _scheduleClearSettingsBackMaxWidth();
              }
              if (booth) {
                _scheduleFitCheck(
                  fitKey: fitKey,
                  width: width,
                  leadingInset: leadingInset,
                  trailingInset: trailingInset,
                  gap: fitGap,
                  step: step,
                  beatFxVisible: beatFxVisible,
                  libraryVisible: libraryVisible,
                  hideBeatFx: hideBeatFx,
                  hideLibrary: hideLibrary,
                );
              }
              if (showSearch) {
                _scheduleSettingsSearchFitCheck(
                  width: width,
                  trailingInset: trailingInset,
                  controlsVisible: controlsVisible,
                );
              }

              return OverlayPortal(
                controller: _panelPortal,
                overlayChildBuilder: _buildPanelOverlay,
                child: SizedBox(
                  height: barHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // The chrome the buttons leave free moves the window. It
                      // sits under the controls, so a press on one never
                      // drags.
                      if (desktop)
                        HeaderDragArea(
                          isOverControl: _pointerOverControl,
                          hooks: _windowDragHooks,
                        )
                      else
                        const SizedBox.expand(),
                      // The wordmark names the app and the page beside it
                      // opens the pages menu; macOS keeps its traffic lights
                      // in the far corner and draws them over this strip.
                      Align(
                        child: Transform.translate(
                          offset: Offset(showSearch ? -_pagesShiftLeft : 0, 0),
                          child: SizedBox(
                            key: _pagesKey,
                            height: barHeight,
                            child: AppPagesMenu(
                              appTitle: widget.appTitle,
                              current: widget.tab,
                              onSelect: widget.onTabChanged,
                              // A top-docked library drawer paints above the
                              // shell's anchored menus; close it first so the
                              // pages it would cover can be picked.
                              onBeforeOpen: () {
                                _suppressAndClosePanel();
                                ref
                                    .read(libraryDrawerOpenProvider.notifier)
                                    .set(false);
                              },
                            ),
                          ),
                        ),
                      ),
                      // Other pages keep the back way in the leading slot.
                      Positioned(
                        left: usesMacOSTitleBarLayout
                            ? kMacOSWindowControlsInset
                            : 0.0,
                        top: 0,
                        bottom: 0,
                        child: SizedBox(
                          key: _backKey,
                          height: barHeight,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: narrowSettingsHeader
                                  ? (_settingsBackMaxWidth ?? double.infinity)
                                  : double.infinity,
                            ),
                            child: AppBackButton(
                              visible: widget.tab != ShellTab.mixer,
                              label:
                                  widget.tab == ShellTab.settings &&
                                      narrowSettingsSection
                                  ? l10n.settingsBackToSettingsLabel
                                  : l10n.settingsBackToBoothLabel,
                              semanticsLabel:
                                  widget.tab == ShellTab.settings &&
                                      narrowSettingsSection
                                  ? l10n.settingsBackToSettingsSemantics
                                  : l10n.settingsBackToBoothSemantics,
                              onPress: () {
                                if (widget.tab == ShellTab.settings &&
                                    narrowSettingsSection) {
                                  unawaited(
                                    ref
                                        .read(
                                          settingsNarrowNavProvider.notifier,
                                        )
                                        .back(),
                                  );
                                } else {
                                  unawaited(
                                    widget.onTabChanged(ShellTab.mixer),
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                      if (booth)
                        Positioned(
                          left: leadingInset,
                          top: 0,
                          height: barHeight,
                          child: Row(
                            key: _leftGroupKey,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TapRegion(
                                groupId: _levelsGroup,
                                child: HeaderLevelsButton(
                                  key: _levelsTriggerKey,
                                  barHeight: barHeight,
                                  selected: panel == HeaderPanel.levels,
                                  showMeter: showLevelsMeter,
                                  focusNode: _levelsFocus,
                                  onPress: () => _togglePanel(
                                    HeaderPanel.levels,
                                    _levelsFocus,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Positioned(
                        right: trailingInset,
                        top: 0,
                        height: barHeight,
                        child: Row(
                          key: _rightGroupKey,
                          mainAxisSize: MainAxisSize.min,
                          spacing: itemGap,
                          children: [
                            if (beatFxVisible && !hideBeatFx)
                              HeaderBeatFxGroup(
                                barHeight: barHeight,
                                kind: fx.kind,
                                on: fx.enabled,
                                divisionIndex: fx.divisionIndex,
                                running: running,
                                panelOpen: panel == HeaderPanel.beatFx,
                                showPercent: showPercent,
                                showBeatLength: showBeatLength,
                                settingsFocusNode: _fxSettingsFocus,
                                settingsGroupId: _beatFxGroup,
                                settingsTriggerKey: _fxSettingsTriggerKey,
                                onFxPress: () {
                                  unawaited(
                                    runHeaderFxArm(context, ref, !fx.enabled),
                                  );
                                },
                                onSettingsPress: () => _togglePanel(
                                  HeaderPanel.beatFx,
                                  _fxSettingsFocus,
                                ),
                              ),
                            if (libraryVisible && !hideLibrary)
                              HeaderLibraryButton(
                                barHeight: barHeight,
                                selected: libraryOpen,
                                showLabel: showLibraryText,
                                onPress: () {
                                  _suppressAndClosePanel();
                                  ref
                                      .read(libraryDrawerOpenProvider.notifier)
                                      .toggle();
                                },
                              ),
                            if (showSearch)
                              Padding(
                                padding: EdgeInsets.only(
                                  right: controlsVisible ? 4 : 0,
                                ),
                                child: SettingsSearchField(
                                  width: _searchWidth,
                                  height: searchHeight,
                                  controller: _searchController,
                                  focusNode: _searchFocus,
                                  query: searchState.query,
                                  focused: searchState.focused,
                                  onChanged: (value) => ref
                                      .read(settingsSearchProvider.notifier)
                                      .setQuery(value),
                                  onClear: () {
                                    _clearSearchText();
                                    _searchFocus.requestFocus();
                                  },
                                  onEscape: _handleSearchEscape,
                                ),
                              ),
                            if (controlsVisible)
                              WindowTitleBarControls(key: _controlsKey),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _scheduleSettingsBackFitCheck({required double width}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.tab != ShellTab.settings) {
        return;
      }
      final pagesBox =
          _pagesKey.currentContext?.findRenderObject() as RenderBox?;
      if (pagesBox == null || !pagesBox.hasSize) {
        return;
      }
      final pagesLeft = (width - pagesBox.size.width) / 2;
      final backInset = usesMacOSTitleBarLayout
          ? kMacOSWindowControlsInset
          : 0.0;
      final available = math.max(0.0, pagesLeft - backInset - 8.0);
      final current = _settingsBackMaxWidth;
      if (current == null || (current - available).abs() > 0.5) {
        setState(() => _settingsBackMaxWidth = available);
      }
    });
  }

  void _scheduleClearSettingsBackMaxWidth() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _settingsBackMaxWidth == null) {
        return;
      }
      setState(() => _settingsBackMaxWidth = null);
    });
  }

  void _scheduleSettingsSearchFitCheck({
    required double width,
    required double trailingInset,
    required bool controlsVisible,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_searchFieldAvailable) {
        return;
      }
      final pagesBox =
          _pagesKey.currentContext?.findRenderObject() as RenderBox?;
      if (pagesBox == null || !pagesBox.hasSize) {
        return;
      }
      final controlsBox = controlsVisible
          ? _controlsKey.currentContext?.findRenderObject() as RenderBox?
          : null;
      if (controlsVisible && (controlsBox == null || !controlsBox.hasSize)) {
        return;
      }
      final controlsWidth = controlsBox?.size.width ?? 0.0;
      final gapToControls = controlsVisible ? 12.0 : 0.0;
      final searchRight = width - trailingInset - controlsWidth - gapToControls;
      final fullPagesWidth = pagesBox.size.width;
      final centeredPagesRight = width / 2 + fullPagesWidth / 2;
      final centeredAvailable = searchRight - centeredPagesRight;
      final double target;
      final double shift;
      if (centeredAvailable >= kSettingsSearchMinWidth) {
        target = centeredAvailable
            .clamp(kSettingsSearchMinWidth, kSettingsSearchMaxWidth)
            .toDouble();
        shift = 0;
      } else {
        // Shrink the field to 140 first; if even that leaves the centred pages
        // menu colliding with window controls + field, shift the unchanged
        // menu left just enough inside the title-area gap instead of dropping
        // the desktop hint or cutting into the field.
        target = kSettingsSearchMinWidth;
        final searchLeftAtMin = searchRight - kSettingsSearchMinWidth;
        shift = math.max(0.0, centeredPagesRight - searchLeftAtMin);
      }
      final shiftChanged = (_pagesShiftLeft - shift).abs() > 0.5;
      final searchChanged = (target - _searchWidth).abs() > 0.5;
      if (shiftChanged || searchChanged) {
        setState(() {
          _pagesShiftLeft = shift;
          _searchWidth = target;
        });
      }
    });
  }

  void _scheduleFitCheck({
    required _FitKey fitKey,
    required double width,
    required double leadingInset,
    required double trailingInset,
    required double gap,
    required int step,
    required bool beatFxVisible,
    required bool libraryVisible,
    required bool hideBeatFx,
    required bool hideLibrary,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (_lastFitKey != fitKey) {
        _lastFitKey = fitKey;
        if (_fitStep != 0 || _forceHideBeatFx || _forceHideLibrary) {
          setState(() {
            _fitStep = 0;
            _forceHideBeatFx = false;
            _forceHideLibrary = false;
          });
          return;
        }
      }
      final pagesBox =
          _pagesKey.currentContext?.findRenderObject() as RenderBox?;
      final leftBox =
          _leftGroupKey.currentContext?.findRenderObject() as RenderBox?;
      final rightBox =
          _rightGroupKey.currentContext?.findRenderObject() as RenderBox?;
      if (pagesBox == null || leftBox == null || rightBox == null) {
        return;
      }
      final pagesWidth = pagesBox.size.width;
      final pagesLeft = (width - pagesWidth) / 2;
      final pagesRight = (width + pagesWidth) / 2;
      final leftEnd = leadingInset + leftBox.size.width;
      final rightStart = width - trailingInset - rightBox.size.width;
      final overlap =
          leftEnd > pagesLeft - gap || rightStart < pagesRight + gap;
      if (!overlap) {
        return;
      }
      if (step < 4) {
        setState(() => _fitStep = step + 1);
      } else if (beatFxVisible && !hideBeatFx) {
        setState(() => _forceHideBeatFx = true);
      } else if (libraryVisible && !hideLibrary) {
        setState(() => _forceHideLibrary = true);
      }
    });
  }

  Widget _buildPanelOverlay(BuildContext overlayContext) {
    return Consumer(
      builder: (overlayContext, ref, _) {
        final current = ref.watch(headerPanelProvider);
        if (current == HeaderPanel.none) {
          return const SizedBox.shrink();
        }
        final box = context.findRenderObject() as RenderBox?;
        final origin = box != null && box.hasSize
            ? box.localToGlobal(Offset.zero)
            : Offset.zero;
        final windowWidth = box != null && box.hasSize
            ? box.size.width
            : MediaQuery.sizeOf(overlayContext).width;
        final panelWidth = headerPanelWidthFor(windowWidth);
        final minLeft = origin.dx + kHeaderPanelEdgeMargin;
        final maxLeft = math.max(
          minLeft,
          origin.dx + windowWidth - kHeaderPanelEdgeMargin - panelWidth,
        );
        final anchorLeft =
            origin.dx +
            (usesMacOSTitleBarLayout ? kMacOSWindowControlsInset : 0.0) +
            kHeaderPanelEdgeMargin;
        final left = current == HeaderPanel.levels
            ? anchorLeft.clamp(minLeft, maxLeft)
            : maxLeft;
        final screenHeight = MediaQuery.sizeOf(overlayContext).height;
        final top = origin.dy + kAppHeaderHeight + kHeaderPanelTopGap;
        final maxHeight = math.max<double>(
          0,
          screenHeight - top - kHeaderPanelEdgeMargin,
        );
        final groupId = current == HeaderPanel.levels
            ? _levelsGroup
            : _beatFxGroup;
        final activePanel = current == HeaderPanel.levels
            ? LevelsPanel(focusNode: _levelsPanelFocus)
            : BeatFxPanel(focusNode: _beatFxPanelFocus);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: top,
              left: left,
              width: panelWidth,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: TapRegion(
                  groupId: groupId,
                  onTapOutside: (event) {
                    final triggerKey = current == HeaderPanel.levels
                        ? _levelsTriggerKey
                        : _fxSettingsTriggerKey;
                    final triggerBox =
                        triggerKey.currentContext?.findRenderObject()
                            as RenderBox?;
                    if (triggerBox != null && triggerBox.hasSize) {
                      final rect =
                          triggerBox.localToGlobal(Offset.zero) &
                          triggerBox.size;
                      if (rect.contains(event.position)) {
                        return;
                      }
                    }
                    _dismissOutside(current);
                  },
                  child: activePanel,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  bool _pointerOverControl(Offset globalPosition) {
    for (final key in [_pagesKey, _leftGroupKey, _rightGroupKey, _backKey]) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) {
        continue;
      }
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(globalPosition)) {
        return true;
      }
    }
    return false;
  }
}

/// Arms or disarms the shared Beat FX unit from the top bar.
Future<void> runHeaderFxArm(
  BuildContext context,
  WidgetRef ref,
  bool enabled,
) => runMixerCommand(
  context,
  () => setFxUnitSlotEnabled(ref, kBeatFxSlot, enabled),
);
