import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_colors.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_sidebar_toggle_button.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const double kSettingsSidebarWidth = 232;
const double kSettingsSidebarCollapsedWidth = 56;
const double kSettingsSidebarCollapseThresholdWidth = 900;
const double kSettingsSidebarCollapseThresholdHeight = 480;
const Duration kSettingsSidebarAnimationDuration = Duration(milliseconds: 200);

/// Whether a Settings page of [width] × [height] starts with its menu
/// collapsed.
bool settingsSidebarCollapsedBySize(double width, double height) =>
    width < kSettingsSidebarCollapseThresholdWidth ||
    height < kSettingsSidebarCollapseThresholdHeight;

/// The settings menu: grouped section navigation that can collapse to icons.
class SettingsSidebar extends StatelessWidget {
  const new({
    required this.active,
    required this.query,
    required this.onSelect,
    required this.collapsed,
    required this.onToggle,
    this.availableEntryIds,
    this.expandFocusNode,
    super.key,
  });

  final SettingsSection active;

  /// Live header search text; empty lists every section.
  final String query;

  /// Catalog entries whose panel currently renders; search counts exclude the
  /// rest so they match the results page.
  final Set<String>? availableEntryIds;

  final ValueChanged<SettingsSection> onSelect;

  /// Whether the menu is currently collapsed to its icon rail.
  final bool collapsed;

  /// Collapses or expands the menu.
  final VoidCallback onToggle;

  /// Focus node for the collapsed rail's expand button, so focus can move
  /// there after the open menu's collapse button is activated.
  final FocusNode? expandFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final groups = _visibleGroups(query, l10n, availableEntryIds);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final duration = reduceMotion
        ? Duration.zero
        : kSettingsSidebarAnimationDuration;
    final targetWidth = collapsed
        ? kSettingsSidebarCollapsedWidth
        : kSettingsSidebarWidth;
    final itemHeight = isDesktopWindow ? 36.0 : 44.0;

    return AnimatedContainer(
      width: targetWidth,
      duration: duration,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: theme.colors.secondary,
        border: Border(right: BorderSide(color: theme.colors.border)),
      ),
      // Keep the target layout at its full width while the frame animates, so
      // labels and pills are cropped instead of reflowing or overflowing.
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: targetWidth,
          maxWidth: targetWidth,
          child: SizedBox(
            width: targetWidth,
            child: collapsed
                ? _CollapsedMenuContent(
                    groups: groups,
                    active: active,
                    onSelect: onSelect,
                    onToggle: onToggle,
                    expandFocusNode: expandFocusNode,
                    itemSize: itemHeight,
                  )
                : _OpenMenuContent(
                    groups: groups,
                    active: active,
                    onSelect: onSelect,
                    itemHeight: itemHeight,
                  ),
          ),
        ),
      ),
    );
  }
}

class _MenuGroup {
  const new({
    required this.group,
    required this.sections,
    this.counts = const {},
  });

  final SettingsSectionGroup group;
  final List<SettingsSection> sections;
  final Map<SettingsSection, int> counts;
}

List<_MenuGroup> _visibleGroups(
  String query,
  AppLocalizations l10n,
  Set<String>? availableEntryIds,
) {
  final trimmed = query.trim();
  final results = trimmed.isEmpty
      ? null
      : searchSettings(trimmed, l10n, availableEntryIds: availableEntryIds);
  final matching = results == null
      ? kSettingsSections.toSet()
      : {for (final result in results.sections) result.section};
  final counts = {
    if (results != null)
      for (final result in results.sections) result.section: result.count,
  };
  final groups = <_MenuGroup>[];
  for (final group in SettingsSectionGroup.values) {
    final sections = [
      for (final section in group.sections)
        if (matching.contains(section)) section,
    ];
    if (sections.isNotEmpty) {
      groups.add(_MenuGroup(group: group, sections: sections, counts: counts));
    }
  }
  return groups;
}

class _OpenMenuContent extends StatelessWidget {
  const new({
    required this.groups,
    required this.active,
    required this.onSelect,
    required this.itemHeight,
  });

  final List<_MenuGroup> groups;
  final SettingsSection active;
  final ValueChanged<SettingsSection> onSelect;
  final double itemHeight;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                l10n.settingsSearchNoResults,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            )
          else
            for (var i = 0; i < groups.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _MenuGroupLabel(label: groups[i].group.label(l10n)),
              const SizedBox(height: 4),
              for (final section in groups[i].sections)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: _OpenMenuRow(
                    section: section,
                    selected: section == active,
                    count: groups[i].counts[section],
                    height: itemHeight,
                    onPress: () => onSelect(section),
                  ),
                ),
            ],
        ],
      ),
    );
  }
}

