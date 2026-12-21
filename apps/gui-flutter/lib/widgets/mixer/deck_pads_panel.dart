import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/shell/mixar_overlay_controller.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/mixer/pads/beat_jump_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/hot_cue_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/key_shift_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/keyboard_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/loop_roll_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_grid.dart';
import 'package:gui_flutter/widgets/mixer/pads/sampler_pads.dart';
import 'package:gui_flutter/widgets/mixer/pads/stems_pads.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_label.dart';
import 'package:gui_flutter/widgets/shell/mixar_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Header width at which the full-size gear and eight-pixel insets fit beside
/// the mode select.
const _kWideHeaderWidth = 112.0;

/// Narrowest header that can hold the select's 42 px label row and the small
/// gear with their 4 px gap. Below it the gear yields so the select stays
/// usable instead of overflowing.
const _kMinHeaderWithGear = 72.0;

/// Widest-mode horizontal inset on the side that holds the performance rail.
const _kRailInset = 4.0;

/// Snaps a padding value to the device pixel grid.
double _snapInset(double value, double dpr) => (value * dpr).round() / dpr;

/// Horizontal insets shared by the mode header and the pad grid.
///
/// Once the pane is wide enough for the full-size header controls, content
/// sits closer to the rail side and leaves more room on the outer edge. A
/// narrow pane stays flush on both sides. The total horizontal inset is twice
/// the snapped 8 px inset, split asymmetrically around the rail.
({double leading, double trailing}) _horizontalInsets({
  required double width,
  required bool railOnRight,
  required double dpr,
}) {
  if (width < _kWideHeaderWidth) {
    return (leading: 0.0, trailing: 0.0);
  }
  final rail = _snapInset(_kRailInset, dpr);
  final total = 2 * _snapInset(kPadSpacing, dpr);
  final outer = total - rail;
  return railOnRight
      ? (leading: outer, trailing: rail)
      : (leading: rail, trailing: outer);
}

/// Vertical inset shared by the mode header and the pad grid: 8 px once the
/// pane is wide enough for the full-size header controls, otherwise flush. The
/// grid applies it to every edge; the header applies it to its top and sides,
/// leaving the grid's top inset as the gap between them.
double _verticalInset(double width, double dpr) =>
    width >= _kWideHeaderWidth ? _snapInset(kPadSpacing, dpr) : 0.0;

/// Presentational deck pads panel (mode select + per-mode grids).
class DeckPadsPanel extends StatelessWidget {
  const new({
    required this.padMode,
    required this.onPadMode,
    required this.hotCues,
    required this.onHotCuePress,
    required this.onHotCueRelease,
    required this.onLoopRollPress,
    required this.onLoopRollRelease,
    required this.onBeatJumpPress,
    required this.onBeatJumpRelease,
    required this.samplerSlots,
    required this.samplerBanks,
    required this.onSamplerPress,
    required this.onSamplerRelease,
    required this.onSelectBank,
    required this.onSaveBank,
    required this.onCreateBank,
    required this.onSelectPage,
    required this.onKeyShiftPress,
    required this.onKeyboardPress,
    required this.onKeyboardRelease,
    this.activeBankId,
    this.onSamplerAssign,
    this.stemMute = const [false, false, false, false],
    this.stemIsolate,
    this.stemsReady = false,
    this.stemsLive = false,
    this.stemsGenerating = false,
    this.realtimeStemsEnabled = false,
    this.onStemsPress,
    this.keyShiftSemitones = 0,
    this.keyboardPage = kDefaultPitchPage,
    this.keyShiftPage = kDefaultPitchPage,
    this.keyboardRootHotCue = 0,
    this.onSelectRoot,
    this.hasTrack = false,
    this.disabled = false,
    this.bordered = true,
    this.railOnRight = false,
    super.key,
  });

