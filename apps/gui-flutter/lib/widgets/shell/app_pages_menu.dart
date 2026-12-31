import 'dart:async';

import 'package:anchor_ui/anchor_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/shell_tab.dart';
import 'package:gui_flutter/providers/shell/mixar_overlay_controller.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_logo.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The name a page carries in the header and in the pages menu.
String shellPageLabel(ShellTab tab) => switch (tab) {
  ShellTab.mixer => 'Booth',
  ShellTab.settings => 'Settings',
};

/// The shell's title control: the wordmark and the open page's name, opening a
/// dropdown with one row per page.
///
/// It sits at the window's centre, so the pages live in one place instead of a
/// corner hamburger, and it reads as the app's own title rather than as the
/// current page's chrome.
class AppPagesMenu extends StatefulWidget {
  const new({
    required this.appTitle,
    required this.current,
    required this.onSelect,
    this.onBeforeOpen,
    super.key,
  });

  final String appTitle;
  final ShellTab current;
  final Future<void> Function(ShellTab) onSelect;

  /// Called before the menu opens, for chrome that would cover it.
  final VoidCallback? onBeforeOpen;

  @override
  State<AppPagesMenu> createState() => _AppPagesMenuState();
}

class _AppPagesMenuState extends State<AppPagesMenu> {
  /// Owned here so the system Back button can close the menu: an anchored
  /// overlay is not a route, and returning from the app would be wrong with a
  /// menu on screen.
  final _menu = MixarOverlayController();
  var _open = false;

  @override
  void initState() {
    super.initState();
    _menu.addListener(_syncOpen);
  }

  void _syncOpen() {
    if (_open != _menu.isShowing) {
      setState(() => _open = _menu.isShowing);
    }
  }

  @override
  void dispose() {
    _menu.removeListener(_syncOpen);
    _menu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return PopScope(
      // While the menu is up, Back closes the menu instead of leaving the app.
      canPop: !_open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _menu.hide();
        }
      },
      child: MixarMenuAnchor(
        controller: _menu,
        // A shell menu, not a page-local one: it drops under the wordmark on
        // every host, so a phone sees the list in the same place the desktop
        // does instead of in a separate dialog.
        style: SelectStyleSetting.desktop,
        placement: Placement.bottom,
        // Wide enough for the longest page name beside its icon and accent
        // rule.
        minWidth: 200,
        menuBuilder: (context, controller) => _PagesMenuBody(
          current: widget.current,
          controller: controller,
          onSelect: widget.onSelect,
        ),
        childBuilder: (context, controller) {
          final label = shellPageLabel(widget.current);
          return AppButton(
            variant: .ghost,
            size: .sm,
            mainAxisSize: MainAxisSize.min,
            // Titlebar chrome stays square; the pill is for page-level buttons.
            borderRadius: theme.style.borderRadius.md,
            semanticsLabel: 'Pages, $label',
            onPress: () {
              if (!controller.isShowing) {
                widget.onBeforeOpen?.call();
              }
              controller.toggle();
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Lift the whole inner row above the button centre by the
                // optical offset, then shift the page-name text alone back
                // down by the same amount to sit on the wordmark's letter
                // body, below its top i-dot.
                Transform.translate(
                  offset: const Offset(0, -kMixarLogoTextOpticalOffset),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: .end,
                    children: [
                      MixarLogo(label: widget.appTitle),
                      const SizedBox(width: 4),
                      Transform.translate(
                        offset: const Offset(0, kMixarLogoTextOpticalOffset),
                        child: Text(
                          label,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      const SizedBox(width: 4),
                      // The control opens a menu: the chevron says so before
                      // a press.
                      Icon(
                        LucideIcons.chevronDown,
                        size: 14,
                        color: theme.colors.mutedForeground,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Rows for every page, one per `MixarMenuItem` so the list reads like every
/// other dropdown in the app; the open page carries the accent label and check.
class _PagesMenuBody extends StatelessWidget {
  const new({
    required this.current,
    required this.controller,
    required this.onSelect,
  });

  final ShellTab current;
  final MixarOverlayController controller;
  final Future<void> Function(ShellTab) onSelect;

  /// Reports the pick, then closes.
  ///
  /// The order matters: the page change can raise its own modal (the settings
  /// unsaved-edits guard), and a menu left floating above it would sit on the
  /// dialog's barrier.
  void _pick(ShellTab tab) {
    controller.hide();
    unawaited(onSelect(tab));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // Escape is the desktop way out of a menu; the outside press is handled by
    // the overlay's backdrop.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): controller.hide,
      },
      child: Focus(
        autofocus: true,
        child: MixarMenuBody(
          groups: [
            MixarMenuGroup(
              children: [
                for (final tab in ShellTab.values) _pageRow(theme, tab),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Same shape as the sort menu's choices: label, accent ink and a trailing
  /// check on the active row.
  Widget _pageRow(MixarThemeData theme, ShellTab tab) {
    final active = tab == current;
    return MixarMenuItem(
      title: Row(
        children: [
          Expanded(
            // One line per row: a wrapped label doubles the row height and
            // breaks the menu's rhythm.
            child: Text(
              shellPageLabel(tab),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? theme.colors.primary : theme.colors.foreground,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (active)
            Icon(LucideIcons.check, size: 14, color: theme.colors.primary),
        ],
      ),
      selected: active,
      onPress: () => _pick(tab),
    );
  }
}
