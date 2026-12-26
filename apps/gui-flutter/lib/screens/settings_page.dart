import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/utils/settings_availability.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_leave_guard.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_analysis_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_audio_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_controllers_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_curves_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_deck_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_insets.dart';
import 'package:gui_flutter/widgets/settings/settings_integrations_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_layout_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_mixer_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_narrow_menu.dart';
import 'package:gui_flutter/widgets/settings/settings_privacy_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_search_field.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_section_heading.dart';
import 'package:gui_flutter/widgets/settings/settings_session_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar_toggle_button.dart';
import 'package:gui_flutter/widgets/settings/settings_storage_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_unsaved_changes_bar.dart';
import 'package:gui_flutter/widgets/settings/settings_waveform_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Scroll view holding the active section's panel or search results.
///
/// The sidebar scrolls on its own, so tests that measure or drive the page
/// content target this key instead of the first `SingleChildScrollView`.
const kSettingsContentScrollKey = ValueKey('settings-content-scroll');

class SettingsPage extends ConsumerStatefulWidget {
  const new({
    this.initialSection = SettingsSection.ui,
    this.scrollToPreviewBus = false,
    this.openInitialSectionOnNarrow = false,
    this.onBackToBooth,
    super.key,
  }) : assert(
         !scrollToPreviewBus || initialSection == SettingsSection.audio,
         'scrollToPreviewBus requires initialSection.audio',
       );

  final SettingsSection initialSection;

  /// Scroll + glow the Preview bus card. Requires [initialSection] audio.
  ///
  /// Remount the page (e.g. new [Key]) to apply a changed
  /// [initialSection]/[scrollToPreviewBus]; State does not sync them in
  /// [State.didUpdateWidget].
  final bool scrollToPreviewBus;

  /// Under 640 the page starts on the list unless a deep link opens a section.
  final bool openInitialSectionOnNarrow;

  /// Shell callback for the narrow list page's Booth back action.
  final Future<void> Function()? onBackToBooth;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late SettingsSection _section = widget.initialSection;
  late var _highlightPreviewBus = widget.scrollToPreviewBus;
  late var _narrowSectionOpen = widget.openInitialSectionOnNarrow;
  final _previewBusCardKey = GlobalKey();
  final _unsavedBarKey = GlobalKey();
  AppSettings? _draft;
  AppSettings? _baseline;
  var _unsavedBarHeight = 0.0;
  var _busy = false;
  var _didSchedulePreviewScroll = false;

  var _previewScrollAttempts = 0;

  /// Memoized catalog search for the current query, locale and panel
  /// availability, so rebuilds and count rendering do not rerun matching.
  String? _searchCacheQuery;
  Locale? _searchCacheLocale;
  Set<String>? _searchCacheAvailableEntryIds;
  SettingsSearchResults? _searchCacheResults;

  final _collapseButtonFocus = FocusNode(debugLabel: 'Settings collapse menu');
  final _expandButtonFocus = FocusNode(debugLabel: 'Settings expand menu');
  final _narrowSearchController = TextEditingController();
  final _narrowSearchFocus = FocusNode(debugLabel: 'Settings narrow search');

  /// Content pane scroll: a section change must open on the new section's own
  /// top instead of inheriting the offset of the section the user left.
  final _contentScroll = ScrollController();

  /// Captured on mount: `ref` is unsafe to touch from [dispose].
  SettingsLeaveGuard? _leaveGuard;
  SettingsNarrowNavigation? _narrowNavigation;
  SettingsSearchController? _searchController;

  late final Future<void> Function() _narrowBackHandler = _narrowBack;

  /// A sidebar pick is being confirmed or saved; further picks wait for it.
  var _selecting = false;

  /// Last narrow-section state reported to the shell title bar.
  var _reportedNarrowSectionOpen = false;

  /// Width of the current page layout, used by sidebar/list picks to know
  /// whether they open the narrow section page.
  var _lastPageWidth = double.infinity;

  bool _isDirty(AppSettings draft, AppSettings baseline) =>
      appSettingsDirty(draft, baseline);