  final PadMode padMode;
  final ValueChanged<PadMode> onPadMode;
  final List<DeckHotCue> hotCues;
  final void Function(int slot, bool shift) onHotCuePress;
  final ValueChanged<int> onHotCueRelease;
  final ValueChanged<int> onLoopRollPress;
  final ValueChanged<int> onLoopRollRelease;
  final ValueChanged<int> onBeatJumpPress;
  final ValueChanged<int> onBeatJumpRelease;
  final List<SamplerSlot> samplerSlots;
  final List<SamplerBank> samplerBanks;
  final String? activeBankId;
  final void Function(int slot, bool shift) onSamplerPress;
  final ValueChanged<int> onSamplerRelease;
  final ValueChanged<String> onSelectBank;
  final void Function(String bankId, String name, String? playMode) onSaveBank;
  final void Function(String name, String? playMode) onCreateBank;
  final void Function(int slot, TrackDragPayload payload)? onSamplerAssign;
  final List<bool> stemMute;
  final int? stemIsolate;
  final bool stemsReady;
  final bool stemsLive;
  final bool stemsGenerating;
  final bool realtimeStemsEnabled;
  final ValueChanged<int>? onStemsPress;
  final ValueChanged<int> onKeyShiftPress;
  final ValueChanged<int> onKeyboardPress;
  final ValueChanged<int> onKeyboardRelease;
  final int keyShiftSemitones;
  final int keyboardPage;
  final int keyShiftPage;
  final int keyboardRootHotCue;
  final ValueChanged<int>? onSelectRoot;

  /// Jumps the active Keyboard / Key Shift mode to `page`.
  final ValueChanged<int> onSelectPage;

  final bool hasTrack;
  final bool disabled;
  final bool bordered;

  /// Whether the performance tab rail sits on the right edge of the panel.
  final bool railOnRight;

  bool get _controlsDisabled => disabled || !hasTrack;

  /// Shortest panel that can hold the mode header (~32 px) with a sliver of
  /// pad grid under it. Below it, and at it, the pads keep the whole panel:
  /// showing the header at the boundary would leave the grid no height at all.
  /// The compact header test pumps this panel at 70.
  static const _headerMinHeight = 48;

  String get _effectivePlayMode {
    for (final bank in samplerBanks) {
      if (bank.id == activeBankId) {
        return bank.playMode ?? kDefaultSamplerPlayMode;
      }
    }
    return kDefaultSamplerPlayMode;
  }

