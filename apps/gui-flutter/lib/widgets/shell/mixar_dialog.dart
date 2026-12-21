import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/header_safe_dialog_route.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Narrow width → bottom-anchored sheet; otherwise centered dialog.
const mixarDialogBreakpoint = 768.0;

/// Dimming behind every Mixar dialog, on the body only.
///
/// The same 50% black the drawers paint. It stops at [kAppHeaderHeight] so the
/// titlebar keeps its normal card colour while a dialog is open; the dialog
/// still gets a transparent full-window barrier for outside presses.
const kMixarDialogScrimColor = Color(0x80000000);

/// End inset shared by the dialog's close button and its action footer.
///
/// The close control is a circular 32px [MixarSize.sm] button (the default
/// size) around a 20px glyph: the glyph sits 6px inside the circle, so
/// positioning the circle 10px from the card edge puts the icon box 16px from
/// it. The action footer uses the same 16 so its pills end on the close
/// button's column instead of a wider one of their own.
const mixarDialogCloseInset = 16.0;

class MixarDialogAction<T> {
  const new({
    required this.label,
    required this.value,
    this.variant = MixarButtonVariant.primary,
  });

  final String label;
  final T value;
  final MixarButtonVariant variant;
}

/// Standard cancel + dialog-specific confirm pair for [MixarDialog.actions].
///
/// Keeps the cancel button and button order in one place; callers pass only
/// their confirm action. Pass [cancelEnabled] false while a dialog is busy.
List<Widget> mixarDialogActions({
  required BuildContext context,
  required String cancelLabel,
  required Widget confirm,
  bool cancelEnabled = true,
}) {
  return [
    AppButton(
      variant: MixarButtonVariant.outline,
      onPress: cancelEnabled ? () => Navigator.of(context).pop() : null,
      child: Text(cancelLabel),
    ),
    confirm,
  ];
}

/// Shared dialog surface: one framed card, a title band, full-bleed rules, an
/// optional content area, and an optional actions footer.
///
/// Bodies compose this widget instead of drawing their own titles, padding or
/// frames, so every dialog in the app shares the same chrome. Content is padded
/// by [contentPadding]; pass [EdgeInsets.zero] for full-bleed section lists.
/// Action buttons sit in a footer below a rule and are trailing-aligned, ending
/// on [mixarDialogCloseInset] like the close button above them.
class MixarDialog extends StatelessWidget {
  const new({
    this.title,
    super.key,
    this.description,
    this.child,
    this.actions = const [],
    this.contentPadding = const EdgeInsets.symmetric(
      horizontal: 24,
      vertical: 16,
    ),
    this.actionsPadding = const EdgeInsetsDirectional.fromSTEB(
      // Start matches the content column; end sits on the close button's
      // column so the last pill lines up with the X.
      24,
      12,
      mixarDialogCloseInset,
      16,
    ),
  });

  final String? title;

  /// Muted line under the title. Omit for a title-only header.
  final String? description;

  /// Dialog body. Omit for a message-only dialog (confirmations).
  final Widget? child;

  final List<Widget> actions;
  final EdgeInsetsGeometry contentPadding;
  final EdgeInsetsGeometry actionsPadding;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // Shared with the shell so header and footer rules cannot paint over the
    // rounded card.
    final radius = theme.style.borderRadius.dialog;

    Widget rule() => SizedBox(
      width: double.infinity,
      height: theme.style.borderWidth,
      child: ColoredBox(color: theme.colors.border),
    );

