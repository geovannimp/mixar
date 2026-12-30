import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_language_button.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The language menu body, anchored below the title-bar button.
class OnboardingLanguageMenu extends StatefulWidget {
  const new({
    required this.value,
    required this.link,
    required this.onSelected,
    required this.onClose,
    super.key,
  });

  final UiLanguageSetting value;
  final LayerLink link;
  final ValueChanged<UiLanguageSetting> onSelected;
  final VoidCallback onClose;

  @override
  State<OnboardingLanguageMenu> createState() => _OnboardingLanguageMenuState();
}

class _OnboardingLanguageMenuState extends State<OnboardingLanguageMenu> {
  late final Map<UiLanguageSetting, FocusNode> _nodes = {
    for (final option in UiLanguageSetting.values)
      option: FocusNode(debugLabel: 'onboarding-language-${option.name}'),
  };

  @override
  void initState() {
    super.initState();
    // Open with keyboard focus on the current choice, like the shell menu.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _nodes[widget.value]?.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _move(int delta) {
    const options = UiLanguageSetting.values;
    final currentIndex = options.indexWhere(
      (option) => _nodes[option]?.hasFocus ?? false,
    );
    final next = (currentIndex < 0 ? 0 : currentIndex + delta) % options.length;
    _nodes[options[(next + options.length) % options.length]]?.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        widget.onClose();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformFollower(
      link: widget.link,
      targetAnchor: Alignment.bottomRight,
      followerAnchor: Alignment.topRight,
      offset: const Offset(0, 6),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: MixarMenuPanel(
          key: kOnboardingLanguageMenuKey,
          minWidth: 220,
          child: FocusTraversalGroup(
            child: MixarMenuBody(
              groups: [
                MixarMenuGroup(
                  children: [
                    for (final option in UiLanguageSetting.values)
                      _LanguageOptionRow(
                        key: kOnboardingLanguageOptionKey(option),
                        label: onboardingLanguageLabel(
                          AppLocalizations.of(context)!,
                          option,
                        ),
                        selected: option == widget.value,
                        focusNode: _nodes[option]!,
                        onPress: () => widget.onSelected(option),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One 44-high menu row with the active choice carrying accent ink and a check.
class _LanguageOptionRow extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onPress,
    required this.focusNode,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onPress;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return MTappable(
      onPress: onPress,
      selected: selected,
      focusNode: focusNode,
      semanticsLabel: label,
      builder: (context, state) {
        final focused = state.focused;
        final paint = focused
            ? colors.primaryTint
            : state.hovered || state.pressed
            ? colors.secondary
            : colors.secondary.withValues(alpha: 0);
        return ExcludeSemantics(
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: focused
                  ? Border.all(color: colors.primary, width: 2)
                  : null,
            ),
            child: ColoredBox(
              color: paint,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMixarMenuRowHeight,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          heightFactor: 1,
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.body.sm.copyWith(
                              color: selected
                                  ? colors.primary
                                  : colors.foreground,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                      if (selected)
                        Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Icon(
                            LucideIcons.check,
                            size: 14,
                            color: colors.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
