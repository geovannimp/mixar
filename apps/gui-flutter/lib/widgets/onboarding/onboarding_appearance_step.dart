import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/settings/settings_labels.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart' show HintTrigger;
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Step 2: theme and accent, chosen on live previews.
///
/// Every tap repaints the whole window: `Application` reads the draft, so the
/// preview is the real app, not a mock. Wide windows show the three theme
/// cards side by side, narrow windows stack them as rows and short windows put
/// the rows next to each other.
class OnboardingAppearanceStep extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  static const _accentOptions = <AccentPaletteSetting>[
    AccentPaletteSetting.teal,
    AccentPaletteSetting.blue,
    AccentPaletteSetting.violet,
    AccentPaletteSetting.orange,
    AccentPaletteSetting.pink,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final layout = context.onboardingLayout;
    final accentPalette = accentPaletteFromSettings(draft.accentPalette);

    final themeOptions = <(ThemeSetting, String, String, IconData)>[
      (
        ThemeSetting.system,
        l10n.onboardingThemeSystem,
        l10n.onboardingThemeSystemSubtitle,
        LucideIcons.monitor,
      ),
      (
        ThemeSetting.light,
        l10n.onboardingThemeLight,
        l10n.onboardingThemeLightSubtitle,
        LucideIcons.sun,
      ),
      (
        ThemeSetting.dark,
        l10n.onboardingThemeDark,
        l10n.onboardingThemeDarkSubtitle,
        LucideIcons.moon,
      ),
    ];

    final tiles = <Widget>[
      for (final option in themeOptions)
        OnboardingChoiceTile(
          title: option.$2,
          subtitle: option.$3,
          leadingIcon: option.$4,
          selected: draft.theme == option.$1,
          preview: OnboardingAppPicture(
            accentPalette: accentPalette,
            brightness: option.$1 == ThemeSetting.light
                ? Brightness.light
                : Brightness.dark,
            systemSplit: option.$1 == ThemeSetting.system,
          ),
          onPress: () => onChanged(copyAppSettings(draft, theme: option.$1)),
        ),
    ];

    final choices = switch (layout) {
      OnboardingLayoutMode.wide => Wrap(
        alignment: WrapAlignment.center,
        spacing: 24,
        runSpacing: 24,
        children: tiles,
      ),
      OnboardingLayoutMode.narrow => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: tiles,
      ),
      OnboardingLayoutMode.short => Row(
        spacing: 12,
        children: [for (final tile in tiles) Expanded(child: tile)],
      ),
    };

    final label = Text(
      l10n.settingsUiAccentColor,
      style: context.theme.typography.body.sm.copyWith(
        color: context.theme.colors.mutedForeground,
        fontWeight: FontWeight.w600,
      ),
    );
    final dots = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        for (final palette in _accentOptions)
          _AccentTarget(
            palette: palette,
            label: accentPaletteLabel(l10n, palette),
            selected: draft.accentPalette == palette,
            onPress: () =>
                onChanged(copyAppSettings(draft, accentPalette: palette)),
          ),
      ],
    );
    final accent = layout == OnboardingLayoutMode.short
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 24,
            children: [label, dots],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            spacing: layout == OnboardingLayoutMode.wide ? 24 : 12,
            children: [label, dots],
          );

    final gap = switch (layout) {
      OnboardingLayoutMode.wide => 40.0,
      OnboardingLayoutMode.narrow => 28.0,
      OnboardingLayoutMode.short => 16.0,
    };

    return OnboardingBody(
      title: l10n.onboardingAppearanceTitle,
      description: l10n.onboardingAppearanceBody,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: gap,
        children: [choices, accent],
      ),
    );
  }
}

class _AccentTarget extends StatelessWidget {
  const new({
    required this.palette,
    required this.label,
    required this.selected,
    required this.onPress,
  });

  final AccentPaletteSetting palette;
  final String label;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = accentPaletteFromSettings(palette).scale.s500;
    return SizedBox(
      width: 44,
      height: 44,
      child: AppTooltip(
        tip: label,
        excludeFromSemantics: true,
        triggers: const {HintTrigger.hover, HintTrigger.focus},
        child: MTappable(
          onPress: onPress,
          selected: selected,
          semanticsLabel: label,
          builder: (context, state) {
            final ringColor = selected
                ? theme.colors.foreground
                : state.focused
                ? theme.colors.primary
                : null;
            return DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state.hovered || state.pressed
                    ? theme.hoverWash
                    : theme.hoverWash.withValues(alpha: 0),
                border: ringColor == null
                    ? null
                    : Border.all(color: ringColor, width: 2),
              ),
              child: Center(
                child: SizedBox.square(
                  dimension: 34,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