    return DecoratedBox(
      // Foreground: dialog content runs full-bleed, so the shell's border would
      // otherwise be covered by the card bands.
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // End inset leaves room for the shell's close button.
            if (title case final title?) ...[
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 56, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      title,
                      style: theme.typography.body.md.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (description case final description?)
                      Text(
                        description,
                        style: theme.typography.body.sm.copyWith(
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              rule(),
            ],
            if (child case final child?)
              Padding(padding: contentPadding, child: child),
            if (actions.isNotEmpty) ...[
              // A message-only dialog already ends with the header rule.
              if (child != null) rule(),
              Padding(
                padding: actionsPadding,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: actions,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

bool _isCompactDialog(BuildContext context) =>
    MediaQuery.sizeOf(context).width < mixarDialogBreakpoint;

BoxConstraints _mixarDialogConstraints(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < mixarDialogBreakpoint) {
    return BoxConstraints(minWidth: size.width, maxWidth: size.width);
  }
  return const BoxConstraints(maxWidth: 512);
}

ShadDialog _mixarDialogShell({
  required BuildContext context,
  required Widget child,
}) {
  final theme = context.theme;
  // The shared header sits in the 16px top inset with body.md (16px / height
  // 1.5 → 24). Center the larger close button on that title band.
  const titleInset = 16.0;
  const titleLineHeight = 24.0;
  final closeSize = theme.style.sizes.height(MixarSize.sm);
  const closeIconSize = 20.0;
  final closeTop = titleInset + titleLineHeight / 2 - closeSize / 2;
  return ShadDialog(
    padding: EdgeInsets.zero,
    // Tall form/picker bodies (collections, pads, selects) must scroll.
    scrollable: true,
    backgroundColor: theme.colors.card,
    radius: theme.style.borderRadius.dialog,
    border: Border.all(
      color: theme.colors.border,
      width: theme.style.borderWidth,
    ),
    shadows: const [],
    constraints: _mixarDialogConstraints(context),
    alignment: _isCompactDialog(context)
        ? Alignment.bottomCenter
        : Alignment.center,
    removeBorderRadiusWhenTiny: false,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    closeIcon: AppButton.icon(
      variant: MixarButtonVariant.ghost,
      size: MixarSize.sm,
      semanticsLabel: 'Close',
      onPress: () => Navigator.of(context).pop(),
      child: const Icon(LucideIcons.x, size: closeIconSize),
    ),
    closeIconPosition: ShadPosition.directional(
      top: closeTop,
      end: mixarDialogCloseInset - (closeSize - closeIconSize) / 2,
      textDirection: Directionality.of(context),
    ),
    child: child,
  );
}

/// The dialog page: body-only dimming under the card.
///
/// The route installs no full-window barrier, so this is the page's own
/// backdrop and outside-press target. It starts below the titlebar, which
/// stays at its normal card colour and keeps receiving clicks.
class _MixarDialogBackdrop extends StatelessWidget {
  const new({required this.onDismiss, required this.child});

  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        HeaderSafeBarrier(onDismiss: onDismiss, label: 'Close dialog'),
        child,
      ],
    );
  }
}

Widget _mixarDialogTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
  return FadeTransition(
    opacity: curved,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
      child: child,
    ),
  );
}

Future<T?> _pushMixarDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    HeaderSafeDialogRoute<T>(
      barrierLabel: 'Close dialog',
      transitionBuilder: _mixarDialogTransition,
      pageBuilder: (modalContext, _, _) => _MixarDialogBackdrop(
        onDismiss: () => Navigator.of(modalContext).maybePop(),
        child: builder(modalContext),
      ),
    ),
  );
}

/// Confirmation with title, optional body and in-flow actions.
Future<T?> showMixarConfirm<T>({
  required BuildContext context,
  required String title,
  required List<MixarDialogAction<T>> actions,
  String? body,
}) {
  assert(actions.isNotEmpty, 'showMixarConfirm requires at least one action');
  return _pushMixarDialog<T>(
    context: context,
    builder: (modalContext) => _mixarDialogShell(
      context: modalContext,
      child: MixarDialog(
        title: title,
        description: body,
        actions: [
          for (final action in actions)
            AppButton(
              mainAxisSize: MainAxisSize.min,
              variant: action.variant,
              onPress: () => Navigator.of(modalContext).pop(action.value),
              child: Text(action.label),
            ),
        ],
      ),
    ),
  );
}

/// Content-owned dialog (forms / pickers). The builder returns a [MixarDialog].
Future<T?> showMixarDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return _pushMixarDialog<T>(
    context: context,
    builder: (modalContext) =>
        _mixarDialogShell(context: modalContext, child: builder(modalContext)),
  );
}
