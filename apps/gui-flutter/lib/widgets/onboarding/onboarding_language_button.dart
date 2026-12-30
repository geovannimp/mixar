import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_layout.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Keys the widget tests drive the title-bar language control with.
const ValueKey<String> kOnboardingLanguageButtonKey = ValueKey(
  'onboarding-language-button',
);
const ValueKey<String> kOnboardingLanguageMenuKey = ValueKey(
  'onboarding-language-menu',
);

ValueKey<String> kOnboardingLanguageOptionKey(UiLanguageSetting value) =>
    ValueKey('onboarding-language-${value.name}');

/// Label used by both the title-bar button and the language menu.
String onboardingLanguageLabel(
  AppLocalizations l10n,
  UiLanguageSetting value,
) => switch (value) {
  UiLanguageSetting.system => l10n.onboardingLanguageSystem,
  UiLanguageSetting.en => l10n.settingsLanguageEn,
  UiLanguageSetting.ptBr => l10n.settingsLanguagePtBr,
};

/// Title-bar language control: a tinted pill that shows the current language
/// and opens the language menu below it.
class OnboardingLanguageButton extends StatelessWidget {
  const new({
    required this.value,
    required this.link,
    required this.onPressed,
    this.focusNode,
    super.key,
  });

  final UiLanguageSetting value;
  final LayerLink link;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final l10n = AppLocalizations.of(context)!;
    final compact =
        OnboardingLayoutScope.of(context) != OnboardingLayoutMode.wide;
    final current = onboardingLanguageLabel(l10n, value);

    return CompositedTransformTarget(
      link: link,
      child: MTappable(
        key: kOnboardingLanguageButtonKey,
        onPress: onPressed,
        focusNode: focusNode,
        semanticsLabel: '${l10n.onboardingLanguage}, $current',
        builder: (context, state) {
          final focused = state.focused && !state.disabled;
          final fill = state.hovered || state.pressed
              ? Color.alphaBlend(theme.hoverWash, colors.primaryTint)
              : colors.primaryTint;
          return ExcludeSemantics(
            child: SizedBox(
              height: theme.style.sizes.md,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: theme.style.borderRadius.pill,
                  border: Border.all(
                    color: colors.primary,
                    width: focused ? 2 : theme.style.borderWidth,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Icon(
                        LucideIcons.languages,
                        size: 16,
                        color: colors.primary,
                      ),
                      if (!compact)
                        Text(
                          l10n.onboardingLanguage,
                          style: theme.typography.body.sm.copyWith(
                            color: colors.mutedForeground,
                            height: 1.4,
                          ),
                        ),
                      Flexible(
                        child: Text(
                          current,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.sm.copyWith(
                            color: colors.foreground,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronDown,
                        size: 16,
                        color: colors.foreground,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
