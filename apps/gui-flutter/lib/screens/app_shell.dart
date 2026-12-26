import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/analytics/analytics_providers.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/models/shell_tab.dart';
import 'package:gui_flutter/providers/library/drawer_providers.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/providers/mixer/deck_load.dart';
import 'package:gui_flutter/providers/settings/settings_leave_guard.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/bus_providers.dart';
import 'package:gui_flutter/providers/shell/header_panel_provider.dart';
import 'package:gui_flutter/screens/mixer_page.dart';
import 'package:gui_flutter/screens/settings_page.dart';
import 'package:gui_flutter/widgets/library/history_restore_bridge.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/app_notice_bridge.dart';
import 'package:gui_flutter/widgets/shell/controller_offer_bridge.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Top-level shell: header + Mixer / Settings body.
class AppShell extends ConsumerStatefulWidget {
  const new({required this.appTitle, super.key});

  final String appTitle;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  ShellTab _tab = ShellTab.mixer;
  SettingsDeepLink? _settingsDeepLink;
  var _settingsDeepLinkEpoch = 0;

  /// Leaving the mixer puts the library drawer away. It is a mixer surface that
  /// lives in a route above the whole shell, so otherwise it would sit on top
  /// of the settings page.
  void _closeLibraryDrawer() {
    ref.read(headerPanelProvider.notifier).close();
    ref.read(libraryDrawerOpenProvider.notifier).set(false);
  }

  /// True while a page change is waiting on the Settings leave guard.
  ///
  /// The header stays clickable over that guard's dialog, so without this a
  /// second press stacks a second confirmation on the first.
  var _switchingPage = false;

  /// Switches pages from the header's menu.
  ///
  /// Leaving Settings asks the page first: its draft, and the save that can
  /// apply it, live there — the menu cannot see either.
  Future<void> _selectPage(ShellTab tab) async {
    if (_switchingPage || tab == _tab) {
      return;
    }
    _switchingPage = true;
    try {
      if (_tab == ShellTab.settings) {
        final guard = ref.read(settingsLeaveGuardProvider);
        if (guard != null && !await guard()) {
          return;
        }
        if (!mounted) {
          return;
        }
        ref.read(settingsSearchProvider.notifier).clear();
      }
      if (tab != ShellTab.mixer) {
        _closeLibraryDrawer();
      }
      ref.read(headerPanelProvider.notifier).close();
      setState(() {
        _tab = tab;
        // Manual tab changes never carry a deep link; listen sets it.
        _settingsDeepLink = null;
      });
    } finally {
      _switchingPage = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(busEventsBootstrapProvider);
    ref.watch(analyticsBootstrapProvider);
    ref.watch(focusedDeckLoadBootstrapProvider);
    ref.watch(historySettingsBootstrapProvider);
    ref.watch(librarySettingsBootstrapProvider);
    ref.listen<bool>(libraryDrawerOpenProvider, (_, open) {
      if (open) {
        ref.read(headerPanelProvider.notifier).close();
      }
    });
    ref.listen<SettingsDeepLink?>(pendingSettingsDeepLinkProvider, (
      prev,
      next,
    ) {
      if (next == null) {
        return;
      }
      _closeLibraryDrawer();
      ref.read(settingsSearchProvider.notifier).clear();
      setState(() {
        _tab = ShellTab.settings;
        _settingsDeepLink = next;
        _settingsDeepLinkEpoch++;
      });
      // Sync clear: [next] is already copied into `_settingsDeepLink`. Avoids a
      // post-frame clear racing dispose and leaving a stale pending link.
      ref.read(pendingSettingsDeepLinkProvider.notifier).clear();
    });
    // Opaque fill: native window is transparent for rounded desktop chrome.
    return ColoredBox(
      color: context.theme.colors.background,
      child: Column(
        children: [
          AppHeader(
            appTitle: widget.appTitle,
            tab: _tab,
            onTabChanged: _selectPage,
          ),
          const AppNoticeBridge(),
          const ControllerOfferBridge(),
          const HistoryRestoreBridge(),
          Expanded(
            child: switch (_tab) {
              ShellTab.mixer => const MixerPage(),
              // Epoch key remounts SettingsPage for each deep link so scroll /
              // glow apply even when Settings is already open.
              ShellTab.settings => SettingsPage(
                key: ValueKey(_settingsDeepLinkEpoch),
                initialSection:
                    _settingsDeepLink?.section ?? SettingsSection.ui,
                scrollToPreviewBus:
                    _settingsDeepLink?.scrollToPreviewBus ?? false,
                openInitialSectionOnNarrow: _settingsDeepLink != null,
                onBackToBooth: () => _selectPage(ShellTab.mixer),
              ),
            },
          ),
        ],
      ),
    );
  }
}