  /// Adopt settings saved outside this page, such as the controller audio
  /// prompt switching the output buses.
  ///
  /// A clean draft is replaced outright. A dirty draft keeps its edits, but the
  /// audio-routing fields the user did not touch follow the new saved value, so
  /// the Audio panel never shows a device Mixar is no longer using.
  void _adoptSavedSettings(AppSettings saved) {
    final draft = _draft;
    final baseline = _baseline;
    if (draft == null || baseline == null) {
      setState(() {
        _draft = saved;
        _baseline = saved;
      });
      return;
    }
    if (saved == baseline) {
      return;
    }
    setState(() {
      if (draft == baseline) {
        _draft = saved;
      } else {
        _draft = copyAppSettings(
          draft,
          masterBus: draft.masterBus == baseline.masterBus
              ? saved.masterBus
              : draft.masterBus,
          previewEnabled: draft.previewEnabled == baseline.previewEnabled
              ? saved.previewEnabled
              : draft.previewEnabled,
          previewBus: draft.previewBus == baseline.previewBus
              ? saved.previewBus
              : draft.previewBus,
          controllerAudioOverride:
              draft.controllerAudioOverride == baseline.controllerAudioOverride
              ? saved.controllerAudioOverride
              : draft.controllerAudioOverride,
          trustedControllerDeviceIds:
              listEquals(
                draft.trustedControllerDeviceIds,
                baseline.trustedControllerDeviceIds,
              )
              ? saved.trustedControllerDeviceIds
              : draft.trustedControllerDeviceIds,
        );
      }
      _baseline = saved;
    });
  }

