import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Search field sizes in the Settings title bar.
const double kSettingsSearchMinWidth = 140;
const double kSettingsSearchMaxWidth = 220;

/// The Settings title-bar search field.
///
/// Its fill, outline, shortcut hint and clear button follow the design; text
/// and focus live in `settingsSearchProvider` via the shell header.
class SettingsSearchField extends StatelessWidget {
  const new({
    required this.height,
    required this.controller,
    required this.focusNode,
    required this.query,
    required this.focused,
    required this.onChanged,
    required this.onClear,
    required this.onEscape,
    this.width,
    this.showShortcutHint,
    super.key,
  });

  /// Fixed width for the title bar; null fills the available width (narrow
  /// list page).
  final double? width;
  final double height;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String query;
  final bool focused;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onEscape;

  /// Desktop keyboard hint; defaults to [isDesktopWindow].
  final bool? showShortcutHint;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final colors = theme.colors;
    final hasText = query.isNotEmpty;
    final active = hasText || focused;
    final shortcut = isMacOSHost ? '⌘F' : 'Ctrl F';
    final showHint = showShortcutHint ?? isDesktopWindow;
    final trailing = hasText
        ? AppButton.icon(
            variant: .ghost,
            size: .xs,
            semanticsLabel: l10n.settingsSearchClear,
            onPress: onClear,
            child: Icon(LucideIcons.x, size: 14, color: colors.mutedForeground),
          )
        : (showHint
              ? Text(
                  shortcut,
                  maxLines: 1,
                  style: theme.typography.body.xs.copyWith(
                    color: colors.mutedForeground,
                    fontSize: 11,
                  ),
                )
              : null);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onEscape},
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.fieldRaised,
          borderRadius: theme.style.borderRadius.pill,
          border: Border.all(
            color: active ? colors.primary : colors.border,
            width: theme.style.borderWidth,
          ),
        ),
        child: SizedBox(
          width: width ?? double.infinity,
          height: height,
          child: MixarInput(
            controller: controller,
            focusNode: focusNode,
            hint: l10n.settingsSearchPlaceholder,
            borderless: true,
            height: height,
            horizontalPadding: 10,
            verticalPadding: (height - 24) / 2,
            style: theme.typography.body.sm,
            textInputAction: TextInputAction.search,
            leading: SizedBox(
              height: 24,
              child: Center(
                child: Icon(
                  LucideIcons.search,
                  size: 16,
                  color: colors.mutedForeground,
                ),
              ),
            ),
            trailing: trailing == null
                ? null
                : SizedBox(height: 24, child: Center(child: trailing)),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}