  bool get _holdLike {
    final mode = _effectivePlayMode;
    return mode == kSamplerPlayModeHold || mode == kSamplerPlayModeLoop;
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    // A squeezed deck keeps its pads: the mode header is the first thing to
    // go when the panel is too short to hold it and any pad at all.
    final header = LayoutBuilder(
      builder: (context, constraints) {
        // The mode select needs about 42 px for its label row and chevron. A
        // narrow header keeps both controls by shrinking the gear and the
        // insets rather than overflowing the trigger.
        final wide = constraints.maxWidth >= _kWideHeaderWidth;
        final horizontal = _horizontalInsets(
          width: constraints.maxWidth,
          railOnRight: railOnRight,
          dpr: dpr,
        );
        final vertical = _verticalInset(constraints.maxWidth, dpr);
        final gap = wide ? _snapInset(kPadSpacing, dpr) : 4.0;
        final gearSize = wide
            ? theme.style.sizes.height(MixarSize.sm)
            : theme.style.sizes.height(MixarSize.xs);
        final gearButtonSize = wide ? MixarSize.sm : MixarSize.xs;
        final showGear =
            _showsConfig && constraints.maxWidth >= _kMinHeaderWithGear;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            horizontal.leading,
            vertical,
            horizontal.trailing,
            0,
          ),
          child: Row(
            spacing: gap,
            children: [
              Expanded(
                child: MixarSelect<PadMode>(
                  dialogTitle: 'Pad mode',
                  value: padMode,
                  options: kPadModes,
                  labelBuilder: (mode) => _modeLabel(mode, l10n),
                  optionLabelBuilder: padModeShortLabel,
                  labelSpanBuilder: (mode) =>
                      _modeLabelSpan(mode, theme.colors.mutedForeground, l10n),
                  unfocusAfterPointerSelection: true,
                  onChanged: onPadMode,
                  enabled: !disabled,
                ),
              ),
              if (showGear)
                SizedBox.square(
                  dimension: gearSize,
                  child: _configButton(context, gearButtonSize),
                ),
            ],
          ),
        );
      },
    );

    final body = LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = _horizontalInsets(
          width: constraints.maxWidth,
          railOnRight: railOnRight,
          dpr: dpr,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (constraints.maxHeight > _headerMinHeight) header,
            Expanded(
              child: _modeBody(
                inset: _verticalInset(constraints.maxWidth, dpr),
                leadingInset: horizontal.leading,
                trailingInset: horizontal.trailing,
              ),
            ),
          ],
        );
      },
    );

    if (!bordered) {
      return body;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.background.withValues(alpha: 0.8),
        borderRadius: theme.style.borderRadius.sm,
      ),
      child: DecoratedBox(
        // Border only, above the pads: on a narrow pane the grid's bottom edge
        // is flush, so a background stroke would sit under the pad fills.
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: theme.colors.border),
          borderRadius: theme.style.borderRadius.sm,
        ),
        child: body,
      ),
    );
  }

  Widget _modeBody({
    required double inset,
    required double leadingInset,
    required double trailingInset,
  }) {
    return switch (padMode) {
      PadMode.hotCue => HotCuePads(
        hotCues: hotCues,
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        onPress: onHotCuePress,
        onRelease: onHotCueRelease,
      ),
      PadMode.loopRoll => LoopRollPads(
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        onPress: onLoopRollPress,
        onRelease: onLoopRollRelease,
      ),
      PadMode.beatJump => BeatJumpPads(
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        onPress: onBeatJumpPress,
        onRelease: onBeatJumpRelease,
      ),
      PadMode.sampler => SamplerPads(
        slots: samplerSlots,
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        holdLike: _holdLike,
        onPress: onSamplerPress,
        onRelease: onSamplerRelease,
        onAssign: onSamplerAssign,
      ),
      PadMode.stems => StemsPads(
        stemMute: stemMute,
        stemIsolate: stemIsolate,
        stemsReady: stemsReady,
        stemsGenerating: stemsGenerating,
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        onPress: onStemsPress ?? (_) {},
      ),
      PadMode.keyboard => KeyboardPads(
        page: keyboardPage,
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        onPress: onKeyboardPress,
        onRelease: onKeyboardRelease,
      ),
      PadMode.keyShift => KeyShiftPads(
        page: keyShiftPage,
        activeSemitones: keyShiftSemitones,
        disabled: _controlsDisabled,
        inset: inset,
        leadingInset: leadingInset,
        trailingInset: trailingInset,
        onPress: onKeyShiftPress,
      ),
    };
  }

  SamplerBank? get _resolvedBank {
    for (final bank in samplerBanks) {
      if (bank.id == activeBankId) {
        return bank;
      }
    }
    return samplerBanks.isNotEmpty ? samplerBanks.first : null;
  }

  bool get _showsConfig =>
      padMode == PadMode.sampler ||
      padMode == PadMode.keyboard ||
      padMode == PadMode.keyShift;

  /// Mode label parts: the selected mode can carry a bank / page / source
  /// suffix. The suffix is rendered muted; `labelBuilder` keeps the plain
  /// string for semantics and fallback.
  ({String label, String? suffix}) _modeParts(
    PadMode mode,
    AppLocalizations? l10n,
  ) {
    final label = padModeShortLabel(mode);
    if (mode != padMode) {
      return (label: label, suffix: null);
    }
    return switch (mode) {
      PadMode.hotCue ||
      PadMode.loopRoll ||
      PadMode.beatJump => (label: label, suffix: null),
      PadMode.stems =>
        realtimeStemsEnabled && (stemsReady || stemsLive)
            ? (
                label: label,
                suffix: stemsLive
                    ? l10n?.padStemsRealtime ?? 'Realtime'
                    : l10n?.padStemsOffline ?? 'Offline',
              )
            : (label: label, suffix: null),
      PadMode.sampler => switch (_resolvedBank) {
        final bank? => (label: label, suffix: bank.name),
        null => (label: label, suffix: null),
      },
      PadMode.keyboard => (
        label: label,
        suffix: keyboardPageRangeLabel(keyboardPage),
      ),
      PadMode.keyShift => (
        label: label,
        suffix: keyShiftPageRangeLabel(keyShiftPage),
      ),
    };
  }

  String _modeLabel(PadMode mode, AppLocalizations? l10n) {
    final parts = _modeParts(mode, l10n);
    return parts.suffix == null
        ? parts.label
        : '${parts.label} (${parts.suffix})';
  }

  InlineSpan _modeLabelSpan(PadMode mode, Color muted, AppLocalizations? l10n) {
    final parts = _modeParts(mode, l10n);
    return TextSpan(
      children: [
        TextSpan(text: parts.label),
        if (parts.suffix != null)
          TextSpan(
            text: ' (${parts.suffix})',
            style: TextStyle(color: muted),
          ),
      ],
    );
  }

  Widget _configButton(BuildContext context, MixarSize size) {
    return MixarMenuAnchor(
      dialogTitle: '${padModeShortLabel(padMode)} settings',
      minWidth: 220,
      enabled: !disabled,
      menuBuilder: (menuContext, controller) =>
          _configMenu(context, menuContext, controller),
      childBuilder: (context, controller) => SizedBox.expand(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final showing = controller.isShowing;
            final theme = context.theme;
            return MixerButton.icon(
              semanticsLabel: '${padModeShortLabel(padMode)} settings',
              // Outline on the icon construction's circle, so the gear reads
              // as a control beside the standard mode select.
              variant: MixarButtonVariant.outline,
              size: size,
              selected: showing,
              onPress: controller.toggle,
              child: Icon(
                LucideIcons.settings2,
                size: 16,
                color: showing ? theme.colors.selectionForeground : null,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _configMenu(
    BuildContext hostContext,
    BuildContext menuContext,
    MixarOverlayController controller,
  ) {
    final theme = menuContext.theme;
    final groups = <Widget>[];

    if (padMode == PadMode.sampler) {
      final active = _resolvedBank;
      groups.add(
        MixarMenuGroup(
          children: [
            const MixarMenuLabel(child: Text('Bank')),
            if (samplerBanks.isEmpty)
              const MixarMenuItem(title: Text('No banks'), enabled: false)
            else
              MixarMenuGroup(
                children: [
                  for (final bank in samplerBanks)
                    MixarMenuItem(
                      title: Row(
                        children: [
                          Expanded(child: Text(bank.name)),
                          ?_selectionCheck(
                            theme,
                            selected: bank.id == active?.id,
                          ),
                        ],
                      ),
                      onPress: () {
                        controller.hide();
                        onSelectBank(bank.id);
                      },
                    ),
                ],
              ),
          ],
        ),
      );
      groups.add(
        MixarMenuGroup(
          children: [
            MixarMenuItem(
              title: const Text('New bank…'),
              onPress: () {
                controller.hide();
                if (hostContext.mounted) {
                  unawaited(_showBankDialog(hostContext, null));
                }
              },
            ),
            if (active != null)
              MixarMenuItem(
                title: const Text('Edit bank…'),
                onPress: () {
                  controller.hide();
                  if (hostContext.mounted) {
                    unawaited(_showBankDialog(hostContext, active));
                  }
                },
              ),
          ],
        ),
      );
    } else {
      if (padMode == PadMode.keyboard) {
        final cues = [...hotCues]..sort((a, b) => a.slot.compareTo(b.slot));
        groups.add(
          MixarMenuGroup(
            children: [
              const MixarMenuLabel(child: Text('Root hot cue')),
              if (cues.isEmpty)
                const MixarMenuItem(title: Text('No hot cues'), enabled: false)
              else
                for (final cue in cues)
                  MixarMenuItem(
                    title: Row(
                      children: [
                        Expanded(child: Text(_cueLabel(cue))),
                        ?_selectionCheck(
                          theme,
                          selected: cue.slot == keyboardRootHotCue,
                        ),
                      ],
                    ),
                    onPress: () {
                      controller.hide();
                      onSelectRoot?.call(cue.slot);
                    },
                  ),
            ],
          ),
        );
      }

      final isKeyboard = padMode == PadMode.keyboard;
      final count = isKeyboard ? kKeyboardPageCount : kKeyShiftPageCount;
      final current = isKeyboard ? keyboardPage : keyShiftPage;
      String pageLabel(int page) => isKeyboard
          ? keyboardPageRangeLabel(page)
          : keyShiftPageRangeLabel(page);
      groups.add(
        MixarMenuGroup(
          children: [
            const MixarMenuLabel(child: Text('Page')),
            for (var page = 1; page <= count; page++)
              MixarMenuItem(
                title: Row(
                  children: [
                    Expanded(child: Text(pageLabel(page))),
                    ?_selectionCheck(theme, selected: page == current),
                  ],
                ),
                onPress: () {
                  controller.hide();
                  onSelectPage(page);
                },
              ),
          ],
        ),
      );
    }

    return MixarMenuBody(groups: groups);
  }

  /// Selection check used by every config-menu list.
  Widget? _selectionCheck(MixarThemeData theme, {required bool selected}) {
    return selected
        ? Icon(LucideIcons.check, size: 14, color: theme.colors.foreground)
        : null;
  }

  String _cueLabel(DeckHotCue cue) {
    final name = cue.label?.trim();
    return name != null && name.isNotEmpty ? name : 'Hot cue ${cue.slot + 1}';
  }

  Future<void> _showBankDialog(BuildContext context, SamplerBank? bank) async {
    var name = bank?.name ?? 'Bank ${samplerBanks.length + 1}';
    var modeValue = bank?.playMode ?? 'default';
    final result = await showMixarDialog<(String, String?)?>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            final theme = context.theme;
            return MixarDialog(
              title: bank == null ? 'New bank' : 'Bank settings',
              actions: [
                AppButton(
                  variant: .outline,
                  onPress: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                AppButton(
                  onPress: name.trim().isEmpty
                      ? null
                      : () {
                          final playMode = modeValue == 'default'
                              ? null
                              : modeValue;
                          Navigator.of(context).pop((name, playMode));
                        },
                  child: Text(bank == null ? 'Create' : 'Save'),
                ),
              ],
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MixarInput(
                    label: const Text('Name'),
                    initialValue: name,
                    onChanged: (v) {
                      name = v;
                      setLocal(() {});
                    },
                  ),
                  const SizedBox(height: 12),
                  Text('Play mode', style: theme.typography.body.sm),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final opt in kSamplerPlayModeOptions)
                        MixerButton(
                          variant: modeValue == opt
                              ? MixarButtonVariant.primary
                              : MixarButtonVariant.secondary,
                          onPress: () => setLocal(() => modeValue = opt),
                          child: Text(opt),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (result == null) {
      return;
    }
    final trimmed = result.$1.trim();
    if (trimmed.isEmpty) {
      return;
    }
    if (bank == null) {
      onCreateBank(trimmed, result.$2);
    } else {
      onSaveBank(bank.id, trimmed, result.$2);
    }
  }
}