  @override
  void initState() {
    super.initState();
    // Registering the guard writes a provider, which the widget tree forbids
    // while it builds; the first frame is the earliest slot for it.
    final leaveGuard = ref.read(settingsLeaveGuardProvider.notifier);
    _leaveGuard = leaveGuard;
    final narrowNavigation = ref.read(settingsNarrowNavProvider.notifier);
    _narrowNavigation = narrowNavigation;
    _searchController = ref.read(settingsSearchProvider.notifier);
    _narrowSearchController.text = ref.read(settingsSearchProvider).query;
    _narrowSearchFocus.addListener(_onNarrowSearchFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        leaveGuard.set(_confirmLeave);
        narrowNavigation.setBackHandler(_narrowBackHandler);
      }
    });
    if (widget.scrollToPreviewBus) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryPreviewScroll());
    }
  }

  @override
  void dispose() {
    // Deregistering writes a provider, which the tree forbids mid-teardown:
    // defer it, and let `clearIf` drop it as a no-op if the container is gone.
    final leaveGuard = _leaveGuard;
    final guard = _confirmLeave;
    if (leaveGuard != null) {
      Future.microtask(() => leaveGuard.clearIf(guard));
    }
    final narrowNavigation = _narrowNavigation;
    final backHandler = _narrowBackHandler;
    if (narrowNavigation != null) {
      Future.microtask(() {
        try {
          narrowNavigation.clearBackHandlerIf(backHandler);
        } on Object {
          // The provider container went away with the page.
        }
      });
    }
    final searchController = _searchController;
    if (searchController != null) {
      Future.microtask(() {
        try {
          searchController.clear();
        } on Object {
          // The provider container went away with the page.
        }
      });
    }
    _collapseButtonFocus.dispose();
    _expandButtonFocus.dispose();
    _narrowSearchFocus.removeListener(_onNarrowSearchFocusChanged);
    _narrowSearchFocus.dispose();
    _narrowSearchController.dispose();
    _contentScroll.dispose();
    super.dispose();
  }

  void _onNarrowSearchFocusChanged() {
    if (!mounted) {
      return;
    }
    final focused = _narrowSearchFocus.hasFocus;
    if (ref.read(settingsSearchProvider).focused != focused) {
      ref.read(settingsSearchProvider.notifier).setFocused(focused);
    }
  }

  void _handleNarrowSearchEscape() {
    if (_narrowSearchController.text.isNotEmpty) {
      _narrowSearchController.clear();
      ref.read(settingsSearchProvider.notifier).clearQuery();
      return;
    }
    _narrowSearchFocus.unfocus();
  }

  /// Memoized [searchSettings] for [query] against [availableEntryIds] and
  /// [locale]; null when the trimmed query is empty.
  SettingsSearchResults? _searchResultsFor({
    required String query,
    required Set<String> availableEntryIds,
    required AppLocalizations l10n,
    required Locale locale,
  }) {
    if (query.trim().isEmpty) {
      return null;
    }
    final cachedResults = _searchCacheResults;
    final cachedEntryIds = _searchCacheAvailableEntryIds;
    if (cachedResults != null &&
        _searchCacheQuery == query &&
        _searchCacheLocale == locale &&
        cachedEntryIds != null &&
        setEquals(cachedEntryIds, availableEntryIds)) {
      return cachedResults;
    }
    final results = searchSettings(
      query,
      l10n,
      availableEntryIds: availableEntryIds,
    );
    _searchCacheQuery = query;
    _searchCacheLocale = locale;
    _searchCacheAvailableEntryIds = Set.unmodifiable(availableEntryIds);
    _searchCacheResults = results;
    return results;
  }

  /// Applies a sidebar/narrow-list pick and opens the narrow section page.
  void _applySectionSelection(
    SettingsSection section, {
    required bool changing,
    required bool narrow,
  }) {
    setState(() {
      if (changing) {
        // One-shot deep-link glow.
        _highlightPreviewBus = false;
      }
      _section = section;
      if (narrow) {
        _narrowSectionOpen = true;
      }
    });
  }

  /// Opens the current section at its own top.
  ///
  /// Sections and search results share one scroll view, so without this the
  /// next view would start wherever the previous one was left. Called right
  /// after the content swap: the offset belongs to the old content, and zero
  /// is valid in both.
  void _resetContentScroll() {
    if (!_contentScroll.hasClients) {
      return;
    }
    final position = _contentScroll.position;
    if (position.pixels != position.minScrollExtent) {
      position.jumpTo(position.minScrollExtent);
    }
  }

  /// Post-frame poll until the Preview bus card is mounted (settings may still
  /// be loading on the first frame). Not called from [build].
  void _tryPreviewScroll() {
    if (!mounted ||
        _didSchedulePreviewScroll ||
        !widget.scrollToPreviewBus ||
        _section != SettingsSection.audio) {
      return;
    }
    final ctx = _previewBusCardKey.currentContext;
    if (ctx == null) {
      if (_previewScrollAttempts++ < 30) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _tryPreviewScroll(),
        );
      }
      return;
    }
    _didSchedulePreviewScroll = true;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.1,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _discardDraft() {
    if (_busy) {
      return;
    }
    final baseline = _baseline;
    if (baseline == null) {
      return;
    }
    setState(() => _draft = baseline);
  }

  /// Measures the floating bar after layout so the content reserve follows its
  /// real height (the stacked 1.3-scale bar is taller than the default 100).
  void _scheduleUnsavedBarMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final render = _unsavedBarKey.currentContext?.findRenderObject();
      if (render is! RenderBox || !render.hasSize) {
        return;
      }
      final height = render.size.height;
      if (height > 0 && (height - _unsavedBarHeight).abs() > 0.5) {
        setState(() => _unsavedBarHeight = height);
      }
    });
  }

  void _reportNarrowSectionOpen(bool open) {
    if (_reportedNarrowSectionOpen == open) {
      return;
    }
    _reportedNarrowSectionOpen = open;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ref.read(settingsNarrowNavProvider.notifier).setSectionOpen(open);
    });
  }

  /// Narrow title-bar back / system back: section asks its unsaved guard and
  /// returns to the list; the list leaves for the booth.
  Future<void> _narrowBack() async {
    if (_narrowSectionOpen) {
      await _leaveSectionToList();
      return;
    }
    await widget.onBackToBooth?.call();
  }

  Future<void> _leaveSectionToList() async {
    if (_selecting) {
      return;
    }
    _selecting = true;
    try {
      if (!await _confirmSectionExit()) {
        return;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _narrowSectionOpen = false;
        _highlightPreviewBus = false;
      });
      _resetContentScroll();
    } finally {
      _selecting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final settingsAsync = ref.watch(appSettingsProvider);
    final benchmark = ref.watch(realtimeStemsBenchmarkProvider);
    final menuPreference = ref.watch(settingsMenuCollapsedProvider);
    final searchState = ref.watch(settingsSearchProvider);
    ref.listen(appSettingsProvider, (previous, next) {
      final saved = next.asData?.value;
      if (saved != null) {
        _adoptSavedSettings(saved);
      }
    });
    ref.listen(settingsSearchProvider, (previous, next) {
      if (_narrowSearchController.text != next.query) {
        _narrowSearchController.value = TextEditingValue(
          text: next.query,
          selection: TextSelection.collapsed(offset: next.query.length),
        );
      }
      if ((previous?.query ?? '') != next.query) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _resetContentScroll();
          }
        });
      }
    });

    return ColoredBox(
      color: theme.colors.background,
      child: settingsAsync.when(
        loading: () => Center(
          child: Text(
            l10n.settingsLoading,
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
        ),
        error: (e, _) => Center(
          child: Text(
            '$e',
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.destructive,
            ),
          ),
        ),
        data: (settings) {
          _baseline ??= settings;
          _draft ??= settings;
          final draft = _draft!;
          final baseline = _baseline!;
          final changedCount = appSettingsChangedCount(draft, baseline);
          final dirty = changedCount > 0;
          final restartsEngine =
              dirty && appSettingsSaveRestartsEngine(draft, baseline);
          if (!dirty) {
            _unsavedBarHeight = 0;
          } else {
            _scheduleUnsavedBarMeasure();
          }
          final barContentBottom = !dirty
              ? 24.0
              : math.max(
                  24.0 + kSettingsUnsavedBarContentInset,
                  _unsavedBarHeight +
                      kSettingsUnsavedBarBottomInset +
                      kSettingsUnsavedBarContentGap,
                );
          final availableEntryIds = availableSettingsEntryIds(draft);
          final results = _searchResultsFor(
            query: searchState.query,
            availableEntryIds: availableEntryIds,
            l10n: l10n,
            locale: Localizations.localeOf(context),
          );

          Widget buildPanel(
            SettingsSection section, {
            SettingsSearchFilter? filter,
            String query = '',
          }) => SettingsSearchScope(
            query: query,
            filter: filter,
            embedded: true,
            child: _SettingsSectionPanel(
              section: section,
              draft: draft,
              baseline: baseline,
              highlightPreviewBus: _highlightPreviewBus,
              previewBusCardKey: _previewBusCardKey,
              realtimeStemsCapability: benchmark.capability,
              benchmarkRunning: benchmark.running,
              benchmarkFraction: benchmark.fraction,
              benchmarkError: benchmark.error,
              onRunRealtimeStemsBenchmark: () =>
                  ref.read(realtimeStemsBenchmarkProvider.notifier).run(),
              onChanged: (next) => setState(() => _draft = next),
            ),
          );

          Widget contentColumn({
            required double paneWidth,
            required Widget child,
          }) {
            final side = settingsSideInsetFor(paneWidth);
            final bottom = barContentBottom;
            return SingleChildScrollView(
              key: kSettingsContentScrollKey,
              controller: _contentScroll,
              padding: EdgeInsets.fromLTRB(side, 0, side, bottom),
              child: Center(
                child: ConstrainedBox(
                  constraints: kSettingsContentColumnConstraints,
                  child: child,
                ),
              ),
            );
          }

          Widget buildSectionOrResults({required double paneWidth}) {
            if (results == null) {
              return contentColumn(
                paneWidth: paneWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: kSettingsHeadingTopInset),
                    SettingsSectionHeading(
                      title: _section.label(l10n),
                      description: _section.description(l10n),
                    ),
                    const SizedBox(height: 24),
                    buildPanel(_section),
                  ],
                ),
              );
            }
            if (results.isEmpty) {
              return contentColumn(
                paneWidth: paneWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: kSettingsHeadingTopInset),
                    SettingsSectionHeading(title: l10n.settingsSearchNoResults),
                    const SizedBox(height: 12),
                    Text(
                      l10n.settingsSearchNoResultsFor(results.query),
                      style: theme.typography.body.sm.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              );
            }
            return contentColumn(
              paneWidth: paneWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: kSettingsHeadingTopInset),
                  SettingsSectionHeading(
                    title: l10n.settingsSearchResultsCount(results.count),
                    description: l10n.settingsSearchResultsSummary(
                      results.sections.length,
                      results.query,
                    ),
                  ),
                  const SizedBox(height: 24),
                  for (var i = 0; i < results.sections.length; i++) ...[
                    if (i > 0) const SizedBox(height: 24),
                    SettingsSectionHeading(
                      title: results.sections[i].section.label(l10n),
                      fontSize: 18,
                    ),
                    const SizedBox(height: 12),
                    buildPanel(
                      results.sections[i].section,
                      filter: SettingsSearchFilter(
                        visibleEntryIds: results.sections[i].visibleEntryIds,
                      ),
                      query: results.query,
                    ),
                  ],
                ],
              ),
            );
          }

          Widget buildUnsavedBar() => SettingsUnsavedChangesBar(
            key: _unsavedBarKey,
            visible: dirty,
            count: changedCount,
            restartsEngine: restartsEngine,
            busy: _busy,
            onDiscard: _discardDraft,
            onSave: () => _save(draft),
          );

          Widget narrowListPage({required double pageWidth}) {
            final searching = results != null;
            final Widget body;
            if (searching) {
              body = buildSectionOrResults(paneWidth: pageWidth);
            } else {
              body = SingleChildScrollView(
                key: kSettingsContentScrollKey,
                controller: _contentScroll,
                padding: EdgeInsets.only(bottom: barContentBottom),
                child: SettingsNarrowMenu(onSelect: _selectSection),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SettingsSearchField(
                    height: 44,
                    controller: _narrowSearchController,
                    focusNode: _narrowSearchFocus,
                    query: searchState.query,
                    focused: searchState.focused,
                    onChanged: (value) => ref
                        .read(settingsSearchProvider.notifier)
                        .setQuery(value),
                    onClear: () {
                      _narrowSearchController.clear();
                      ref.read(settingsSearchProvider.notifier).clearQuery();
                      _narrowSearchFocus.requestFocus();
                    },
                    onEscape: _handleNarrowSearchEscape,
                    showShortcutHint: false,
                  ),
                ),
                Expanded(child: body),
              ],
            );
          }

          return LayoutBuilder(
            builder: (pageContext, pageConstraints) {
              final pageWidth = pageConstraints.maxWidth;
              _lastPageWidth = pageWidth;
              final narrow = pageWidth < kSettingsNarrowBreakpoint;
              if (narrow) {
                _reportNarrowSectionOpen(_narrowSectionOpen);
                final pageContent = _narrowSectionOpen
                    ? buildSectionOrResults(paneWidth: pageWidth)
                    : narrowListPage(pageWidth: pageWidth);
                return PopScope(
                  // Narrow has its own back stack: section -> list -> booth.
                  canPop: false,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) {
                      unawaited(_narrowBack());
                    }
                  },
                  child: Stack(
                    children: [
                      Positioned.fill(child: pageContent),
                      Positioned(
                        left: kSettingsNarrowSideInset,
                        right: kSettingsNarrowSideInset,
                        bottom: kSettingsUnsavedBarBottomInset,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: kSettingsContentColumnConstraints,
                            child: buildUnsavedBar(),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              _reportNarrowSectionOpen(false);
              final collapsed =
                  menuPreference ??
                  settingsSidebarCollapsedBySize(
                    pageWidth,
                    pageConstraints.maxHeight,
                  );
              final reduceMotion =
                  MediaQuery.maybeOf(pageContext)?.disableAnimations ?? false;
              final menuDuration = reduceMotion
                  ? Duration.zero
                  : kSettingsSidebarAnimationDuration;
              void toggleMenu() {
                final nextCollapsed = !collapsed;
                ref
                    .read(settingsMenuCollapsedProvider.notifier)
                    .set(nextCollapsed);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) {
                    return;
                  }
                  final target = nextCollapsed
                      ? _expandButtonFocus
                      : _collapseButtonFocus;
                  if (target.canRequestFocus) {
                    target.requestFocus();
                  }
                });
              }

              final content = buildSectionOrResults(paneWidth: pageWidth);

              return Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsSidebar(
                        active: _section,
                        searchResults: results,
                        onSelect: _selectSection,
                        collapsed: collapsed,
                        onToggle: toggleMenu,
                        expandFocusNode: _expandButtonFocus,
                      ),
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            content,
                            Positioned(
                              left: kSettingsSideInset,
                              right: kSettingsSideInset,
                              bottom: kSettingsUnsavedBarBottomInset,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints:
                                      kSettingsContentColumnConstraints,
                                  child: buildUnsavedBar(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  AnimatedPositioned(
                    duration: menuDuration,
                    curve: Curves.easeOutCubic,
                    left:
                        (collapsed
                            ? kSettingsSidebarCollapsedWidth
                            : kSettingsSidebarWidth) -
                        kSettingsSidebarTogglePressSize / 2,
                    top: 2,
                    width: kSettingsSidebarTogglePressSize,
                    height: kSettingsSidebarTogglePressSize,
                    child: IgnorePointer(
                      ignoring: collapsed,
                      child: collapsed
                          ? const SizedBox.shrink()
                          : SettingsSidebarToggleButton(
                              tooltip: l10n.settingsCollapseMenu,
                              icon: LucideIcons.chevronLeft,
                              focusNode: _collapseButtonFocus,
                              onPress: toggleMenu,
                            ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<bool> _save(AppSettings draft) async {
    if (!mounted || _busy) {
      return false;
    }
    setState(() => _busy = true);
    try {
      final previousDeckCount = _baseline?.numDecks;
      if (previousDeckCount != null && previousDeckCount != draft.numDecks) {
        final l10n = AppLocalizations.of(context)!;
        final confirmed = await showMixarConfirm<bool>(
          context: context,
          title: l10n.settingsLayoutDeckCountRestartTitle,
          body: l10n.settingsLayoutDeckCountRestartBody,
          actions: [
            MixarDialogAction(
              label: l10n.settingsCancel,
              value: false,
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(
              label: l10n.settingsLayoutDeckCountRestartConfirm,
              value: true,
            ),
          ],
        );
        if (!mounted || confirmed != true) {
          return false;
        }
      }
      final result = await saveAppSettings(ref, draft);
      if (!mounted) {
        return false;
      }
      if (result.trustedControllersChanged) {
        ref.invalidate(controllerTransportProvider);
        ref.invalidate(controllerMappingsProvider);
        ref.invalidate(controllerDevicesProvider);
      }
      setState(() {
        _draft = result.saved;
        _baseline = result.saved;
      });
      final l10n = AppLocalizations.of(context)!;
      if (result.applyError != null) {
        showMixarToast(
          context: context,
          title: Text(l10n.settingsSavedNotAppliedToast),
          description: Text(result.applyError!),
          variant: MixarToastVariant.warning,
        );
      } else {
        showMixarToast(
          context: context,
          title: Text(l10n.settingsSavedToast),
          variant: MixarToastVariant.success,
        );
      }
      return result.applyError == null;
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        showMixarToast(
          context: context,
          title: Text(l10n.settingsSaveFailedToast),
          description: Text('$e'),
          variant: MixarToastVariant.destructive,
        );
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// Sidebar pick.
  ///
  /// While results are showing, a pick opens the section and clears the query
  /// without an unsaved prompt: the draft is kept, and the user is only moving
  /// out of search results. In a section, a dirty section still asks first.
  Future<void> _selectSection(SettingsSection section) async {
    if (_selecting) {
      return;
    }
    final narrow = _lastPageWidth < kSettingsNarrowBreakpoint;
    final openingFromNarrowList = narrow && !_narrowSectionOpen;
    final searching = ref.read(settingsSearchProvider).query.trim().isNotEmpty;
    if (searching) {
      final changing = section != _section;
      ref.read(settingsSearchProvider.notifier).clear();
      _applySectionSelection(section, changing: changing, narrow: narrow);
      _resetContentScroll();
      return;
    }
    final changing = section != _section;
    _selecting = true;
    try {
      if (!openingFromNarrowList && changing && !await _confirmSectionExit()) {
        return;
      }
      if (!mounted) {
        return;
      }
      _applySectionSelection(section, changing: changing, narrow: narrow);
      if (changing || openingFromNarrowList) {
        _resetContentScroll();
      }
    } finally {
      _selecting = false;
    }
  }

  /// Whether the open section may be left, saving or discarding first when it
  /// has unsaved edits.
  ///
  /// The section switch offers only Discard and Save: the sidebar is one click
  /// away, so a third button to stay put would only crowd the footer.
  /// Dismissing the dialog (outside press, close button, or Esc) still means
  /// "stay here".
  Future<bool> _confirmSectionExit() => _confirmUnsavedExit(
    AppLocalizations.of(context)!.settingsSectionUnsavedBody,
  );

  /// Asks how to leave something that has unsaved edits.
  ///
  /// A section switch and shell navigation answer the same way; only [body]
  /// differs. Discarding drops the draft, so whichever place is left, the next
  /// one opens clean. Staying is dismissing the dialog, never a footer button.
  Future<bool> _confirmUnsavedExit(String body) async {
    if (_busy) {
      return false;
    }
    final draft = _draft;
    final baseline = _baseline;
    if (draft == null || baseline == null || !_isDirty(draft, baseline)) {
      return true;
    }
    final l10n = AppLocalizations.of(context)!;
    final choice = await showMixarConfirm<_CloseChoice>(
      context: context,
      title: l10n.settingsUnsavedTitle,
      body: body,
      actions: [
        MixarDialogAction(
          label: l10n.settingsDiscard,
          value: _CloseChoice.discard,
          variant: MixarButtonVariant.destructive,
        ),
        MixarDialogAction(label: l10n.settingsSave, value: _CloseChoice.save),
      ],
    );
    if (!mounted) {
      return false;
    }
    switch (choice) {
      case null:
        return false;
      case _CloseChoice.discard:
        setState(() => _draft = _baseline);
        return true;
      case _CloseChoice.save:
        // Re-read the draft: settings saved elsewhere while the dialog was up
        // are already folded into it, and saving the stale copy would undo
        // them.
        final pending = _draft;
        if (pending == null) {
          return false;
        }
        final savedAndApplied = await _save(pending);
        return mounted && savedAndApplied;
    }
  }

  /// Whether the shell may leave this page: true when nothing is unsaved, or
  /// when the user discarded or saved the draft.
  Future<bool> _confirmLeave() async {
    if (!mounted) {
      // The page is gone: nothing left to protect. This is also what a guard
      // registered by an earlier mount answers before the next one lands.
      return true;
    }
    return _confirmUnsavedExit(
      AppLocalizations.of(context)!.settingsUnsavedBody,
    );
  }
}

enum _CloseChoice { save, discard }

class _SettingsSectionPanel extends StatelessWidget {
  const new({
    required this.section,
    required this.draft,
    required this.baseline,
    required this.onChanged,
    required this.previewBusCardKey,
    required this.realtimeStemsCapability,
    required this.benchmarkRunning,
    required this.benchmarkFraction,
    required this.benchmarkError,
    required this.onRunRealtimeStemsBenchmark,
    this.highlightPreviewBus = false,
  });

  final SettingsSection section;
  final AppSettings draft;

  /// Saved settings the app is running with, for fields that must not preview
  /// an unsaved edit.
  final AppSettings baseline;

  final ValueChanged<AppSettings> onChanged;
  final GlobalKey previewBusCardKey;
  final RealtimeStemsCapability? realtimeStemsCapability;
  final bool benchmarkRunning;
  final double? benchmarkFraction;
  final String? benchmarkError;
  final VoidCallback onRunRealtimeStemsBenchmark;
  final bool highlightPreviewBus;

  @override
  Widget build(BuildContext context) {
    return switch (section) {
      SettingsSection.audio => SettingsAudioPanel(
        draft: draft,
        onChanged: onChanged,
        highlightPreviewBus: highlightPreviewBus,
        previewBusCardKey: previewBusCardKey,
      ),
      SettingsSection.mixer => SettingsMixerPanel(
        draft: draft,
        onChanged: onChanged,
        capability: realtimeStemsCapability,
        benchmarkRunning: benchmarkRunning,
        benchmarkFraction: benchmarkFraction,
        benchmarkError: benchmarkError,
        onRunBenchmark: onRunRealtimeStemsBenchmark,
      ),
      SettingsSection.curves => SettingsCurvesPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.waveform => SettingsWaveformPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.deck => SettingsDeckPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.ui => SettingsUiPanel(draft: draft, onChanged: onChanged),
      SettingsSection.layout => SettingsLayoutPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.library => SettingsLibraryPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.analysis => SettingsAnalysisPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.integrations => SettingsIntegrationsPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.storage => const SettingsStoragePanel(),
      SettingsSection.session => SettingsSessionPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.privacy => SettingsPrivacyPanel(
        draft: draft,
        onChanged: onChanged,
      ),
      SettingsSection.controllers => SettingsControllersPanel(
        draft: draft,
        onChanged: onChanged,
      ),
    };
  }
}
