import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/curve_editor.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_colors.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox.dart';
import 'package:gui_flutter/widgets/settings/settings_field.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_numeric_stepper.dart';
import 'package:gui_flutter/widgets/settings/settings_preview_block.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_section_card.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class SettingsMixerPanel extends StatelessWidget {
  const new({
    required this.draft,
    required this.onChanged,
    this.capability,
    this.realtimeModels = const [kDefaultRealtimeStemsModel],
    this.benchmarkRunning = false,
    this.benchmarkFraction,
    this.benchmarkError,
    this.onRunBenchmark,
    super.key,
  });

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  /// Live models the host build can benchmark and run; the selector appears
  /// only when more than one is offered.
  final List<String> realtimeModels;

  static String _realtimeModelLabel(AppLocalizations l10n, String model) =>
      switch (model) {
        'stemgenrt_v1' => l10n.settingsMixerRealtimeStemsModelStemgen,
        'htdemucs_mixxx_v1' => l10n.settingsMixerRealtimeStemsModelHtdemucs,
        _ => model,
      };

  static String _metersLabel(AppLocalizations l10n, MixerMetersSetting value) =>
      switch (value) {
        MixerMetersSetting.none => l10n.settingsLayoutMixerMetersNone,
        MixerMetersSetting.mono => l10n.settingsLayoutMixerMetersMono,
        MixerMetersSetting.stereo => l10n.settingsLayoutMixerMetersStereo,
      };

  static String _metersSubtitle(
    AppLocalizations l10n,
    MixerMetersSetting value,
  ) => switch (value) {
    MixerMetersSetting.none => l10n.settingsLayoutMixerMetersNoneSubtitle,
    MixerMetersSetting.mono => l10n.settingsLayoutMixerMetersMonoSubtitle,
    MixerMetersSetting.stereo => l10n.settingsLayoutMixerMetersStereoSubtitle,
  };

  /// Last measured CPU capability; `null` until this device has run a probe.
  final RealtimeStemsCapability? capability;
  final bool benchmarkRunning;

  /// 0…1 while [benchmarkRunning]; `null` hides the percentage.
  final double? benchmarkFraction;
  final String? benchmarkError;

  /// Runs the probe. When omitted the capability gate is inactive (widgets
  /// mounted without the settings page, e.g. focused panel tests).
  final VoidCallback? onRunBenchmark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.theme;
    final capability = this.capability;
    // A measurement only counts for the model it was run on; a stale result
    // for the other model must neither enable nor describe this selection.
    final matchingCapability = capability?.model == draft.realtimeStemsModel
        ? capability
        : null;
    // Live stems stay gated on the measurement whenever the probe is wired:
    // the switch replaces the benchmark action only after a passing run.
    final gated = onRunBenchmark != null;
    final passed = !benchmarkRunning && (matchingCapability?.allowed ?? false);
    // Once the feature is on there is nothing left to verify: keep the switch
    // and drop both the benchmark action and every status badge. Enabling is
    // gated when the switch is turned on, not on every launch.
    final enabled = draft.realtimeStems;
    final htdemucs = draft.realtimeStemsModel == 'htdemucs_mixxx_v1';

    final modelSelector = realtimeModels.length > 1
        ? SettingsField(
            label: l10n.settingsMixerRealtimeStemsModel,
            child: SettingsSelect<String>(
              dialogTitle: l10n.settingsMixerRealtimeStemsModel,
              value: draft.realtimeStemsModel,
              options: realtimeModels,
              enabled: !enabled,
              labelBuilder: (model) => _realtimeModelLabel(l10n, model),
              onChanged: (model) =>
                  onChanged(copyAppSettings(draft, realtimeStemsModel: model)),
            ),
          )
        : null;

    final status = enabled
        ? null
        : _status(
            l10n: l10n,
            capability: matchingCapability,
            running: benchmarkRunning,
            error: benchmarkError,
            theme: theme,
          );

    final body = modelSelector == null
        ? (status == null ? null : _CapabilityBadge(status: status))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              modelSelector,
              if (status != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: _CapabilityBadge(status: status),
                ),
            ],
          );

    return SettingsSectionBody(
      cards: [
        SettingsSectionCard(
          title: l10n.settingsMixerCrossfaderTitle,
          subtitle: l10n.settingsMixerCrossfaderDescription,
          trailing: SettingsHeaderSwitch(
            value: !draft.crossfaderBehavior.disabled,
            semanticsLabel: l10n.settingsMixerCrossfaderTitle,
            onChanged: (value) => onChanged(
              copyAppSettings(
                draft,
                crossfaderBehavior: CrossfaderBehaviorSetting(
                  disabled: !value,
                  hamster: draft.crossfaderBehavior.hamster,
                ),
              ),
            ),
          ),
          child: draft.crossfaderBehavior.disabled
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    SettingsField(
                      label: l10n.settingsMixerCrossfaderCurve,
                      child: SettingsSegmentedChoice<String>(
                        value: draft.defaultCrossfaderCurve,
                        options: [
                          for (final id in _curveOptions(draft))
                            SettingsSegmentedOption<String>(
                              value: id,
                              label: _curveLabel(draft, id, l10n),
                              leading: _CurveGlyph(
                                channels: _previewChannels(draft, id),
                                colors: [
                                  deckInk(
                                    DeckAccent.a,
                                    theme.colors.brightness,
                                  ),
                                  deckInk(
                                    DeckAccent.b,
                                    theme.colors.brightness,
                                  ),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (selectedId) => onChanged(
                          copyAppSettings(
                            draft,
                            defaultCrossfaderCurve: selectedId,
                          ),
                        ),
                      ),
                    ),
                    SettingsCheckbox(
                      label: l10n.settingsMixerCrossfaderInvert,
                      value: draft.crossfaderBehavior.hamster,
                      onChanged: (value) => onChanged(
                        copyAppSettings(
                          draft,
                          crossfaderBehavior: CrossfaderBehaviorSetting(
                            disabled: draft.crossfaderBehavior.disabled,
                            hamster: value,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        SettingsSectionCard(
          title: l10n.settingsLayoutMixerMeters,
          child: SettingsSegmentedChoice<MixerMetersSetting>(
            value: draft.mixerMeters,
            // Off, mono, and stereo all live here so the value is always
            // reachable and the selected segment always exists.
            options: [
              for (final mode in MixerMetersSetting.values)
                SettingsSegmentedOption<MixerMetersSetting>(
                  value: mode,
                  label: _metersLabel(l10n, mode),
                  description: _metersSubtitle(l10n, mode),
                  leading: _MixerMetersGlyph(mode: mode),
                ),
            ],
            onChanged: (mode) =>
                onChanged(copyAppSettings(draft, mixerMeters: mode)),
          ),
        ),
        SettingsSectionCard(
          title: l10n.settingsMixerNormalizerTitle,
          subtitle: l10n.settingsMixerNormalizerDescription,
          trailing: SettingsHeaderSwitch(
            value: draft.volumeNormalizerEnabled,
            semanticsLabel: l10n.settingsMixerVolumeNormalizer,
            onChanged: (v) =>
                onChanged(copyAppSettings(draft, volumeNormalizerEnabled: v)),
          ),
          child: draft.volumeNormalizerEnabled
              ? SettingsField(
                  label: l10n.settingsMixerTargetLufs,
                  child: SettingsNumericStepper(
                    value: draft.targetLufs,
                    min: kMinTargetLufs,
                    max: kMaxTargetLufs,
                    step: 0.5,
                    format: (v) => v.toStringAsFixed(1),
                    onChanged: (v) =>
                        onChanged(copyAppSettings(draft, targetLufs: v)),
                  ),
                )
              : null,
        ),
        SettingsSectionCard(
          title: l10n.settingsMixerSamplerRoutingTitle,
          subtitle: l10n.settingsMixerSamplerRoutingDescription,
          child: SettingsField(
            label: l10n.settingsMixerSamplerStripRoute,
            child: SettingsSelect(
              dialogTitle: l10n.settingsMixerSamplerStripRoute,
              value: draft.samplerStripRoute,
              options: SamplerStripRouteSettingFrb.values,
              labelBuilder: (m) => m == SamplerStripRouteSettingFrb.before
                  ? l10n.settingsMixerSamplerStripBefore
                  : l10n.settingsMixerSamplerStripAfter,
              onChanged: (m) =>
                  onChanged(copyAppSettings(draft, samplerStripRoute: m)),
            ),
          ),
        ),
        SettingsSectionCard(
          title: l10n.settingsMixerRealtimeStemsTitle,
          subtitle: l10n.settingsMixerRealtimeStemsDescription,
          subtitleBuilder: (style) => Text.rich(
            TextSpan(
              children: [
                TextSpan(text: l10n.settingsMixerRealtimeStemsDescription),
                if (htdemucs)
                  TextSpan(
                    text: '\n${l10n.settingsMixerRealtimeStemsHtdemucsWarning}',
                  )
                else ...[
                  TextSpan(
                    text: '\n${l10n.settingsMixerRealtimeStemsNotRecommended}',
                    style: style.copyWith(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' ${l10n.settingsMixerRealtimeStemsWarning}'),
                ],
              ],
            ),
            style: style,
          ),
          trailing: !gated || passed || enabled
              ? SettingsHeaderSwitch(
                  value: draft.realtimeStems,
                  semanticsLabel: l10n.settingsMixerRealtimeStemsTitle,
                  onChanged: (next) =>
                      onChanged(copyAppSettings(draft, realtimeStems: next)),
                )
              : _BenchmarkAction(
                  l10n: l10n,
                  capability: matchingCapability,
                  running: benchmarkRunning,
                  fraction: benchmarkFraction,
                  onRun: onRunBenchmark,
                ),
          child: body,
        ),
      ],
    );
  }

  _CapabilityStatus? _status({
    required AppLocalizations l10n,
    required RealtimeStemsCapability? capability,
    required bool running,
    required String? error,
    required MixarThemeData theme,
  }) {
    if (running) {
      // The action carries the progress; no second status line while it runs.
      return null;
    }
    final colors = theme.colors;
    if (error != null) {
      return _blockedStatus(
        colors: colors,
        icon: LucideIcons.circleAlert,
        text: l10n.settingsMixerRealtimeStemsBenchmarkFailed(error),
      );
    }
    final measured = capability;
    if (measured == null) {
      // No benchmark result yet: the action button is the whole message.
      return null;
    }
    if (measured.allowed) {
      final dark = colors.brightness == Brightness.dark;
      return _CapabilityStatus(
        icon: LucideIcons.badgeCheck,
        text: l10n.settingsMixerRealtimeStemsDeviceReady,
        color: dark ? _readyDark : _readyLight,
        fill: dark ? _readyDarkFill : _readyLightFill,
        border: dark ? _readyDarkBorder : _readyLightBorder,
      );
    }
    return _blockedStatus(
      colors: colors,
      icon: LucideIcons.ban,
      text: l10n.settingsMixerRealtimeStemsDeviceTooSlow,
    );
  }

  /// Shared red verdict for a failed probe or a below-margin result.
  _CapabilityStatus _blockedStatus({
    required MixarColors colors,
    required IconData icon,
    required String text,
  }) {
    return _CapabilityStatus(
      icon: icon,
      text: text,
      color: colors.destructive,
      fill: colors.destructive.withValues(alpha: 0.12),
      border: colors.destructive.withValues(alpha: 0.4),
    );
  }

  /// Preset ids plus the user's custom groups and curve sets.
  ///
  /// A saved id that no longer exists is kept at the top so the picker shows
  /// the real value instead of silently selecting a different curve.
  List<String> _curveOptions(AppSettings draft) {
    final options = <String>[
      ...kCrossfaderCurvePresets,
      for (final group in draft.curveLibrary.groups) group.id,
      for (final set in draft.curveLibrary.sets) set.id,
    ];
    if (!options.contains(draft.defaultCrossfaderCurve)) {
      options.insert(0, draft.defaultCrossfaderCurve);
    }
    return options;
  }

  /// Display name for a curve id: preset name, custom label, or the id itself.
  String _curveLabel(AppSettings draft, String id, AppLocalizations l10n) {
    final preset = switch (id) {
      'constant_power' => l10n.settingsCrossfaderCurveConstantPower,
      'linear' => l10n.settingsCrossfaderCurveLinear,
      'fast_cut' => l10n.settingsCrossfaderCurveFastCut,
      _ => null,
    };
    if (preset != null) {
      return preset;
    }
    for (final group in draft.curveLibrary.groups) {
      if (group.id == id) {
        return group.displayName.isEmpty ? id : group.displayName;
      }
    }
    for (final set in draft.curveLibrary.sets) {
      if (set.id == id) {
        return set.displayName.isEmpty ? id : set.displayName;
      }
    }
    return id;
  }

  /// Sample a curve id into the A/B channels a preview draws.
  List<List<double>> _previewChannels(AppSettings draft, String id) {
    const samples = 48;
    List<double> at(double x) {
      if (kCrossfaderPresetIds.contains(id)) {
        return evaluateCurvePreset(id, null, x);
      }
      for (final group in draft.curveLibrary.groups) {
        if (group.id == id) {
          return evaluateCurveGroup(group, x);
        }
      }
      for (final set in draft.curveLibrary.sets) {
        if (set.id == id) {
          return evaluateCurveSet(set, draft.curveLibrary, 0.5, x);
        }
      }
      return const [0, 0];
    }

    final samplesAtX = [
      for (var i = 0; i < samples; i++) at(i / (samples - 1)),
    ];
    return [
      [for (final values in samplesAtX) _valueOrZero(values, 0)],
      [for (final values in samplesAtX) _valueOrZero(values, 1)],
    ];
  }

  double _valueOrZero(List<double> values, int index) =>
      index < values.length ? values[index] : 0.0;
}

/// Replaces the switch until the device has a passing measurement.
///
/// While the probe runs the button stays disabled and carries its progress, so
/// the action and its feedback live in the same slot.
class _BenchmarkAction extends StatelessWidget {
  const new({
    required this.l10n,
    required this.capability,
    required this.running,
    required this.fraction,
    required this.onRun,
  });

  final AppLocalizations l10n;
  final RealtimeStemsCapability? capability;
  final bool running;
  final double? fraction;
  final VoidCallback? onRun;

  @override
  Widget build(BuildContext context) {
    final percent = fraction == null ? null : (fraction! * 100).round();
    final label = running
        ? (percent == null
              ? l10n.settingsMixerRealtimeStemsBenchmarking
              : '${l10n.settingsMixerRealtimeStemsBenchmarking} $percent%')
        : (capability == null
              ? l10n.settingsMixerRealtimeStemsRunBenchmark
              : l10n.settingsMixerRealtimeStemsRerunBenchmark);
    return AppButton(
      size: MixarButtonSize.sm,
      mainAxisSize: MainAxisSize.min,
      onPress: running ? null : onRun,
      child: Text(label),
    );
  }
}

/// Semantic success green for the capability verdict.
///
/// The palette's brand signal is teal and it intentionally ships no green
/// ladder, so this status colour stays local (like the library's live dot).
const _readyLight = Color(0xFF15803D);
const _readyLightFill = Color(0xFFF0FDF4);
const _readyLightBorder = Color(0xFFBBF7D0);
const _readyDark = Color(0xFF4ADE80);
const _readyDarkFill = Color(0xFF052E16);
const _readyDarkBorder = Color(0xFF166534);

class _CapabilityStatus {
  const new({
    required this.icon,
    required this.text,
    required this.color,
    required this.fill,
    required this.border,
  });

  final IconData icon;
  final String text;
  final Color color;
  final Color fill;
  final Color border;
}

/// The two deck curves at segment scale, small enough to sit beside a label in
/// the segmented control while keeping the shape readable.
class _CurveGlyph extends StatelessWidget {
  const new({required this.channels, required this.colors});

  final List<List<double>> channels;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 36,
    height: 20,
    child: _CurvePreview(channels: channels, colors: colors),
  );
}

/// The two deck curves as the crossfader draws them.
class _CurvePreview extends StatelessWidget {
  const new({required this.channels, required this.colors});

  final List<List<double>> channels;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _CurvePreviewPainter(channels: channels, colors: colors),
  );
}

class _CurvePreviewPainter extends CustomPainter {
  const new({required this.channels, required this.colors});

  final List<List<double>> channels;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (channels.isEmpty || size.isEmpty) {
      return;
    }
    const inset = 1.5;
    final width = size.width - inset * 2;
    final height = size.height - inset * 2;

    for (var channel = 0; channel < channels.length; channel++) {
      final values = channels[channel];
      if (values.length < 2) {
        continue;
      }
      final paint = Paint()
        ..color = colors[channel % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      final path = Path();
      for (var index = 0; index < values.length; index++) {
        final x = inset + width * index / (values.length - 1);
        final y = inset + height * (1 - values[index].clamp(0.0, 1.0));
        if (index == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CurvePreviewPainter oldDelegate) {
    return oldDelegate.channels != channels || oldDelegate.colors != colors;
  }
}

/// Pill verdict: verified (green), blocked (red), or a neutral hint.
class _CapabilityBadge extends StatelessWidget {
  const new({required this.status});

  final _CapabilityStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: status.fill,
        border: Border.all(color: status.border),
        borderRadius: theme.style.borderRadius.pill,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(status.icon, size: 14, color: status.color),
            Flexible(
              child: Text(
                status.text,
                style: theme.typography.body.sm.copyWith(color: status.color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The meter ladders at segment scale, small enough to sit beside the mode
/// label while still showing one lane per channel.
class _MixerMetersGlyph extends StatelessWidget {
  const new({required this.mode});

  final MixerMetersSetting mode;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 36, height: 24, child: _MixerMetersPreview(mode: mode));
}

/// Two channel strips; each carries as many meter ladders as the mode asks
/// for, so `Mono` shows one and `Stereo` two.
class _MixerMetersPreview extends StatelessWidget {
  const new({required this.mode});

  final MixerMetersSetting mode;

  /// Same lit ramp as the real `LevelMeter`: teal at the bottom, amber near
  /// the top, red at the top. Ordered top-down, as the ladder paints.
  static const _segmentColors = <Color>[
    Color(0xFFEF4444),
    Color(0xFFFBBF24),
    Color(0xFF14B8A6),
    Color(0xFF14B8A6),
  ];

  @override
  Widget build(BuildContext context) {
    final lanes = mode == MixerMetersSetting.stereo ? 2 : 1;
    final colors = mode == MixerMetersSetting.none
        ? List<Color>.filled(
            _segmentColors.length,
            context.theme.colors.mutedForeground.withValues(alpha: 0.18),
          )
        : _segmentColors;

    Widget ladder(int count) => Row(
      spacing: 1,
      children: [
        for (var lane = 0; lane < count; lane++)
          SizedBox(
            width: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 1,
              children: [
                for (
                  var segment = 0;
                  segment < _segmentColors.length;
                  segment++
                )
                  Expanded(child: SettingsPreviewBlock(color: colors[segment])),
              ],
            ),
          ),
      ],
    );

    return Center(
      child: SizedBox(
        height: 22,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [for (var strip = 0; strip < 2; strip++) ladder(lanes)],
        ),
      ),
    );
  }
}