class _MenuGroupLabel extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox(
      height: 26,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 20, right: 12),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenMenuRow extends StatelessWidget {
  const new({
    required this.section,
    required this.selected,
    required this.height,
    required this.onPress,
    this.count,
  });

  final SettingsSection section;
  final bool selected;
  final double height;
  final VoidCallback onPress;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final label = section.label(AppLocalizations.of(context)!);
    return SizedBox(
      height: height,
      child: MTappable(
        selected: selected,
        semanticsLabel: label,
        onPress: onPress,
        builder: (context, state) {
          final focused = state.focused;
          final fill = _menuRowFill(colors, state, selected: selected);
          return DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: theme.style.borderRadius.pill,
              border: focused
                  ? Border.all(color: colors.primary, width: 2)
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    _iconFor(section),
                    size: 16,
                    color: _menuIconColor(colors, selected: selected),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(
                        color: selected ? colors.primary : colors.foreground,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$count',
                      maxLines: 1,
                      style: theme.typography.body.xs.copyWith(
                        color: colors.mutedForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CollapsedMenuContent extends StatelessWidget {
  const new({
    required this.groups,
    required this.active,
    required this.onSelect,
    required this.onToggle,
    required this.itemSize,
    this.expandFocusNode,
  });

  final List<_MenuGroup> groups;
  final SettingsSection active;
  final ValueChanged<SettingsSection> onSelect;
  final VoidCallback onToggle;
  final double itemSize;
  final FocusNode? expandFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 48,
          child: Center(
            child: SettingsSidebarToggleButton(
              tooltip: l10n.settingsExpandMenu,
              icon: LucideIcons.panelLeftOpen,
              iconSize: 18,
              iconColor: theme.colors.mutedForeground,
              visualSize: 40,
              focusNode: expandFocusNode,
              onPress: onToggle,
            ),
          ),
        ),
        Expanded(
          child: groups.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                  child: Text(
                    l10n.settingsSearchNoResults,
                    maxLines: 4,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < groups.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(height: 6),
                          Center(
                            child: SizedBox(
                              width: 24,
                              height: 1,
                              child: ColoredBox(color: theme.colors.border),
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        for (var j = 0; j < groups[i].sections.length; j++) ...[
                          if (j > 0) const SizedBox(height: 2),
                          Center(
                            child: _CollapsedMenuRow(
                              section: groups[i].sections[j],
                              selected: groups[i].sections[j] == active,
                              size: itemSize,
                              onPress: () => onSelect(groups[i].sections[j]),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _CollapsedMenuRow extends StatelessWidget {
  const new({
    required this.section,
    required this.selected,
    required this.size,
    required this.onPress,
  });

  final SettingsSection section;
  final bool selected;
  final double size;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final label = section.label(AppLocalizations.of(context)!);
    return AppTooltip(
      tip: label,
      triggers: const {HintTrigger.hover, HintTrigger.focus},
      excludeFromSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: MTappable(
          selected: selected,
          semanticsLabel: label,
          onPress: onPress,
          builder: (context, state) {
            final focused = state.focused;
            final fill = _menuRowFill(colors, state, selected: selected);
            return DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: focused
                    ? Border.all(color: colors.primary, width: 2)
                    : null,
              ),
              child: Center(
                child: Icon(
                  _iconFor(section),
                  size: 16,
                  color: _menuIconColor(colors, selected: selected),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

Color? _menuRowFill(
  MixarColors colors,
  MTappableState state, {
  required bool selected,
}) {
  if (selected) {
    return colors.primaryTint;
  }
  if (state.hovered || state.pressed) {
    return colors.card;
  }
  return null;
}

Color _menuIconColor(MixarColors colors, {required bool selected}) =>
    selected ? colors.primary : colors.mutedForeground;

IconData _iconFor(SettingsSection section) {
  return switch (section) {
    SettingsSection.audio => LucideIcons.volume2,
    SettingsSection.mixer => LucideIcons.slidersHorizontal,
    SettingsSection.curves => LucideIcons.spline,
    SettingsSection.waveform => LucideIcons.audioWaveform,
    SettingsSection.deck => LucideIcons.disc3,
    SettingsSection.ui => LucideIcons.panelTop,
    SettingsSection.layout => LucideIcons.layoutDashboard,
    SettingsSection.library => LucideIcons.library,
    SettingsSection.analysis => LucideIcons.radar,
    SettingsSection.integrations => LucideIcons.plug,
    SettingsSection.storage => LucideIcons.hardDrive,
    SettingsSection.session => LucideIcons.history,
    SettingsSection.privacy => LucideIcons.shield,
    SettingsSection.controllers => LucideIcons.gamepad2,
  };
}
