import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/header_safe_dialog_route.dart';
import 'package:gui_flutter/widgets/shell/mixar_icon_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

export 'package:gui_flutter/widgets/shell/header_safe_dialog_route.dart'
    show kMixarDialogScrimColor;

/// Narrow width → bottom-anchored sheet; otherwise centered dialog.
const mixarDialogBreakpoint = 768.0;

/// Floating surface shadow shared by dialogs and toasts.
const List<BoxShadow> kMixarFloatingShadow = [
  BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8)),
];

/// End inset shared by the dialog's close button and its action footer.
///
/// The close control is a circular 36px [MixarSize.md] button around a 20px
/// glyph: the glyph sits 8px inside the circle, so positioning the circle 16px
/// from the card edge puts the icon box 24px from it. The action footer uses
/// the same 24 so its pills end on the close button's column instead of a
/// wider one of their own.
const mixarDialogCloseInset = 24.0;

/// Dialog width tiers.
enum MixarDialogSize { question, small, large }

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
/// Action buttons sit in a fixed footer below a rule and are trailing-aligned,
/// ending on [mixarDialogCloseInset] like the close button above them.
class MixarDialog extends StatefulWidget {
  const new({
    this.title,
    super.key,
    this.description,
    this.child,
    this.actions = const [],
    this.error,
    this.closeEnabled = true,
    this.onSubmit,
    this.contentPadding,
    this.autofocusClose = false,
  });

  final String? title;

  /// Muted line under the title. Omit for a title-only header.
  final String? description;

  /// Dialog body. Omit for a message-only dialog (confirmations).
  final Widget? child;

  final List<Widget> actions;

  /// Error shown above the action buttons, with no field of its own.
  final Widget? error;

  /// Whether the close button and Escape/scrim dismissal work.
  final bool closeEnabled;

  /// What Enter does: the main button's action, or null while it is off.
  final VoidCallback? onSubmit;

  final EdgeInsetsGeometry? contentPadding;

  /// Whether initial focus goes to the close button instead of the first
  /// focusable control. Used when no safe (non-destructive) action may take
  /// initial focus.
  final bool autofocusClose;

  @override
  State<MixarDialog> createState() => _MixarDialogState();
}

class _MixarDialogMetrics extends InheritedWidget {
  const new({
    required this.compact,
    required this.fullHeight,
    required this.windowHeight,
    required this.maxHeight,
    required super.child,
  });

  final bool compact;
  final bool fullHeight;
  final double windowHeight;
  final double maxHeight;

  static _MixarDialogMetrics? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_MixarDialogMetrics>();
  }

  @override
  bool updateShouldNotify(_MixarDialogMetrics oldWidget) =>
      compact != oldWidget.compact ||
      fullHeight != oldWidget.fullHeight ||
      windowHeight != oldWidget.windowHeight ||
      maxHeight != oldWidget.maxHeight;
}

class _MixarDialogState extends State<MixarDialog> {
  final _scrollController = ScrollController();
  final _focusScopeNode = FocusScopeNode(debugLabel: 'MixarDialog');
  final _keyFocusNode = FocusNode(debugLabel: 'MixarDialog keys');
  final _closeFocusNode = FocusNode(debugLabel: 'MixarDialog close');
  double _extentAfter = 0;
  bool _metricsScheduled = false;

