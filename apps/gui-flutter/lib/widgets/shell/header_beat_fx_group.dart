import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/fx_params.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/top_bar_pill.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Top-bar shared Beat FX pill: the on/off arm button and the settings opener
/// that anchors the Beat FX panel.
class HeaderBeatFxGroup extends StatelessWidget {
  const new({
    required this.barHeight,
    required this.kind,
    required this.on,
    required this.divisionIndex,
    required this.running,
    required this.panelOpen,
    required this.showPercent,
    required this.showBeatLength,
    required this.onFxPress,
    required this.onSettingsPress,
    this.settingsFocusNode,
    this.settingsGroupId,
    this.settingsTriggerKey,
    super.key,
  });

  final double barHeight;
  final FxKind kind;
  final bool on;
  final int divisionIndex;
  final bool running;
  final bool panelOpen;
  final bool showPercent;
  final bool showBeatLength;
  final VoidCallback onFxPress;
  final VoidCallback onSettingsPress;
  final FocusNode? settingsFocusNode;
  final Object? settingsGroupId;
  final Key? settingsTriggerKey;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = running && kind != FxKind.off;
    final divisions = fxDivisionLabels(kind);
    final showDivision = showBeatLength && divisions.isNotEmpty;
    final buttonHeight = headerButtonHeightFor(barHeight);
    final verticalInset = (barHeight - buttonHeight) / 2;
    final innerHeight = buttonHeight - 4;
    final separator = _subtleLineColor(theme);
    final effectColor = on
        ? theme.colors.foreground
        : theme.colors.mutedForeground;
    final percentWidth = showPercent
        ? _measureTextWidth(
            context,
            '100%',
            theme.typography.body.sm.copyWith(
              fontWeight: FontWeight.w600,
              height: 1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          )
        : 0.0;
    return AppTooltip(
      tip: 'Beat FX',
      description: 'Shared effect unit and deck routing.',
      child: Semantics(
        container: true,
        label: 'Beat FX',
        child: SizedBox(
          height: barHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                top: verticalInset,
                bottom: verticalInset,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.secondary,
                    border: Border.all(
                      color: theme.colors.border,
                      width: theme.style.borderWidth,
                    ),
                    borderRadius: theme.style.borderRadius.pill,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 2),
                  TopBarPill(
                    pressHeight: barHeight,
                    visualHeight: innerHeight,
                    width: 46,
                    selected: on && enabled,
                    outlined: false,
                    selectedFill: theme.colors.primaryTint,
                    idleForeground: theme.colors.mutedForeground,
                    selectedForeground: theme.colors.primary,
                    semanticsLabel: 'FX ${on ? 'on' : 'off'}',
                    tooltip: on ? 'Beat FX on' : 'Beat FX off',
                    tooltipDescription: 'Arm the shared FX unit.',
                    onPress: enabled ? onFxPress : null,
                    builder: (context, foreground) =>
                        Text('FX', style: TextStyle(color: foreground)),
                  ),
                  const SizedBox(width: 2),
                  Opacity(
                    opacity: on ? 0 : 1,
                    child: SizedBox(
                      width: 1,
                      height: 16,
                      child: ColoredBox(color: separator),
                    ),
                  ),
                  const SizedBox(width: 2),
                  TapRegion(
                    groupId: settingsGroupId,
                    child: TopBarPill(
                      key: settingsTriggerKey,
                      pressHeight: barHeight,
                      visualHeight: innerHeight,
                      selected: panelOpen,
                      outlined: false,
                      selectedFill: theme.colors.primaryTint,
                      idleForeground: effectColor,
                      selectedForeground: effectColor,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      semanticsLabel: 'Beat FX settings',
                      tooltip: 'Beat FX settings',
                      tooltipDescription: 'Open the Beat FX panel.',
                      focusNode: settingsFocusNode,
                      onPress: enabled ? onSettingsPress : null,
                      builder: (context, foreground) => Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          Text(
                            fxKindLabel(kind),
                            style: TextStyle(color: foreground),
                          ),
                          if (showDivision)
                            Text(
                              fxDivisionDisplayLabel(
                                divisions[divisionIndex.clamp(
                                  0,
                                  divisions.length - 1,
                                )],
                              ),
                              style: TextStyle(
                                color: theme.colors.mutedForeground,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          _FxLevelReadout(
                            on: on,
                            showPercent: showPercent,
                            percentWidth: percentWidth,
                            foreground: foreground,
                          ),
                          Icon(
                            panelOpen
                                ? LucideIcons.chevronUp
                                : LucideIcons.chevronDown,
                            size: 14,
                            color: theme.colors.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hairline separator / ring-track ink: zinc-700 in dark, the theme border in
/// light.
Color _subtleLineColor(MixarThemeData theme) =>
    theme.colors.brightness == Brightness.dark
    ? MixarZinc.s700
    : theme.colors.border;

/// Measures one line of top-bar text and disposes the temporary painter.
double _measureTextWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Watches only the wet level so dragging the panel slider does not rebuild
/// the top bar.
class _FxLevelReadout extends ConsumerWidget {
  const new({
    required this.on,
    required this.showPercent,
    required this.percentWidth,
    required this.foreground,
  });

  final bool on;
  final bool showPercent;
  final double percentWidth;
  final Color foreground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final wet = ref.watch(
      fxSlotsProvider.select((slots) {
        final slot = slots.length > kBeatFxSlot ? slots[kBeatFxSlot] : null;
        return slot?.wet ?? 0.5;
      }),
    );
    final valueColor = on ? foreground : theme.colors.mutedForeground;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        SizedBox(
          width: 16,
          height: 16,
          child: CustomPaint(
            painter: _LevelRingPainter(
              value: wet,
              trackColor: _subtleLineColor(theme),
              valueColor: valueColor,
            ),
          ),
        ),
        if (showPercent)
          SizedBox(
            width: percentWidth,
            child: Text(
              '${(wet * 100).round()}%',
              maxLines: 1,
              softWrap: false,
              style: DefaultTextStyle.of(context).style.copyWith(
                color: valueColor,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

class _LevelRingPainter extends CustomPainter {
  const new({
    required this.value,
    required this.trackColor,
    required this.valueColor,
  });

  final double value;
  final Color trackColor;
  final Color valueColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 2.5) / 2;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = trackColor;
    canvas.drawCircle(center, radius, track);
    final sweep = value.clamp(0.0, 1.0) * 2 * math.pi;
    if (sweep <= 0) {
      return;
    }
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = valueColor;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_LevelRingPainter oldDelegate) =>
      value != oldDelegate.value ||
      trackColor != oldDelegate.trackColor ||
      valueColor != oldDelegate.valueColor;
}
