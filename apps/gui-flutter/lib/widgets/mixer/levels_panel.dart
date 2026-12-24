import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/providers/shell/header_panel_provider.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/mixer/mixer_command.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/header_panel_surface.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const double _sidePadding = 16;

/// Levels panel: master output, cue, headphone level and Cue/Master blend.
class LevelsPanel extends ConsumerWidget {
  const new({required this.focusNode, super.key});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final previewEnabled = ref.watch(
      appSettingsProvider.select(
        (settings) => settings.maybeWhen(
          data: (s) => s.previewEnabled,
          orElse: () => false,
        ),
      ),
    );
    final masterVolume = ref.watch(masterVolumeProvider) * 100;
    final cueVolume = ref.watch(cueVolumeProvider) * 100;
    final cueMix = ref.watch(cueMixProvider) * 100;
    final masterCue = ref.watch(masterCueProvider);
    final labelStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
      fontWeight: FontWeight.w600,
      height: 1,
    );
    final readoutStyle = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget rule() => SizedBox(
      key: const ValueKey('levels-divider'),
      width: double.infinity,
      height: theme.style.borderWidth,
      child: ColoredBox(color: theme.colors.border),
    );

    Widget fittedLabel({
      required String text,
      required double width,
      required Alignment alignment,
    }) => SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(text, maxLines: 1, softWrap: false, style: labelStyle),
      ),
    );

    Widget sidePad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: _sidePadding),
      child: child,
    );

    Widget volumeRow({
      required double value,
      required double defaultValue,
      required String semanticLabel,
      required ValueChanged<double> onChanged,
    }) {
      return SizedBox(
        height: 48,
        child: Row(
          children: [
            fittedLabel(
              text: 'Volume',
              width: 76,
              alignment: Alignment.centerLeft,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: MixarSlider(
                value: value,
                min: 0,
                max: 100,
                defaultValue: defaultValue,
                trackHeight: 6,
                thumbRadius: 12,
                activeTrackColor: theme.colors.primary,
                inactiveTrackColor: theme.colors.background,
                thumbColor: theme.colors.foreground,
                thumbBorderColor: theme.colors.foreground,
                semanticLabel: semanticLabel,
                semanticFormatterCallback: (v) => '${v.round()}%',
                onChanged: onChanged,
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '${value.round()}%',
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.right,
                  style: readoutStyle,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return HeaderPanelSurface(
      maxHeight: MediaQuery.sizeOf(context).height,
      child: Focus(
        focusNode: focusNode,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 6),
            sidePad(
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Master',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.display.md.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                    AppTooltip(
                      tip: 'Master cue',
                      child: MTappable(
                        selected: masterCue,
                        semanticsLabel: 'Master cue',
                        onPress: () {
                          unawaited(
                            runMixerCommand(
                              context,
                              () => setMasterCue(ref, !masterCue),
                            ),
                          );
                        },
                        builder: (context, state) {
                          final radius = theme.style.borderRadius.pill;
                          Widget box = DecoratedBox(
                            decoration: BoxDecoration(
                              color: masterCue
                                  ? theme.colors.cueTint
                                  : (state.active
                                        ? theme.hoverWash
                                        : const Color(0x00000000)),
                              border: Border.all(
                                color: masterCue
                                    ? theme.colors.cueOn
                                    : theme.colors.border,
                                width: theme.style.borderWidth,
                              ),
                              borderRadius: radius,
                            ),
                            child: SizedBox(
                              width: 48,
                              height: 44,
                              child: Center(
                                child: Icon(
                                  LucideIcons.headphones,
                                  size: 18,
                                  color: masterCue
                                      ? theme.colors.cueOn
                                      : theme.colors.mutedForeground,
                                ),
                              ),
                            ),
                          );
                          if (state.focused) {
                            box = DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: radius,
                                border: Border.all(
                                  color: theme.colors.primary,
                                  width: 2,
                                ),
                              ),
                              child: box,
                            );
                          }
                          return box;
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            sidePad(
              volumeRow(
                value: masterVolume,
                defaultValue: EngineUiSnapshot.empty.masterVolume * 100,
                semanticLabel: 'Master level',
                onChanged: (next) => unawaited(
                  runMixerCommand(
                    context,
                    () => setMasterVolume(ref, next / 100),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            const Padding(
              padding: EdgeInsets.only(left: 96, right: 68),
              child: SizedBox(
                height: 13,
                child: RepaintBoundary(child: _MasterMeter()),
              ),
            ),
            const SizedBox(height: 15),
            rule(),
            const SizedBox(height: 3),
            sidePad(
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Headphones',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.display.md.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                    if (!previewEnabled)
                      AppButton(
                        variant: .outline,
                        size: .sm,
                        mainAxisSize: .min,
                        semanticsLabel: 'Enable preview bus in settings',
                        onPress: () {
                          ref.read(headerPanelProvider.notifier).close();
                          ref
                              .read(pendingSettingsDeepLinkProvider.notifier)
                              .request(
                                const SettingsDeepLink(
                                  section: SettingsSection.audio,
                                  scrollToPreviewBus: true,
                                ),
                              );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            const Text('Enable in settings'),
                            Icon(
                              LucideIcons.chevronRight,
                              size: 14,
                              color: theme.colors.foreground,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            sidePad(
              volumeRow(
                value: cueVolume,
                defaultValue: EngineUiSnapshot.empty.cueVolume * 100,
                semanticLabel: 'Headphone level',
                onChanged: (next) => unawaited(
                  runMixerCommand(context, () => setCueVolume(ref, next / 100)),
                ),
              ),
            ),
            const SizedBox(height: 4),
            sidePad(
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    fittedLabel(
                      text: 'Cue',
                      width: 76,
                      alignment: Alignment.centerLeft,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          IgnorePointer(
                            child: Container(
                              width: 2,
                              height: 18,
                              color: theme.colors.border,
                            ),
                          ),
                          MixarSlider(
                            value: cueMix,
                            min: 0,
                            max: 100,
                            defaultValue: EngineUiSnapshot.empty.cueMix * 100,
                            trackHeight: 6,
                            thumbRadius: 12,
                            activeTrackColor: theme.colors.primary,
                            inactiveTrackColor: theme.colors.background,
                            thumbColor: theme.colors.foreground,
                            thumbBorderColor: theme.colors.foreground,
                            semanticLabel: 'Cue/Mst',
                            semanticFormatterCallback: (v) => '${v.round()}%',
                            onChanged: (next) => unawaited(
                              runMixerCommand(
                                context,
                                () => setCueMix(ref, next / 100),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    fittedLabel(
                      text: 'Master',
                      width: 52,
                      alignment: Alignment.centerRight,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _MasterMeter extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final levels = ref.watch(masterLevelsProvider);
    return LevelMeter(
      levels: levels,
      mode: LevelMeterMode.stereo,
      orientation: LevelMeterOrientation.horizontal,
    );
  }
}