  @override
  void initState() {
    super.initState();
    _focusScopeNode.traversalEdgeBehavior = TraversalEdgeBehavior.closedLoop;
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Runs after any autofocus child has claimed focus; only then pick the
      // initial control (or the key handler itself for a bare message).
      scheduleMicrotask(_requestInitialFocus);
    });
  }

  @override
  void didUpdateWidget(covariant MixarDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != null && widget.child == null) {
      _extentAfter = 0;
    }
    _scheduleMetricsUpdate();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _focusScopeNode.dispose();
    _keyFocusNode.dispose();
    _closeFocusNode.dispose();
    super.dispose();
  }

  void _requestInitialFocus() {
    if (!mounted || _focusScopeNode.hasFocus) {
      return;
    }
    if (widget.autofocusClose) {
      if (widget.closeEnabled) {
        _closeFocusNode.requestFocus();
      } else {
        _keyFocusNode.requestFocus();
      }
      return;
    }
    final candidates = _focusScopeNode.traversalDescendants
        .where(
          (node) =>
              node != _keyFocusNode &&
              node != _closeFocusNode &&
              node.canRequestFocus &&
              !node.skipTraversal,
        )
        .toList();
    if (candidates.isNotEmpty) {
      candidates.first.requestFocus();
      return;
    }
    _keyFocusNode.requestFocus();
  }

  void _onScroll() {
    final after = _scrollController.hasClients
        ? _scrollController.position.extentAfter
        : 0.0;
    _setExtentAfter(after);
  }

  void _setExtentAfter(double after) {
    if (!mounted) {
      return;
    }
    final next = after > 0 ? after : 0.0;
    if (next == _extentAfter) {
      return;
    }
    setState(() => _extentAfter = next);
  }

  void _scheduleMetricsUpdate() {
    if (_metricsScheduled) {
      return;
    }
    _metricsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _metricsScheduled = false;
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      _setExtentAfter(_scrollController.position.extentAfter);
    });
  }

  bool _isMultilineFieldFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) {
      return false;
    }
    final editable =
        focusContext.findAncestorWidgetOfExactType<EditableText>() ??
        (focusContext.widget is EditableText
            ? focusContext.widget as EditableText
            : null);
    if (editable == null) {
      return false;
    }
    return editable.maxLines != 1;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    final submit = widget.onSubmit;
    if (submit == null || _isMultilineFieldFocused()) {
      return KeyEventResult.ignored;
    }
    submit();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final metrics = _MixarDialogMetrics.maybeOf(context);
    final compact =
        metrics?.compact ??
        MediaQuery.sizeOf(context).width < mixarDialogBreakpoint;
    final fullHeight = metrics?.fullHeight ?? false;
    final windowHeight =
        metrics?.windowHeight ?? MediaQuery.sizeOf(context).height;
    final maxDialogHeight = metrics?.maxHeight ?? windowHeight * 0.8;
    final side = compact ? 16.0 : 24.0;
    final baseRadius = theme.style.borderRadius.dialog;
    final radius = compact
        ? BorderRadius.vertical(top: Radius.circular(baseRadius.topLeft.x))
        : baseRadius;
    final borderWidth = theme.style.borderWidth;

    final titleStyle = theme.typography.display.xl.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.2,
      color: theme.colors.foreground,
    );
    final descriptionStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final titleLineHeight =
        textScaler.scale(titleStyle.fontSize ?? 20) *
        (titleStyle.height ?? 1.2);
    final descriptionLineHeight =
        textScaler.scale(descriptionStyle.fontSize ?? 14) *
        (descriptionStyle.height ?? 1.25);

    const headerInset = 24.0;
    const closeIconSize = 20.0;
    final closeSize = compact
        ? theme.style.sizes.height(MixarSize.xl)
        : theme.style.sizes.height(MixarSize.md);
    final firstLineHeight = widget.title != null
        ? titleLineHeight
        : (widget.description != null
              ? descriptionLineHeight
              : titleLineHeight);
    final closeTop = headerInset + firstLineHeight / 2 - closeSize / 2;
    final closeEndInset = side - (closeSize - closeIconSize) / 2;
    final titleEndReserve = closeEndInset + closeSize + (compact ? 24 : 16);

    final hasTitleBand = widget.title != null || widget.description != null;
    final hasChild = widget.child != null;
    final hasActions = widget.actions.isNotEmpty;
    final hasError = widget.error != null;
    final showFooterRule = hasActions && _extentAfter > 0;
    final bodyPadding =
        widget.contentPadding ??
        EdgeInsets.fromLTRB(side, 16, side, (hasActions || hasError) ? 0 : 24);

    if (hasChild) {
      _scheduleMetricsUpdate();
    }

    Widget rule({Key? key}) => SizedBox(
      key: key,
      width: double.infinity,
      height: borderWidth,
      child: ColoredBox(color: theme.colors.border),
    );

    final closeButton = AppButton.icon(
      variant: MixarButtonVariant.ghost,
      size: compact ? MixarSize.xl : MixarSize.md,
      semanticsLabel: 'Close',
      focusNode: _closeFocusNode,
      onPress: widget.closeEnabled
          ? () => Navigator.of(context).maybePop()
          : null,
      child: const Icon(LucideIcons.x, size: closeIconSize),
    );

    const titleMaxLines = 2;
    const descriptionMaxLines = 3;
    final header = Stack(
      children: [
        if (hasTitleBand)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              side,
              headerInset,
              titleEndReserve,
              headerInset,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                if (widget.title case final title?)
                  Text(
                    title,
                    style: titleStyle,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (widget.description case final description?)
                  Text(
                    description,
                    style: descriptionStyle,
                    maxLines: descriptionMaxLines,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          )
        else
          // A bare dialog still leaves the close button its own top band.
          SizedBox(height: closeTop * 2 + closeSize),
        PositionedDirectional(
          top: closeTop,
          end: closeEndInset,
          child: closeButton,
        ),
      ],
    );

    final actionsPadding = compact
        ? const EdgeInsets.fromLTRB(16, 24, 16, 16)
        : const EdgeInsets.fromLTRB(24, 24, 24, 24);
    final actionButtonHeight = compact
        ? 48.0
        : theme.style.sizes.height(MixarSize.md);
    final titleBlockHeight = widget.title != null
        ? titleMaxLines * titleLineHeight
        : 0.0;
    final descriptionBlockHeight = widget.description != null
        ? descriptionMaxLines * descriptionLineHeight
        : 0.0;
    final titleDescriptionGap =
        widget.title != null && widget.description != null ? 4.0 : 0.0;
    final headerBandHeight = hasTitleBand
        ? headerInset +
              titleBlockHeight +
              titleDescriptionGap +
              descriptionBlockHeight +
              headerInset
        : closeTop * 2 + closeSize;
    final footerHeight =
        (hasActions ? actionsPadding.vertical + actionButtonHeight : 0.0) +
        (hasError && !hasActions ? (compact ? 16.0 : 24.0) : 0.0);
    final errorMaxHeight = math.max<double>(
      0,
      math.min<double>(
        200,
        maxDialogHeight - headerBandHeight - footerHeight - (hasError ? 16 : 0),
      ),
    );

    Widget dialogAction(Widget action) {
      final fitted = action is AppButton && action.child is! Icon
          ? AppButton(
              key: action.key,
              variant: action.variant,
              size: action.size,
              selected: action.selected,
              mainAxisSize: MainAxisSize.min,
              semanticsLabel: action.semanticsLabel,
              onPress: action.onPress,
              onSecondaryPress: action.onSecondaryPress,
              padding: action.padding,
              backgroundColor: action.backgroundColor,
              borderRadius: action.borderRadius,
              pressHeight: action.pressHeight,
              focusNode: action.focusNode,
              autofocus: action.autofocus,
              shrinkContent: true,
              child: action.child,
            )
          : action;
      return DefaultTextStyle.merge(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: fitted,
      );
    }

    Widget buildActions() {
      if (compact) {
        return Row(
          spacing: 8,
          children: [
            for (final action in widget.actions)
              Expanded(
                child: SizedBox(height: 48, child: dialogAction(action)),
              ),
          ],
        );
      }
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: 8,
        children: [
          for (final action in widget.actions)
            Flexible(child: dialogAction(action)),
        ],
      );
    }

    final dialog = PopScope(
      canPop: widget.closeEnabled,
      child: FocusScope(
        node: _focusScopeNode,
        child: Focus(
          focusNode: _keyFocusNode,
          canRequestFocus: true,
          skipTraversal: true,
          onKeyEvent: _onKeyEvent,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: theme.colors.border,
                width: borderWidth,
              ),
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  header,
                  if (widget.child case final child?)
                    Flexible(
                      fit: fullHeight ? FlexFit.tight : FlexFit.loose,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        child: Padding(padding: bodyPadding, child: child),
                      ),
                    )
                  else if (fullHeight)
                    const Flexible(
                      fit: FlexFit.tight,
                      child: SizedBox.shrink(),
                    ),
                  if (widget.error case final error?)
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 16, side, 0),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: errorMaxHeight),
                        child: SingleChildScrollView(
                          primary: false,
                          child: error,
                        ),
                      ),
                    ),
                  if (hasActions) ...[
                    if (showFooterRule)
                      rule(key: const Key('dialog-footer-rule')),
                    Padding(padding: actionsPadding, child: buildActions()),
                  ] else if (widget.error != null)
                    SizedBox(height: compact ? 16 : 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Keep the root widget type stable across the breakpoint so resizing does
    // not rebuild the dialog subtree and drop focus, scroll or field state.
    return MixarToastClearance(
      insets: compact && hasActions
          ? const EdgeInsets.only(bottom: 80)
          : EdgeInsets.zero,
      child: dialog,
    );
  }
}

