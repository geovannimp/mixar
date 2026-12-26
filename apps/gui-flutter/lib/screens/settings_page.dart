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
import 'package:gui_flutter/widgets/settings/settings_integrations_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_layout_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_library_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_mixer_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_privacy_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_section_heading.dart';
import 'package:gui_flutter/widgets/settings/settings_session_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar_toggle_button.dart';
import 'package:gui_flutter/widgets/settings/settings_storage_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_ui_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_waveform_panel.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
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

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late SettingsSection _section = widget.initialSection;
  late var _highlightPreviewBus = widget.scrollToPreviewBus;
  final _previewBusCardKey = GlobalKey();
  AppSettings? _draft;
  AppSettings? _baseline;
  var _busy = false;
  var _didSchedulePreviewScroll = false;

  var _previewScrollAttempts = 0;

  final _collapseButtonFocus = FocusNode(debugLabel: 'Settings collapse menu');
  final _expandButtonFocus = FocusNode(debugLabel: 'Settings expand menu');

  /// Content pane scroll: a section change must open on the new section's own
  /// top instead of inheriting the offset of the section the user left.
  final _contentScroll = ScrollController();

  /// Captured on mount: `ref` is unsafe to touch from [dispose].
  SettingsLeaveGuard? _leaveGuard;
  SettingsSearchController? _searchController;

  /// A sidebar pick is being confirmed or saved; further picks wait for it.
  var _selecting = false;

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
    _searchController = ref.read(settingsSearchProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        leaveGuard.set(_confirmLeave);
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
    _contentScroll.dispose();
    super.dispose();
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

  Widget _saveAction(BuildContext context, AppSettings draft) {
    final l10n = AppLocalizations.of(context)!;
    return AppButton(
      size: .sm,
      mainAxisSize: .min,
      onPress: _busy ? null : () => _save(draft),
      child: Text(_busy ? l10n.settingsSaving : l10n.settingsSaveChanges),
    );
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
          final dirty = _isDirty(draft, baseline);
          final availableEntryIds = availableSettingsEntryIds(draft);
          final trimmedQuery = searchState.query.trim();
          final results = trimmedQuery.isEmpty
              ? null
              : searchSettings(
                  searchState.query,
                  l10n,
                  availableEntryIds: availableEntryIds,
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
            final side = paneWidth < 640 ? 16.0 : 24.0;
            return SingleChildScrollView(
              key: kSettingsContentScrollKey,
              controller: _contentScroll,
              padding: EdgeInsets.fromLTRB(side, 0, side, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: child,
                ),
              ),
            );
          }

          return LayoutBuilder(
            builder: (pageContext, pageConstraints) {
              final collapsed =
                  menuPreference ??
                  settingsSidebarCollapsedBySize(
                    pageConstraints.maxWidth,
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

              final Widget content;
              if (results == null) {
                content = contentColumn(
                  paneWidth: pageConstraints.maxWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: kSettingsHeadingTopInset),
                      SettingsSectionHeading(
                        title: _section.label(l10n),
                        description: _section.description(l10n),
                        action: dirty ? _saveAction(context, draft) : null,
                      ),
                      const SizedBox(height: 24),
                      buildPanel(_section),
                    ],
                  ),
                );
              } else if (results.isEmpty) {
                content = contentColumn(
                  paneWidth: pageConstraints.maxWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: kSettingsHeadingTopInset),
                      SettingsSectionHeading(
                        title: l10n.settingsSearchNoResults,
                        action: dirty ? _saveAction(context, draft) : null,
                      ),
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
              } else {
                content = contentColumn(
                  paneWidth: pageConstraints.maxWidth,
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
                        action: dirty ? _saveAction(context, draft) : null,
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
                            visibleEntryIds:
                                results.sections[i].visibleEntryIds,
                          ),
                          query: results.query,
                        ),
                      ],
                    ],
                  ),
                );
              }

              return Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsSidebar(
                        active: _section,
                        query: searchState.query,
                        availableEntryIds: availableEntryIds,
                        onSelect: _selectSection,
                        collapsed: collapsed,
                        onToggle: toggleMenu,
                        expandFocusNode: _expandButtonFocus,
                      ),
                      Expanded(child: content),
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
    final searching = ref.read(settingsSearchProvider).query.trim().isNotEmpty;
    if (searching) {
      final changing = section != _section;
      ref.read(settingsSearchProvider.notifier).clear();
      setState(() {
        if (changing) {
          // One-shot deep-link glow.
          _highlightPreviewBus = false;
        }
        _section = section;
      });
      _resetContentScroll();
      return;
    }
    final changing = section != _section;
    _selecting = true;
    try {
      if (changing && !await _confirmSectionExit()) {
        return;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        if (changing) {
          // One-shot deep-link glow.
          _highlightPreviewBus = false;
        }
        _section = section;
      });
      if (changing) {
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
