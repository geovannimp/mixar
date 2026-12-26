import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/theme/shad_theme.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/shell/m_divider.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Sides of the [MixarSelect] border stroke.
enum MixarBorderSide { top, right, bottom, left }

/// Full-width left-aligned option row for the mobile select dialog.
///
/// Mirrors `MixarMenuItem`: a flat band separated by hairlines, dark-grey
/// hover, and accent ink plus a trailing check on the active choice.
class _MobileSelectOption extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onPress,
    this.subtitle,
    this.leading,
    super.key,
  });

  final String label;
  final String? subtitle;
  final Widget? leading;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: subtitle == null ? label : '$label. $subtitle',
      builder: (context, state) {
        final fill = state.hovered || state.pressed
            ? theme.colors.secondary
            : theme.colors.card;
        final labelColor = selected
            ? theme.colors.primary
            : theme.colors.foreground;
        return DecoratedBox(
          decoration: BoxDecoration(color: fill),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 10)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        textAlign: TextAlign.start,
                        style: theme.typography.body.sm.copyWith(
                          color: labelColor,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          textAlign: TextAlign.start,
                          style: theme.typography.body.xs.copyWith(
                            color: theme.colors.mutedForeground,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Icon(
                      LucideIcons.check,
                      size: 14,
                      color: theme.colors.primary,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Desktop select row. Mirrors `MixarMenuItem`: a 44px full-bleed band with a
/// dark-grey mouse hover, accent ink and a trailing check on the active choice.
///
/// The hover lives here rather than in [ShadOptionTheme] because Shad treats
/// keyboard focus as hover; the selected row is focused to scroll it into view
/// and must stay unfilled until the pointer actually lands on it.
class _SelectOptionRow extends StatefulWidget {
  const new({
    required this.label,
    required this.selected,
    this.subtitle,
    this.leading,
    this.radius,
  });

  final String label;
  final String? subtitle;
  final Widget? leading;
  final bool selected;
  final BorderRadius? radius;

  @override
  State<_SelectOptionRow> createState() => _SelectOptionRowState();
}

class _SelectOptionRowState extends State<_SelectOptionRow> {
  bool _hovered = false;
  FocusNode? _focusNode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final node = Focus.maybeOf(context);
    if (node == _focusNode) return;
    _focusNode?.removeListener(_onFocusChanged);
    _focusNode = node;
    _focusNode?.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode?.removeListener(_onFocusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // Mouse hover always shows the wash; keyboard focus only on unselected
    // rows, so the active choice keeps its ink-only look when the menu opens.
    final focused = !widget.selected && (_focusNode?.hasFocus ?? false);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _hovered || focused
              ? theme.colors.secondary
              : const Color(0x00000000),
          borderRadius: widget.radius,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMixarMenuRowHeight),
            child: Row(
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: widget.subtitle == null
                        ? Text(widget.label)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(widget.label),
                              Text(
                                widget.subtitle!,
                                style: theme.typography.body.xs.copyWith(
                                  color: theme.colors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                if (widget.selected)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Icon(
                      LucideIcons.check,
                      size: 14,
                      color: theme.colors.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mixar select / dropdown over [ShadSelect], or a dialog when mobile style.
///
/// [options] must be unique under `==` — mobile rows use [ValueKey] of each
/// entry, and duplicate keys confuse Flutter's element reuse.
class MixarSelect<T> extends StatefulWidget {
  const new({
    required this.value,
    required this.options,
    required this.labelBuilder,
    required this.onChanged,
    super.key,
    this.labelSpanBuilder,
    this.optionLabelBuilder,
    this.optionLeadingBuilder,
    this.subtitleBuilder,
    this.enabled = true,
    this.placeholder,
    this.unfocusAfterPointerSelection = false,
    this.borderRadius,
    this.borderColor,
    this.borderSides,
    this.style,
    this.size = MixarSize.md,
    this.height,
    this.horizontalPadding,
    this.dialogTitle,
  });

  final T value;

  /// Menu / dialog entries; keep values unique under `==` for stable keys.
  final List<T> options;
  final String Function(T value) labelBuilder;

  /// Optional rich label. Use this when part of the label needs a different
  /// color/weight; [labelBuilder] remains the semantics fallback.
  final InlineSpan? Function(T value)? labelSpanBuilder;

  /// Plain label for dropdown/dialog rows. Defaults to [labelBuilder]; use this
  /// when the collapsed selection carries a suffix the list should omit.
  final String Function(T value)? optionLabelBuilder;

  /// Optional leading glyph beside an option (and its selected trigger).
  final Widget? Function(T value)? optionLeadingBuilder;
  final String? Function(T value)? subtitleBuilder;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final Widget? placeholder;
  final bool unfocusAfterPointerSelection;
  final BorderRadiusGeometry? borderRadius;
  final Color? borderColor;

  /// Sides painted with [borderColor]; `null` paints every side.
  final Set<MixarBorderSide>? borderSides;

  /// Force presentation; `null` reads the saved settings style.
  final SelectStyleSetting? style;

  /// Control-size step; drives the trigger's minimum height and horizontal
  /// inset, using the same body line-height as text inputs.
  final MixarSize size;

  /// Explicit trigger height overriding [size], for deck controls whose sizes
  /// come from the shared deck layout rather than the generic size steps.
  final double? height;

  /// Explicit horizontal inset overriding the [size]-derived inset.
  final double? horizontalPadding;

  /// Title shown above options in the mobile dialog.
  final String? dialogTitle;

  @override
  State<MixarSelect<T>> createState() => _MixarSelectState<T>();
}

class _MixarSelectState<T> extends State<MixarSelect<T>> {
  bool _pointerSelection = false;
  bool _isOpening = false;

  /// Tracks the dropdown so the trigger can join the open panel into one card
  /// instead of keeping its closed pill. The same instance serves both styles:
  /// swapping controllers under an open popover leaves its overlay behind.
  late final _MixarSelectPopoverController _popoverController =
      _MixarSelectPopoverController(onMobileOpen: _openMobilePicker);

  /// Set while a style change hands an open panel over to the mobile dialog;
  /// the close has to wait for the frame that rebuilt the trigger.
  bool _closingForMobile = false;

  /// Laid-out trigger height, used for the open card's cap.
  final GlobalKey _triggerKey = GlobalKey();
  double? _triggerHeight;

  /// First menu row, used to tell whether the fallback opened the panel above
  /// the trigger (near the bottom of the window).
  final GlobalKey _firstOptionKey = GlobalKey();

  /// `null` until the first open frame is measured; then the join direction.
  bool? _openAbove;

  /// Post-frame tries spent looking for the open panel, capped so an empty or
  /// never-mounted list cannot schedule work for every frame.
  int _directionAttempts = 0;

  @override
  void initState() {
    super.initState();
    _popoverController.addListener(_onPopoverChanged);
  }

  @override
  void didUpdateWidget(covariant MixarSelect<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.size != widget.size || oldWidget.height != widget.height) &&
        _popoverController.isOpen) {
      // Keep the join in place until the resized trigger is laid out.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _detectOpenDirection(),
      );
    }
  }

  void _onPopoverChanged() {
    // Keep the last direction while the panel animates out, but start each
    // open from the closed pill until the new direction is measured.
    if (!_popoverController.isOpen) return;
    _directionAttempts = 0;
    if (_openAbove != null) setState(() => _openAbove = null);
    // The panel is laid out in the overlay after this frame; measure then.
    WidgetsBinding.instance.addPostFrameCallback((_) => _detectOpenDirection());
  }

  void _detectOpenDirection() {
    if (!mounted || !_popoverController.isOpen) return;
    // A select with no rows (the mobile dialog keeps this list empty) has no
    // panel to measure; leave the closed shape rather than retrying forever.
    if (widget.options.isEmpty) return;
    final trigger = _triggerKey.currentContext?.findRenderObject();
    final panel = _panelRenderObject(_firstOptionKey.currentContext);
    if (trigger is! RenderBox ||
        panel is! RenderBox ||
        !trigger.hasSize ||
        !panel.hasSize) {
      // The overlay may not be laid out on the first frame; try again for a
      // few frames, then fall back to the closed layout.
      if (_directionAttempts >= 10) return;
      _directionAttempts++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _detectOpenDirection();
      });
      return;
    }
    _directionAttempts = 0;
    // The panel's own top, not the first row's, stays reliable when a long
    // list scrolls the selected option into view.
    final triggerTop = trigger.localToGlobal(Offset.zero).dy;
    final panelTop = panel.localToGlobal(Offset.zero).dy;
    final above = panelTop < triggerTop;
    final height = trigger.size.height;
    if (above != _openAbove || height != _triggerHeight) {
      setState(() {
        _openAbove = above;
        _triggerHeight = height;
      });
    }
  }

  /// Nearest [ShadDecorator] ancestor of the menu's first option, i.e. the
  /// open panel itself.
  RenderObject? _panelRenderObject(BuildContext? context) {
    if (context == null) return null;
    RenderObject? panel;
    context.visitAncestorElements((element) {
      if (element.widget is ShadDecorator) {
        panel = element.findRenderObject();
        return false;
      }
      return true;
    });
    return panel;
  }

  @override
  void dispose() {
    _popoverController.removeListener(_onPopoverChanged);
    _popoverController.dispose();
    super.dispose();
  }

  void _resetPointerSelection() {
    scheduleMicrotask(() => _pointerSelection = false);
  }

  Future<void> _openMobilePicker() async {
    if (!widget.enabled || _isOpening) return;
    _isOpening = true;
    // The dialog route can rebuild while this select is already deactivated
    // (Skip pops it mid-flight), so its builder must not reach back into the
    // widget or its now-unstable element tree.
    final theme = context.theme;
    final title = widget.dialogTitle ?? 'Select';
    final options = widget.options;
    final labelBuilder = widget.optionLabelBuilder ?? widget.labelBuilder;
    final subtitleBuilder = widget.subtitleBuilder;
    final value = widget.value;
    try {
      final selected = await showMixarDialog<T>(
        context: context,
        builder: (dialogContext) {
          return MixarDialog(
            title: title,
            // Rows are full-bleed bands: they paint and separate edge to edge,
            // with the text inset by their own horizontal padding.
            contentPadding: EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, option) in options.indexed) ...[
                  if (index > 0)
                    MDivider(
                      padding: EdgeInsets.zero,
                      color: theme.colors.border,
                    ),
                  _MobileSelectOption(
                    key: ValueKey(option),
                    label: labelBuilder(option),
                    subtitle: subtitleBuilder?.call(option),
                    leading: widget.optionLeadingBuilder?.call(option),
                    selected: option == value,
                    onPress: () => Navigator.of(dialogContext).pop(option),
                  ),
                ],
              ],
            ),
          );
        },
      );
      if (selected == null || !mounted) return;
      widget.onChanged(selected);
    } finally {
      _isOpening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final override = widget.style;
    if (override != null) {
      return _buildForStyle(effectiveSelectStyle(override));
    }
    return Consumer(
      builder: (context, ref, _) {
        final setting = ref.watch(selectStyleSettingProvider);
        return _buildForStyle(effectiveSelectStyle(setting));
      },
    );
  }

  Widget _buildForStyle(SelectStyleSetting style) {
    final theme = context.theme;
    final minHeight = widget.height ?? theme.style.sizes.height(widget.size);
    final textScaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    final textScale = textScaler.scale(1);
    // Enlarged text trims vertical padding to stay inside the trigger height;
    // reduced text keeps the stock padding so the control does not collapse.
    final paddingStyle = textScale > 1
        ? theme.typography.body.sm.copyWith(
            fontSize: textScaler.scale(theme.typography.body.sm.fontSize ?? 14),
          )
        : theme.typography.body.sm;
    final basePadding = EdgeInsets.symmetric(
      horizontal:
          widget.horizontalPadding ?? mixarFieldHorizontalInset(widget.size),
      vertical: mixarTextControlVerticalPadding(
        minHeight,
        paddingStyle,
        borderWidth: theme.style.borderWidth,
      ),
    );
    final mobile = style == SelectStyleSetting.mobile;
    _popoverController.mobile = mobile;
    // A panel opened under the desktop style has to play its close animation
    // through the same controller; closing it inside build would notify
    // listeners mid-layout.
    if (mobile && _popoverController.isOpen && !_closingForMobile) {
      _closingForMobile = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _closingForMobile = false;
        if (mounted) _popoverController.hide();
      });
    }

    Widget buildOption(T option, {BorderRadius? radius}) {
      final optionLabel = (widget.optionLabelBuilder ?? widget.labelBuilder)(
        option,
      );
      final selectOption = ShadOption<T>(
        value: option,
        // The trigger uses the theme's normal ink; only the open list's active
        // row takes the accent label.
        selectedTextStyle: theme.typography.body.sm.copyWith(
          color: theme.colors.primary,
          fontWeight: FontWeight.w600,
        ),
        // The row draws its own accent check; leave Shad's built-in icon out.
        selectedIcon: const SizedBox.shrink(),
        child: _SelectOptionRow(
          label: optionLabel,
          subtitle: widget.subtitleBuilder?.call(option),
          leading: widget.optionLeadingBuilder?.call(option),
          selected: option == widget.value,
          radius: radius,
        ),
      );
      if (!widget.unfocusAfterPointerSelection) {
        return selectOption;
      }
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _pointerSelection = true,
        onPointerUp: (_) => _resetPointerSelection(),
        onPointerCancel: (_) => _resetPointerSelection(),
        child: selectOption,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final fill = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : null;
        return ListenableBuilder(
          listenable: _popoverController,
          builder: (context, _) {
            final open = _popoverController.isOpen;
            final above = _openAbove ?? false;
            // Wait one frame for the measured direction before reshaping the
            // trigger; until then it keeps its closed pill so nothing flashes.
            final joined = open && _openAbove != null;
            final cap = _triggerHeight == null
                ? theme.style.borderRadius.dialog.topLeft
                : Radius.circular(_triggerHeight! / 2);
            // The open card squares off at the join: trigger above the menu
            // keeps its top cap, trigger below it keeps its bottom cap.
            final radius =
                widget.borderRadius ??
                (joined
                    ? (above
                          ? BorderRadius.vertical(bottom: cap)
                          : BorderRadius.vertical(top: cap))
                    : null);
            // The join padding insets the trigger's content by 1px on each
            // side; take it back out of the select's own padding so the label
            // and chevron do not move when the menu opens.
            EdgeInsets? openSelectPadding;
            if (joined) {
              final left = basePadding.left - theme.style.borderWidth;
              final right = basePadding.right - theme.style.borderWidth;
              openSelectPadding = basePadding.copyWith(
                left: left > 0 ? left : 0,
                right: right > 0 ? right : 0,
              );
            }
            // Rows keep square inner corners; only the menu's outer end
            // follows the panel radius, so a hovered end row stays inside the
            // rounded card.
            final outerInset =
                theme.style.borderRadius.dialog.topLeft.x -
                theme.style.borderWidth;
            final outerCorners = Radius.circular(
              outerInset > 0 ? outerInset : 0,
            );
            BorderRadius optionRadius(int index) {
              final last = widget.options.length - 1;
              if (index == 0 && index == last) {
                return above
                    ? BorderRadius.vertical(top: outerCorners)
                    : BorderRadius.vertical(bottom: outerCorners);
              }
              if (index == 0) {
                return above
                    ? BorderRadius.vertical(top: outerCorners)
                    : BorderRadius.zero;
              }
              if (index == last) {
                return above
                    ? BorderRadius.zero
                    : BorderRadius.vertical(bottom: outerCorners);
              }
              return BorderRadius.zero;
            }

            // The popover theme is global; nest one so this select can round
            // the menu's outer end on whichever side it actually opened.
            final baseShad = ShadTheme.of(context);
            final shadTheme = baseShad.copyWith(
              popoverTheme: baseShad.popoverTheme.copyWith(
                decoration: _popoverDecoration(theme, baseShad, above: above),
              ),
              selectTheme: baseShad.selectTheme.copyWith(
                effects: above
                    ? mixarSelectOpenEffects(alignment: Alignment.bottomCenter)
                    : baseShad.selectTheme.effects,
              ),
            );
            return ShadTheme(
              data: shadTheme,
              child: ConstrainedBox(
                key: _triggerKey,
                constraints: BoxConstraints(minHeight: minHeight),
                child: ShadSelect<T>(
                  initialValue: widget.value,
                  enabled: widget.enabled,
                  placeholder: widget.placeholder,
                  minWidth: fill,
                  padding: openSelectPadding ?? basePadding,
                  popoverController: _popoverController,
                  decoration: _borderDecoration(
                    theme,
                    radius,
                    fill: joined ? theme.colors.card : null,
                    join: joined,
                  ),
                  // Same closed chrome; mobile only replaces the open behavior.
                  onPressed: mobile && widget.enabled
                      ? _openMobilePicker
                      : null,
                  onChanged: mobile
                      ? null
                      : (next) {
                          if (next == null) return;
                          final pointerSelection = _pointerSelection;
                          _pointerSelection = false;
                          widget.onChanged(next);
                          if (pointerSelection &&
                              widget.unfocusAfterPointerSelection) {
                            scheduleMicrotask(() {
                              if (mounted) {
                                FocusManager.instance.primaryFocus?.unfocus();
                              }
                            });
                          }
                        },
                  selectedOptionBuilder: (context, selected) {
                    final leading = widget.optionLeadingBuilder?.call(selected);
                    final span = widget.labelSpanBuilder?.call(selected);
                    final label = span == null
                        ? Text(
                            widget.labelBuilder(selected),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : Text.rich(
                            span,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          );
                    if (leading == null) return label;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        leading,
                        const SizedBox(width: 8),
                        Flexible(child: label),
                      ],
                    );
                  },
                  // Popover options unused when [onPressed] opens the dialog.
                  options: mobile
                      ? const <Widget>[]
                      : [
                          for (final (index, option)
                              in widget.options.indexed) ...[
                            if (index > 0)
                              MDivider(
                                padding: EdgeInsets.zero,
                                color: theme.colors.border,
                              ),
                            SizedBox(
                              key: index == 0 ? _firstOptionKey : null,
                              child: buildOption(
                                option,
                                radius: optionRadius(index),
                              ),
                            ),
                          ],
                        ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Chrome for the open menu: rounded on its outer end, square and strokeless
  /// at the join, so the trigger's border draws the divider.
  ShadDecoration _popoverDecoration(
    MixarThemeData theme,
    ShadThemeData shad, {
    required bool above,
  }) {
    final base = shad.popoverTheme.decoration ?? const ShadDecoration();
    final baseBorder = base.border;
    final edge =
        baseBorder?.bottom ??
        baseBorder?.top ??
        ShadBorderSide(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        );
    final radius = theme.style.borderRadius.dialog.topLeft;
    return base.copyWith(
      border: ShadBorder(
        radius: above
            ? BorderRadius.vertical(top: radius)
            : BorderRadius.vertical(bottom: radius),
        top: above ? edge : ShadBorderSide.none,
        bottom: above ? ShadBorderSide.none : edge,
        left: baseBorder?.left ?? edge,
        right: baseBorder?.right ?? edge,
      ),
    );
  }

  ShadDecoration? _borderDecoration(
    MixarThemeData theme,
    BorderRadiusGeometry? radius, {
    Color? fill,
    bool join = false,
  }) {
    final color = widget.borderColor;
    // The closed trigger needs its own surface: the stage and the settings
    // card behind it are different colours, and a fill-less pill read as a
    // hole in both. The open trigger keeps the card so it joins the panel.
    final surface = fill ?? theme.colors.muted;
    if (color == null && radius == null) {
      return ShadDecoration(color: surface);
    }
    // ShadSelect sizes the popover from the trigger's width minus the trigger
    // decoration's padding, but the popover's 1px border still insets its
    // content. Match the trigger's horizontal padding to that border while
    // open so both boxes end at the same outer edge.
    final joinPadding = join
        ? EdgeInsets.symmetric(horizontal: theme.style.borderWidth)
        : null;
    if (color == null) {
      return ShadDecoration(
        color: surface,
        border: ShadBorder(radius: radius, padding: joinPadding),
        secondaryFocusedBorder: ShadBorder(radius: radius),
      );
    }
    final painted = widget.borderSides;
    ShadBorderSide side(MixarBorderSide side) {
      final draw = painted?.contains(side) ?? true;
      return draw
          ? ShadBorderSide(color: color, width: theme.style.borderWidth)
          : ShadBorderSide.none;
    }

    return ShadDecoration(
      color: surface,
      border: ShadBorder(
        radius: radius,
        padding: joinPadding,
        top: side(MixarBorderSide.top),
        right: side(MixarBorderSide.right),
        bottom: side(MixarBorderSide.bottom),
        left: side(MixarBorderSide.left),
      ),
      // Focus outlines the whole control, whatever the base stroke paints.
      secondaryFocusedBorder: ShadBorder(radius: radius),
    );
  }
}

/// Popover controller shared by both select styles.
///
/// ShadSelect's own Enter/Space shortcuts ask the controller to show the
/// panel; in mobile mode there is no panel (the option list lives in a
/// dialog), so every show request opens that dialog instead. `isOpen` stays
/// false while mobile, which keeps the trigger's closed chrome and stops an
/// empty popover from opening for keyboard users.
class _MixarSelectPopoverController extends ShadPopoverController {
  new({required this.onMobileOpen});

  final VoidCallback onMobileOpen;

  /// Set from the resolved select style on every build.
  bool mobile = false;

  @override
  void show() {
    if (mobile) {
      onMobileOpen();
      return;
    }
    super.show();
  }

  @override
  void toggle() {
    if (mobile) {
      onMobileOpen();
      return;
    }
    super.toggle();
  }
}