double _dialogWidth(MixarDialogSize size) => switch (size) {
  MixarDialogSize.question => 400,
  MixarDialogSize.small => 480,
  MixarDialogSize.large => 880,
};

BoxConstraints _mixarDialogConstraints(Size window, MixarDialogSize size) {
  if (window.width < mixarDialogBreakpoint) {
    final maxHeight = math.max<double>(0, window.height - 48);
    if (size == MixarDialogSize.large) {
      return BoxConstraints.tightFor(width: window.width, height: maxHeight);
    }
    return BoxConstraints(
      minWidth: window.width,
      maxWidth: window.width,
      maxHeight: maxHeight,
    );
  }
  final width = math.min(
    _dialogWidth(size),
    math.max<double>(0, window.width - 48),
  );
  return BoxConstraints(
    minWidth: width,
    maxWidth: width,
    maxHeight: window.height * 0.8,
  );
}

ShadDialog _mixarDialogShell({
  required BuildContext context,
  required Size window,
  required MixarDialogSize size,
  required Widget child,
}) {
  final theme = context.theme;
  final compact = window.width < mixarDialogBreakpoint;
  final baseRadius = theme.style.borderRadius.dialog;
  final radius = compact
      ? BorderRadius.vertical(top: Radius.circular(baseRadius.topLeft.x))
      : baseRadius;
  final constraints = _mixarDialogConstraints(window, size);
  return ShadDialog(
    padding: EdgeInsets.zero,
    scrollable: false,
    backgroundColor: theme.colors.card,
    radius: radius,
    border: Border.all(
      color: theme.colors.border,
      width: theme.style.borderWidth,
    ),
    shadows: kMixarFloatingShadow,
    constraints: constraints,
    alignment: compact ? Alignment.bottomCenter : Alignment.center,
    removeBorderRadiusWhenTiny: false,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    closeIcon: const SizedBox.shrink(),
    child: ConstrainedBox(constraints: constraints, child: child),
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

class _MixarDialogPage extends StatelessWidget {
  const new({required this.builder, required this.size});

  final WidgetBuilder builder;
  final MixarDialogSize size;

  @override
  Widget build(BuildContext context) {
    final animation =
        ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          Navigator.of(context).maybePop();
        },
      },
      child: _MixarDialogBackdrop(
        onDismiss: () => Navigator.of(context).maybePop(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final window = constraints.biggest;
            final compact = window.width < mixarDialogBreakpoint;
            final dialogConstraints = _mixarDialogConstraints(window, size);
            final dialog = _MixarDialogMetrics(
              compact: compact,
              fullHeight: compact && size == MixarDialogSize.large,
              windowHeight: window.height,
              maxHeight: dialogConstraints.maxHeight,
              child: _mixarDialogShell(
                context: context,
                window: window,
                size: size,
                child: builder(context),
              ),
            );
            return _MixarDialogTransition(
              animation: animation,
              compact: compact,
              reduceMotion: reduceMotion,
              child: dialog,
            );
          },
        ),
      ),
    );
  }
}

