import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/app_header.dart';
import 'package:gui_flutter/widgets/shell/mixar_dialog.dart';
import 'package:gui_flutter/widgets/shell/mixar_icon_row.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<void> pumpHome(
    WidgetTester tester,
    Widget home, {
    Locale locale = const Locale('en', 'US'),
    TextDirection textDirection = TextDirection.ltr,
    Size? surfaceSize,
    bool disableAnimations = false,
    double textScale = 1.0,
  }) async {
    if (surfaceSize != null) {
      await tester.binding.setSurfaceSize(surfaceSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }
    final theme = MixarThemeData.dark();
    final appBuilder = mixarMaterialAppBuilder(theme);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        locale: locale,
        localizationsDelegates: mixarTestLocalizationsDelegates,
        supportedLocales: mixarTestSupportedLocales,
        theme: materialUiThemeFromMixar(theme),
        builder: (context, child) {
          final content = Directionality(
            textDirection: textDirection,
            child: appBuilder(context, child),
          );
          if (!disableAnimations && textScale == 1.0) {
            return content;
          }
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
              textScaler: TextScaler.linear(textScale),
            ),
            child: content,
          );
        },
        home: Scaffold(body: home),
      ),
    );
  }

  /// Text surface that opens [show] when tapped, so every dialog test shares
  /// one opener instead of its own Builder/GestureDetector copy.
  Widget openOnTap(Future<void> Function(BuildContext pageContext) show) {
    return Builder(
      builder: (pageContext) => GestureDetector(
        onTap: () => show(pageContext),
        child: const Text('Open'),
      ),
    );
  }

  /// Opener for the placeholder dialog the localization and barrier tests use.
  Widget exportDialogOpener() {
    return openOnTap(
      (context) => showMixarDialog<String?>(
        context: context,
        builder: (_) => const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Export format'),
        ),
      ),
    );
  }

  testWidgets('dialogs dim the body but leave the titlebar bright', (
    tester,
  ) async {
    await pumpHome(tester, exportDialogOpener());

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // The body-only barrier is the dialog's dimming layer; the titlebar is
    // above it and stays clickable.
    final barrier = tester
        .widgetList<ModalBarrier>(find.byType(ModalBarrier))
        .firstWhere((b) => b.color == kMixarDialogScrimColor);
    final rect = tester.getRect(find.byWidget(barrier));
    expect(rect.top, kAppHeaderHeight);
    expect(rect.height, 600 - kAppHeaderHeight);

    // A titlebar press must not dismiss the dialog.
    await tester.tapAt(const Offset(400, 20));
    await tester.pumpAndSettle();
    expect(find.text('Export format'), findsOneWidget);

    // A press on the dimmed body still closes it.
    await tester.tapAt(const Offset(20, 300));
    await tester.pumpAndSettle();
    expect(find.text('Export format'), findsNothing);
  });

  testWidgets('showMixarDialog under pt_BR does not crash', (tester) async {
    await pumpHome(
      tester,
      exportDialogOpener(),
      locale: const Locale('pt', 'BR'),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Export format'), findsOneWidget);
  });

  testWidgets('showMixarDialog builds content without localization crash', (
    tester,
  ) async {
    await pumpHome(tester, exportDialogOpener());

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Export format'), findsOneWidget);
  });

  testWidgets('showMixarConfirm returns chosen action value', (tester) async {
    String? result;
    await pumpHome(
      tester,
      openOnTap((context) async {
        result = await showMixarConfirm<String>(
          context: context,
          title: 'Delete?',
          body: 'Cannot undo.',
          actions: const [
            MixarDialogAction(
              label: 'Cancel',
              value: 'cancel',
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(
              label: 'Delete',
              value: 'delete',
              variant: MixarButtonVariant.destructive,
            ),
          ],
        );
      }),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(result, 'delete');
  });

  testWidgets('confirm shows Removed and Stays rows', (tester) async {
    await pumpHome(
      tester,
      openOnTap(
        (context) => showMixarConfirm<bool>(
          context: context,
          title: 'Delete this collection?',
          body: 'Replaced by the outcome rows.',
          removed: 'Warmup and tracks only it uses',
          stays: 'Other collections and original audio files on disk',
          actions: const [
            MixarDialogAction(
              label: 'Cancel',
              value: false,
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(
              label: 'Delete collection',
              value: true,
              variant: MixarButtonVariant.destructive,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Removed'), findsOneWidget);
    expect(find.text('Warmup and tracks only it uses'), findsOneWidget);
    expect(find.text('Stays'), findsOneWidget);
    expect(
      find.text('Other collections and original audio files on disk'),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons.trash2), findsOneWidget);
    expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);
    expect(find.byType(MixarIconRow), findsNWidgets(2));
    expect(find.text('Replaced by the outcome rows.'), findsNothing);
  });

  testWidgets('showMixarConfirm actions sit below body text', (tester) async {
    await pumpHome(
      tester,
      openOnTap(
        (context) => showMixarConfirm<bool>(
          context: context,
          title: 'Clear stem cache?',
          body:
              'Deletes generated stem files for all tracks. '
              'Original library audio is not touched.',
          actions: const [
            MixarDialogAction(
              label: 'Cancel',
              value: false,
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(
              label: 'Clear',
              value: true,
              variant: MixarButtonVariant.destructive,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final bodyRect = tester.getRect(
      find.text(
        'Deletes generated stem files for all tracks. '
        'Original library audio is not touched.',
      ),
    );
    final cancelRect = tester.getRect(find.text('Cancel'));
    expect(cancelRect.top, greaterThanOrEqualTo(bodyRect.bottom));
  });

  testWidgets('dialog footer ends on the close button column', (tester) async {
    const title =
        'Delete these tracks from every playlist and the library collection?';
    for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
      await pumpHome(
        tester,
        openOnTap(
          (context) => showMixarConfirm<String>(
            context: context,
            title: title,
            actions: const [
              MixarDialogAction(label: 'Delete', value: 'delete'),
              MixarDialogAction(
                label: 'Cancel',
                value: 'cancel',
                variant: MixarButtonVariant.outline,
              ),
            ],
          ),
        ),
        textDirection: direction,
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // The close glyph's box and the footer's last pill must end on the same
      // column, on whichever side the direction puts the close button.
      final rtl = direction == TextDirection.rtl;
      final closeIcon = tester.getRect(find.byIcon(LucideIcons.x));
      final titleRect = tester.getRect(find.text(title));
      final pill = tester.getRect(find.widgetWithText(AppButton, 'Cancel'));
      final card = tester.getRect(find.byType(MixarDialog));

      final closeTrailing = rtl ? closeIcon.left : closeIcon.right;
      final pillTrailing = rtl ? pill.left : pill.right;
      final cardTrailing = rtl ? card.left : card.right;
      final inset = rtl
          ? pillTrailing - cardTrailing
          : cardTrailing - pillTrailing;

      expect(pillTrailing, closeTrailing, reason: '$direction pill vs close');
      expect(
        inset,
        mixarDialogCloseInset,
        reason: '$direction card edge to pill',
      );
      // The header reserves its close-button space on the same side, so a long
      // title wraps clear of the icon instead of running under it.
      expect(
        titleRect.overlaps(closeIcon),
        isFalse,
        reason: '$direction header vs close icon',
      );

      // Dismiss the card so the next pass starts from a clean navigator.
      await tester.tapAt(const Offset(12, 560));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('showMixarDialog scrolls tall content without overflow', (
    tester,
  ) async {
    // Compact viewport so a long column exceeds the dialog height.
    await tester.binding.setSurfaceSize(const Size(400, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await pumpHome(
      tester,
      openOnTap(
        (context) => showMixarDialog<void>(
          context: context,
          builder: (_) => MixarDialog(
            title: 'Tall content',
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [for (var i = 0; i < 40; i++) Text('Row $i')],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Row 0'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Row 39'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Row 39'), findsOneWidget);
  });

  testWidgets('showMixarConfirm barrier dismiss returns null', (tester) async {
    String? result = 'unset';
    await pumpHome(
      tester,
      openOnTap((context) async {
        result = await showMixarConfirm<String>(
          context: context,
          title: 'Hello',
          actions: const [MixarDialogAction(label: 'Ok', value: 'ok')],
        );
      }),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // The body barrier, below the titlebar, is the dismiss target.
    await tester.tapAt(Offset(8, kAppHeaderHeight + 10));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('dialog close icon is larger and centered on the title', (
    tester,
  ) async {
    await pumpHome(
      tester,
      openOnTap(
        (context) => showMixarDialog<void>(
          context: context,
          builder: (_) => const MixarDialog(title: 'Pad mode'),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final closeIcon = tester.widget<Icon>(find.byIcon(LucideIcons.x));
    expect(closeIcon.size, 20);

    final titleRect = tester.getRect(find.text('Pad mode'));
    final closeRect = tester.getRect(find.byIcon(LucideIcons.x));
    expect(
      closeRect.center.dy,
      moreOrLessEquals(titleRect.center.dy, epsilon: 1),
    );
  });

  Widget titledDialogOpener({
    required MixarDialogSize size,
    String title = 'Dialog',
    String? description,
    Widget? child,
    Widget? error,
    List<Widget> Function(BuildContext dialogContext)? actions,
    VoidCallback? onSubmit,
  }) {
    return openOnTap(
      (context) => showMixarDialog<void>(
        context: context,
        size: size,
        builder: (dialogContext) => MixarDialog(
          title: title,
          description: description,
          error: error,
          onSubmit: onSubmit,
          actions: actions?.call(dialogContext) ?? const [],
          child: child,
        ),
      ),
    );
  }

  testWidgets('sizes: question 400, small 480, large 880', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final (size, width) in [
      (MixarDialogSize.question, 400.0),
      (MixarDialogSize.small, 480.0),
      (MixarDialogSize.large, 880.0),
    ]) {
      await pumpHome(
        tester,
        titledDialogOpener(size: size, child: const SizedBox(height: 40)),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(MixarDialog)).width,
        width,
        reason: '$size',
      );
    }
  });

  testWidgets('large keeps 24 at the sides in a 900 wide window', (
    tester,
  ) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.large,
        child: const SizedBox(height: 40),
      ),
      surfaceSize: const Size(900, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(MixarDialog)).width, 852.0);
  });

  testWidgets('large is at most 80% of the window height', (tester) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.large,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i < 60; i++) Text('Line $i')],
        ),
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(MixarDialog)).height,
      lessThanOrEqualTo(640.0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long body scrolls between a fixed title and fixed buttons', (
    tester,
  ) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Long body',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i < 60; i++) Text('Row $i')],
        ),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save'),
          ),
        ],
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final titleBefore = tester.getRect(find.text('Long body'));
    final cancelBefore = tester.getRect(
      find.widgetWithText(AppButton, 'Cancel'),
    );
    expect(find.byKey(const Key('dialog-footer-rule')), findsOneWidget);

    final scroll = find.descendant(
      of: find.byType(MixarDialog),
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(scroll, const Offset(0, -4000));
    await tester.pumpAndSettle();

    final titleAfter = tester.getRect(find.text('Long body'));
    final cancelAfter = tester.getRect(
      find.widgetWithText(AppButton, 'Cancel'),
    );
    expect(titleAfter.top, moreOrLessEquals(titleBefore.top));
    expect(titleAfter.left, moreOrLessEquals(titleBefore.left));
    expect(cancelAfter.top, moreOrLessEquals(cancelBefore.top));
    expect(cancelAfter.left, moreOrLessEquals(cancelBefore.left));
    expect(find.byKey(const Key('dialog-footer-rule')), findsNothing);
  });

  testWidgets('phone: sheet at the bottom, buttons 48 high share the width', (
    tester,
  ) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Phone sheet',
        child: const Text('Body'),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save'),
          ),
        ],
      ),
      surfaceSize: const Size(390, 844),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final sheet = tester.getRect(find.byType(MixarDialog));
    expect(sheet.bottom, 844.0);

    final cancel = tester.getSize(find.widgetWithText(AppButton, 'Cancel'));
    final save = tester.getSize(find.widgetWithText(AppButton, 'Save'));
    expect(cancel.height, 48.0);
    expect(save.height, 48.0);
    expect(cancel.width, moreOrLessEquals(save.width, epsilon: 0.01));
  });

  testWidgets('phone: only the top corners are rounded', (tester) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Phone sheet',
        child: const Text('Body'),
      ),
      surfaceSize: const Size(390, 844),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final clip = tester.widget<ClipRRect>(
      find
          .descendant(
            of: find.byType(MixarDialog),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    final radius = clip.borderRadius as BorderRadius;
    final expected = Radius.circular(
      const MixarBorderRadius().dialog.topLeft.x,
    );
    expect(radius.topLeft, expected);
    expect(radius.topRight, expected);
    expect(radius.bottomLeft, Radius.zero);
    expect(radius.bottomRight, Radius.zero);

    final shellRadius = tester
        .widget<ShadDialog>(find.byType(ShadDialog))
        .radius!;
    expect(shellRadius.topLeft, expected);
    expect(shellRadius.topRight, expected);
    expect(shellRadius.bottomLeft, Radius.zero);
    expect(shellRadius.bottomRight, Radius.zero);
  });

  testWidgets('Enter in a one-line field calls onSubmit; null does nothing', (
    tester,
  ) async {
    var submitted = 0;
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Rename',
        onSubmit: () => submitted++,
        child: const MixarInput(initialValue: 'Hello'),
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MixarInput));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(submitted, 1);

    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Rename',
        child: const MixarInput(initialValue: 'Hello'),
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MixarInput));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byType(MixarDialog), findsOneWidget);
  });

  testWidgets('Enter on a focused button presses only that button', (
    tester,
  ) async {
    var submitted = 0;
    var cancelled = 0;
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Confirm',
        onSubmit: () => submitted++,
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () {
              cancelled++;
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save'),
          ),
        ],
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('Cancel'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(cancelled, 1);
    expect(submitted, 0);
  });

  testWidgets('Tab and Shift+Tab stay inside the dialog', (tester) async {
    final backgroundFocus = FocusNode();
    addTearDown(backgroundFocus.dispose);
    await pumpHome(
      tester,
      Column(
        children: [
          titledDialogOpener(
            size: MixarDialogSize.small,
            title: 'Focus trap',
            child: const MixarInput(initialValue: 'Name'),
            actions: (dialogContext) => [
              AppButton(
                variant: MixarButtonVariant.outline,
                onPress: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              AppButton(
                onPress: () => Navigator.of(dialogContext).pop(),
                child: const Text('Save'),
              ),
            ],
          ),
          TextField(focusNode: backgroundFocus),
        ],
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(backgroundFocus.hasFocus, isFalse, reason: 'Tab $i');
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('MixarDialog keys'),
        reason: 'Tab $i must not land on the invisible key handler',
      );
    }
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(backgroundFocus.hasFocus, isFalse, reason: 'Shift+Tab $i');
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('MixarDialog keys'),
        reason: 'Shift+Tab $i must not land on the invisible key handler',
      );
    }
  });

  testWidgets('Shift+Tab then Enter from Cancel never confirms deletion', (
    tester,
  ) async {
    String? result;
    await pumpHome(
      tester,
      openOnTap((context) async {
        result = await showMixarConfirm<String>(
          context: context,
          title: 'Delete collection?',
          body: 'This removes it from the library.',
          actions: const [
            MixarDialogAction(
              label: 'Cancel',
              value: 'cancel',
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(
              label: 'Delete collection',
              value: 'delete',
              variant: MixarButtonVariant.destructive,
            ),
          ],
        );
      }),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(Focus.of(tester.element(find.text('Cancel'))).hasFocus, isTrue);
    final dialog = tester.widget<MixarDialog>(find.byType(MixarDialog));
    expect(
      dialog.onSubmit,
      isNull,
      reason: 'a destructive fallback must not be bound to Enter',
    );

    for (var i = 0; i < 6; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('MixarDialog keys'),
        reason: 'Shift+Tab $i must not land on the invisible key handler',
      );
    }

    Focus.of(tester.element(find.text('Cancel'))).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('MixarDialog keys'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, isNot('delete'));
    expect(result, isNull, reason: 'Shift+Tab lands on the close button');
    expect(find.byType(MixarDialog), findsNothing);
  });

  testWidgets('Esc closes and focus returns to the button that opened it', (
    tester,
  ) async {
    final openerFocus = FocusNode();
    addTearDown(openerFocus.dispose);
    await pumpHome(
      tester,
      Column(
        children: [
          titledDialogOpener(
            size: MixarDialogSize.small,
            title: 'Esc closes',
            child: const Text('Body'),
          ),
          TextField(focusNode: openerFocus),
        ],
      ),
      surfaceSize: const Size(1280, 800),
    );
    openerFocus.requestFocus();
    await tester.pump();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsNothing);
    expect(openerFocus.hasFocus, isTrue);
  });

  testWidgets('closeEnabled false ignores Esc, scrim press and close button', (
    tester,
  ) async {
    var closeEnabled = false;
    late StateSetter setDialogState;
    await pumpHome(
      tester,
      openOnTap(
        (context) => showMixarDialog<void>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setState) {
              setDialogState = setState;
              return MixarDialog(
                title: 'Working',
                closeEnabled: closeEnabled,
                child: const Text('Do not close'),
              );
            },
          ),
        ),
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    var closeButton = tester.widget<AppButton>(
      find.ancestor(
        of: find.byIcon(LucideIcons.x),
        matching: find.byType(AppButton),
      ),
    );
    expect(closeButton.onPress, isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsOneWidget);

    final barrier = tester
        .widgetList<ModalBarrier>(find.byType(ModalBarrier))
        .firstWhere((barrier) => barrier.color == kMixarDialogScrimColor);
    final barrierRect = tester.getRect(find.byWidget(barrier));
    await tester.tapAt(Offset(barrierRect.center.dx, barrierRect.top + 8));
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.x));
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsOneWidget);

    closeEnabled = true;
    setDialogState(() {});
    await tester.pump();
    closeButton = tester.widget<AppButton>(
      find.ancestor(
        of: find.byIcon(LucideIcons.x),
        matching: find.byType(AppButton),
      ),
    );
    expect(closeButton.onPress, isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MixarDialog), findsNothing);
  });

  testWidgets('resizing from 1280 to 700 with actions keeps text and focus', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Resize',
        child: MixarInput(controller: controller),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save'),
          ),
        ],
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MixarInput));
    await tester.enterText(find.byType(MixarInput), 'Keep this text');
    await tester.pump();
    final before = tester.widget<EditableText>(find.byType(EditableText));
    expect(before.focusNode.hasFocus, isTrue);

    await tester.binding.setSurfaceSize(const Size(700, 800));
    await tester.pumpAndSettle();
    expect(find.text('Keep this text'), findsOneWidget);
    expect(controller.text, 'Keep this text');
    final after = tester.widget<EditableText>(find.byType(EditableText));
    expect(
      after.focusNode.hasFocus,
      isTrue,
      reason: 'crossing the breakpoint keeps focus in the field',
    );
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.getRect(find.byType(MixarDialog)).bottom, 800.0);
  });

  testWidgets('text scale 2 on a phone does not overflow', (tester) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'A long dialog title that has to wrap across several lines',
        description:
            'A description that is also long enough to wrap on a '
            'narrow phone screen at twice the normal text size.',
        child: const Text('Body'),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Delete collection'),
          ),
        ],
      ),
      surfaceSize: const Size(390, 844),
      textScale: 2,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion: no scale or slide', (tester) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Reduced motion',
        child: const Text('Body'),
      ),
      surfaceSize: const Size(1280, 800),
      disableAnimations: true,
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(find.byType(MixarDialog), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byType(MixarDialog),
        matching: find.byType(ScaleTransition),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byType(MixarDialog),
        matching: find.byType(SlideTransition),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byType(MixarDialog),
        matching: find.byType(FadeTransition),
      ),
      findsWidgets,
    );
  });

  testWidgets('initial focus lands on the first field', (tester) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Edit',
        child: const MixarInput(initialValue: ''),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save'),
          ),
        ],
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue);
  });

  testWidgets('initial focus reaches onSubmit without a field', (tester) async {
    var submitted = 0;
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Message',
        onSubmit: () => submitted++,
      ),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(submitted, 1);
  });

  testWidgets('a normal question starts with focus on the main button', (
    tester,
  ) async {
    String? result;
    await pumpHome(
      tester,
      openOnTap((context) async {
        result = await showMixarConfirm<String>(
          context: context,
          title: 'Restart audio?',
          body: 'Changing the deck count restarts audio.',
          actions: const [
            MixarDialogAction(
              label: 'Cancel',
              value: 'cancel',
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(label: 'Restart and apply', value: 'apply'),
          ],
        );
      }),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Restart and apply'))).hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, 'apply');
  });

  testWidgets('a destructive question starts with focus on Cancel', (
    tester,
  ) async {
    String? result;
    await pumpHome(
      tester,
      openOnTap((context) async {
        result = await showMixarConfirm<String>(
          context: context,
          title: 'Delete collection?',
          body: 'This removes it from the library.',
          actions: const [
            MixarDialogAction(
              label: 'Cancel',
              value: 'cancel',
              variant: MixarButtonVariant.outline,
            ),
            MixarDialogAction(
              label: 'Delete collection',
              value: 'delete',
              variant: MixarButtonVariant.destructive,
            ),
          ],
        );
      }),
      surfaceSize: const Size(1280, 800),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Cancel'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, 'cancel');
    expect(find.byType(MixarDialog), findsNothing);
  });

  testWidgets(
    'destructive-only confirm focuses close and Enter never confirms',
    (tester) async {
      String? result = 'unset';
      await pumpHome(
        tester,
        openOnTap((context) async {
          result = await showMixarConfirm<String>(
            context: context,
            title: 'Delete everything?',
            body: 'There is no other action.',
            actions: const [
              MixarDialogAction(
                label: 'Delete everything',
                value: 'delete',
                variant: MixarButtonVariant.destructive,
              ),
            ],
          );
        }),
        surfaceSize: const Size(1280, 800),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final dialog = tester.widget<MixarDialog>(find.byType(MixarDialog));
      expect(dialog.onSubmit, isNull);
      expect(
        Focus.of(tester.element(find.byIcon(LucideIcons.x))).hasFocus,
        isTrue,
        reason: 'the close control takes the fallback focus',
      );
      expect(
        Focus.of(tester.element(find.text('Delete everything'))).hasFocus,
        isFalse,
        reason: 'the destructive button is not the Enter fallback',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(result, isNot('delete'));
      expect(result, isNull, reason: 'Enter closes without confirming');
      expect(find.byType(MixarDialog), findsNothing);
    },
  );

  testWidgets('long title and error keep buttons visible at normal scale', (
    tester,
  ) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: List.filled(
          12,
          'A very long dialog title that keeps going',
        ).join(' '),
        description: List.filled(
          12,
          'A very long description that keeps going',
        ).join(' '),
        error: Text(List.filled(30, 'A long error detail line').join('\n')),
        child: const Text('Body'),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save'),
          ),
        ],
      ),
      surfaceSize: const Size(390, 844),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final dialog = tester.getRect(find.byType(MixarDialog));
    final cancel = tester.getRect(find.widgetWithText(AppButton, 'Cancel'));
    final save = tester.getRect(find.widgetWithText(AppButton, 'Save'));
    expect(cancel.bottom, lessThanOrEqualTo(dialog.bottom));
    expect(save.bottom, lessThanOrEqualTo(dialog.bottom));
    expect(cancel.top, greaterThanOrEqualTo(dialog.top));
    expect(save.top, greaterThanOrEqualTo(dialog.top));
  });

  testWidgets('phone large short content pins the footer to the bottom', (
    tester,
  ) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.large,
        title: 'Smart playlist',
        child: const Text('Short body'),
        actions: (dialogContext) => [
          AppButton(
            variant: MixarButtonVariant.outline,
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            onPress: () => Navigator.of(dialogContext).pop(),
            child: const Text('Save playlist'),
          ),
        ],
      ),
      surfaceSize: const Size(390, 844),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final dialog = tester.getRect(find.byType(MixarDialog));
    expect(dialog.top, 48.0);
    expect(dialog.bottom, 844.0);
    final cancel = tester.getRect(find.widgetWithText(AppButton, 'Cancel'));
    expect(cancel.bottom, moreOrLessEquals(828, epsilon: 1));
  });

  testWidgets('a sheet slides while the barrier only fades', (tester) async {
    await pumpHome(
      tester,
      titledDialogOpener(
        size: MixarDialogSize.small,
        title: 'Sheet motion',
        child: const Text('Body'),
      ),
      surfaceSize: const Size(390, 844),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final barrier = find.byWidgetPredicate(
      (widget) =>
          widget is ModalBarrier && widget.color == kMixarDialogScrimColor,
    );
    expect(barrier, findsOneWidget);
    expect(
      find.ancestor(of: barrier, matching: find.byType(SlideTransition)),
      findsNothing,
    );
    expect(
      find.ancestor(of: barrier, matching: find.byType(ScaleTransition)),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byType(MixarDialog),
        matching: find.byType(SlideTransition),
      ),
      findsWidgets,
    );
  });
}
