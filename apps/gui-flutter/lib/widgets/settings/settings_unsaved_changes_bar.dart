import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/settings/settings_row_control.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Key on the floating unsaved changes bar.
const kSettingsUnsavedChangesBarKey = ValueKey('settings-unsaved-changes-bar');

/// Distance the bar floats above the bottom of the content pane.
const double kSettingsUnsavedBarBottomInset = 20;

/// Extra bottom space the content gets while the bar is shown, so the bar
/// never covers the last setting. The page raises this if the bar measures
/// taller (for example a stacked bar with the restart note at 1.3 text scale).
const double kSettingsUnsavedBarContentInset = 100;

/// Gap kept between the last content and the floating bar.
const double kSettingsUnsavedBarContentGap = 8;

/// Width below which the bar stacks its buttons under the text.
const double kSettingsUnsavedBarStackBreakpoint = 560;

const Duration kSettingsUnsavedBarAnimationDuration = Duration(
  milliseconds: 200,
);

/// Floating unsaved-changes bar: count/warning on the left, Discard and Save
/// on the right. Slides in and out in 200ms (instantly under reduced motion)
/// and is a live region so screen readers announce it when it appears.
class SettingsUnsavedChangesBar extends StatefulWidget {
  const new({
    required this.visible,
    required this.count,
    required this.restartsEngine,
    required this.busy,
    required this.onDiscard,
    required this.onSave,
    super.key,
  });

  /// Whether the draft is dirty; false plays the exit slide and unmounts.
  final bool visible;
  final int count;

  /// Whether Save will restart the audio engine.
  final bool restartsEngine;

  /// While saving, both buttons are disabled and Save reads "Saving…".
  final bool busy;
  final VoidCallback onDiscard;
  final VoidCallback onSave;

  @override
  State<SettingsUnsavedChangesBar> createState() =>
      _SettingsUnsavedChangesBarState();
}

class _SettingsUnsavedChangesBarState extends State<SettingsUnsavedChangesBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(vsync: this);
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _slide,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late bool _mountedChild = widget.visible;

  @override
  void initState() {
    super.initState();
    if (_mountedChild) {
      _slide.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _slide.duration = _duration;
  }

  Duration get _duration =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false
      ? Duration.zero
      : kSettingsUnsavedBarAnimationDuration;

  @override
  void didUpdateWidget(SettingsUnsavedChangesBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible) {
      return;
    }
    _slide.duration = _duration;
    if (widget.visible) {
      final wasMounted = _mountedChild;
      _mountedChild = true;
      if (!wasMounted) {
        _slide.value = 0;
      }
      _slide.forward();
      return;
    }
    _slide.reverse().whenCompleteOrCancel(() {
      if (!mounted || widget.visible) {
        return;
      }
      setState(() => _mountedChild = false);
    });
  }

  @override
  void dispose() {
    _curve.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mountedChild) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      ignoring: !widget.visible,
      child: ExcludeFocus(
        excluding: !widget.visible,
        child: ExcludeSemantics(
          excluding: !widget.visible,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(_curve),
            child: Semantics(
              key: kSettingsUnsavedChangesBarKey,
              container: true,
              liveRegion: true,
              child: _UnsavedChangesBarBody(
                count: widget.count,
                restartsEngine: widget.restartsEngine,
                busy: widget.busy,
                onDiscard: widget.onDiscard,
                onSave: widget.onSave,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnsavedChangesBarBody extends StatelessWidget {
  const new({
    required this.count,
    required this.restartsEngine,
    required this.busy,
    required this.onDiscard,
    required this.onSave,
  });

  final int count;
  final bool restartsEngine;
  final bool busy;
  final VoidCallback onDiscard;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final colors = theme.colors;
    final dark = colors.brightness == Brightness.dark;
    final fill = dark ? MixarZinc.s800 : colors.card;
    final radius = theme.style.borderRadius.pill;
    final countText = l10n.settingsUnsavedChangesCount(count);
    final restartText = l10n.settingsSavingRestartsEngine;
    final discardLabel = l10n.settingsDiscard;
    final saveLabel = busy
        ? l10n.settingsSaving
        : restartsEngine
        ? l10n.settingsSaveAndRestart
        : l10n.settingsSave;
    final buttonSize = settingsButtonSize();
    final verticalPadding = isTouchSettingsHost ? 8.0 : 10.0;

    final textBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          countText,
          style: theme.typography.body.sm.copyWith(
            color: colors.foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (restartsEngine) ...[
          const SizedBox(height: 2),
          Text(
            restartText,
            style: theme.typography.body.xs.copyWith(color: colors.cueOn),
          ),
        ],
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(
          color: colors.border,
          width: theme.style.borderWidth,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth < kSettingsUnsavedBarStackBreakpoint;
            final discard = AppButton(
              variant: .outline,
              size: buttonSize,
              mainAxisSize: stacked ? .max : .min,
              onPress: busy ? null : onDiscard,
              shrinkContent: true,
              child: Text(discardLabel),
            );
            final save = AppButton(
              size: buttonSize,
              mainAxisSize: stacked ? .max : .min,
              onPress: busy ? null : onSave,
              shrinkContent: true,
              child: Text(saveLabel),
            );
            if (stacked) {
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: verticalPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    textBlock,
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: discard),
                        const SizedBox(width: 8),
                        Expanded(child: save),
                      ],
                    ),
                  ],
                ),
              );
            }
            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 20,
                vertical: verticalPadding,
              ),
              child: Row(
                children: [
                  Expanded(child: textBlock),
                  const SizedBox(width: 16),
                  discard,
                  const SizedBox(width: 8),
                  save,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