class _MixarDialogTransition extends StatelessWidget {
  const new({
    required this.animation,
    required this.compact,
    required this.reduceMotion,
    required this.child,
  });

  final Animation<double> animation;
  final bool compact;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    if (reduceMotion) {
      return FadeTransition(opacity: curved, child: child);
    }
    final scale = compact
        ? const AlwaysStoppedAnimation<double>(1)
        : Tween<double>(begin: 0.96, end: 1).animate(curved);
    final slide = compact
        ? Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved)
        : const AlwaysStoppedAnimation<Offset>(Offset.zero);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: scale,
        child: SlideTransition(position: slide, child: child),
      ),
    );
  }
}

Widget _identityRouteTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) => child;

Future<T?> _pushMixarDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required MixarDialogSize size,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    HeaderSafeDialogRoute<T>(
      barrierLabel: 'Close dialog',
      transitionBuilder: _identityRouteTransition,
      pageBuilder: (modalContext, _, _) =>
          _MixarDialogPage(builder: builder, size: size),
    ),
  );
}

/// Confirmation with title, optional body or Removed/Stays rows, and in-flow
/// actions.
Future<T?> showMixarConfirm<T>({
  required BuildContext context,
  required String title,
  required List<MixarDialogAction<T>> actions,
  String? body,
  String? removed,
  String? stays,
}) {
  assert(actions.isNotEmpty, 'showMixarConfirm requires at least one action');
  final l10n = AppLocalizations.of(context)!;
  final mainAction = () {
    for (final action in actions) {
      if (action.variant == MixarButtonVariant.primary) {
        return action;
      }
    }
    for (final action in actions) {
      if (action.variant == MixarButtonVariant.destructive) {
        return action;
      }
    }
    return actions.last;
  }();
  final hasDestructive = actions.any(
    (action) => action.variant == MixarButtonVariant.destructive,
  );
  var autofocusIndex = -1;
  if (hasDestructive) {
    autofocusIndex = actions.indexWhere(
      (action) => action.variant == MixarButtonVariant.outline,
    );
    if (autofocusIndex < 0) {
      autofocusIndex = actions.indexWhere(
        (action) => action.variant != MixarButtonVariant.destructive,
      );
    }
  } else {
    autofocusIndex = actions.indexOf(mainAction);
  }
  final outcomeRows = <Widget>[
    if (removed != null)
      MixarIconRow(
        icon: LucideIcons.trash2,
        heading: l10n.dialogRemoved,
        text: removed,
      ),
    if (stays != null)
      MixarIconRow(
        icon: LucideIcons.shieldCheck,
        heading: l10n.dialogStays,
        text: stays,
      ),
  ];
  final hasOutcomeRows = outcomeRows.isNotEmpty;
  return _pushMixarDialog<T>(
    context: context,
    size: MixarDialogSize.question,
    builder: (modalContext) => MixarDialog(
      title: title,
      description: hasOutcomeRows ? null : body,
      // A destructive choice is never the Enter fallback: its focus starts on
      // Cancel, so stray focus outside the buttons must not confirm it.
      onSubmit: mainAction.variant == MixarButtonVariant.destructive
          ? null
          : () => Navigator.of(modalContext).pop(mainAction.value),
      // With no non-destructive action to focus, fall back to the close
      // control rather than letting initial focus land on a destructive one.
      autofocusClose: hasDestructive && autofocusIndex < 0,
      actions: [
        for (final (index, action) in actions.indexed)
          AppButton(
            mainAxisSize: MainAxisSize.min,
            variant: action.variant,
            autofocus: index == autofocusIndex,
            onPress: () => Navigator.of(modalContext).pop(action.value),
            child: Text(action.label),
          ),
      ],
      child: hasOutcomeRows
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: outcomeRows,
            )
          : null,
    ),
  );
}

/// Content-owned dialog (forms / pickers). The builder returns a [MixarDialog].
Future<T?> showMixarDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  MixarDialogSize size = MixarDialogSize.small,
}) {
  return _pushMixarDialog<T>(context: context, size: size, builder: builder);
}
