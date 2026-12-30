import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_privacy_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ready_step.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_switch.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  Future<Uint8List> rasterizePainter(
    WidgetTester tester,
    CustomPainter painter,
    Size size,
  ) async {
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      painter.paint(ui.Canvas(recorder), size);
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(
          size.width.round(),
          size.height.round(),
        );
        try {
          final data = await image.toByteData();
          return data!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    });
    return bytes!;
  }

  Future<void> pumpStep(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      mixarTestMaterialApp(
        theme: MixarThemeData.dark(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: OnboardingLayoutScope(
              mode: onboardingLayoutModeFor(size),
              child: child,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Privacy step', () {
    testWidgets('defaults to Share nothing with copy, pictures and footnote', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final draft = defaultAppSettings();
      expect(draft.analyticsEnabled, isFalse);

      await pumpStep(
        tester,
        OnboardingPrivacyStep(draft: draft, onChanged: (_) {}),
      );

      expect(find.text('Your data, your choice'), findsOneWidget);
      expect(
        find.text(
          'Sharing helps us find problems and improve Mixar. '
          'It sends app launches and error reports. '
          'Your music files are never uploaded.',
        ),
        findsOneWidget,
      );
      expect(find.text('Share nothing'), findsOneWidget);
      expect(
        find.text('No usage data or error reports are sent.'),
        findsOneWidget,
      );
      expect(find.text('Share app data'), findsOneWidget);
      expect(find.text('App launches and error reports.'), findsOneWidget);
      expect(
        find.text(
          'Your music files are never uploaded, and absolute file paths are '
          'removed from error reports. You can change this in Settings.',
        ),
        findsOneWidget,
      );
      expect(find.byType(MixarSwitch), findsNothing);
      expect(find.byType(OnboardingPrivacyShieldPicture), findsOneWidget);
      expect(find.byType(OnboardingPrivacySharePicture), findsOneWidget);

      final tiles = tester
          .widgetList<OnboardingChoiceTile>(find.byType(OnboardingChoiceTile))
          .toList();
      expect(tiles, hasLength(2));
      expect(tiles[0].selected, isTrue);
      expect(tiles[1].selected, isFalse);
      expect(tiles.every((tile) => tile.width == null), isTrue);
      expect(
        tester.getSize(find.byType(OnboardingChoiceTile).first),
        const Size(372, 288),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Share nothing. No usage data or error reports are sent.',
          ),
        ),
        isSemantics(
          label: 'Share nothing. No usage data or error reports are sent.',
          isButton: true,
          isSelected: true,
        ),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Share app data. App launches and error reports.',
          ),
        ),
        isSemantics(
          label: 'Share app data. App launches and error reports.',
          isButton: true,
          isSelected: false,
        ),
      );
      semantics.dispose();
    });

    testWidgets('picking a tile updates analyticsEnabled in the draft', (
      tester,
    ) async {
      final changes = <AppSettings>[];
      var draft = defaultAppSettings();
      late StateSetter setDraft;
      await pumpStep(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setDraft = setState;
            return OnboardingPrivacyStep(
              draft: draft,
              onChanged: (next) {
                changes.add(next);
                setDraft(() => draft = next);
              },
            );
          },
        ),
      );

      await tester.tap(find.text('Share app data'));
      await tester.pumpAndSettle();
      expect(changes.last.analyticsEnabled, isTrue);
      var tiles = tester
          .widgetList<OnboardingChoiceTile>(find.byType(OnboardingChoiceTile))
          .toList();
      expect(tiles[0].selected, isFalse);
      expect(tiles[1].selected, isTrue);
      expect(find.byIcon(LucideIcons.check), findsOneWidget);

      await tester.tap(find.text('Share nothing'));
      await tester.pumpAndSettle();
      expect(changes.last.analyticsEnabled, isFalse);
      tiles = tester
          .widgetList<OnboardingChoiceTile>(find.byType(OnboardingChoiceTile))
          .toList();
      expect(tiles[0].selected, isTrue);
      expect(tiles[1].selected, isFalse);
    });

    testWidgets('privacy cards stay side by side and shrink to fit on wide', (
      tester,
    ) async {
      for (final (size, expectedWidth) in [
        (const Size(1280, 800), 372.0),
        (const Size(1024, 768), 372.0),
        (const Size(800, 800), 308.0),
      ]) {
        await pumpStep(
          tester,
          OnboardingPrivacyStep(draft: defaultAppSettings(), onChanged: (_) {}),
          size: size,
        );

        final tiles = find.byType(OnboardingChoiceTile);
        expect(tiles, findsNWidgets(2));
        final first = tester.getRect(tiles.at(0));
        final second = tester.getRect(tiles.at(1));
        expect(first.top, second.top);
        expect(first.width, closeTo(expectedWidth, 0.01));
        expect(second.width, closeTo(expectedWidth, 0.01));
        expect(first.height, 288);
        expect(second.left - first.right, closeTo(24, 0.01));
        expect(first.left, closeTo(size.width - second.right, 0.01));
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.maxScrollExtent, 0);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('privacy cards become stacked rows on a phone', (tester) async {
      await pumpStep(
        tester,
        OnboardingPrivacyStep(draft: defaultAppSettings(), onChanged: (_) {}),
        size: const Size(390, 844),
      );

      final tiles = find.byType(OnboardingChoiceTile);
      expect(tiles, findsNWidgets(2));
      expect(tester.getSize(tiles.at(0)), const Size(342, 88));
      expect(tester.getSize(tiles.at(1)), const Size(342, 88));
      expect(
        tester.getTopLeft(tiles.at(1)).dy -
            tester.getBottomLeft(tiles.at(0)).dy,
        12,
      );
      expect(find.byType(OnboardingPrivacyShieldPicture), findsOneWidget);
      expect(find.byType(OnboardingPrivacySharePicture), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('privacy rows fill width minus padding at 600 wide', (
      tester,
    ) async {
      await pumpStep(
        tester,
        OnboardingPrivacyStep(draft: defaultAppSettings(), onChanged: (_) {}),
        size: const Size(600, 844),
      );

      final tiles = find.byType(OnboardingChoiceTile);
      expect(tiles, findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        expect(tester.getSize(tiles.at(index)), const Size(552, 88));
        expect(tester.getTopLeft(tiles.at(index)).dx, 24);
        expect(
          tester.widget<OnboardingChoiceTile>(tiles.at(index)).width,
          isNull,
        );
      }
      expect(
        tester.getTopLeft(tiles.at(1)).dy -
            tester.getBottomLeft(tiles.at(0)).dy,
        12,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Ready step', () {
    testWidgets('shows three uncarded tips in 300-wide columns on desktop', (
      tester,
    ) async {
      final theme = MixarThemeData.dark();
      await pumpStep(tester, const OnboardingReadyStep());

      expect(find.text('You’re all set'), findsOneWidget);
      expect(
        find.text('Three things to know before your first mix.'),
        findsOneWidget,
      );
      expect(find.text('Load a track'), findsOneWidget);
      expect(
        find.text('Drag it onto a deck, or double-click it.'),
        findsOneWidget,
      );
      expect(find.text('Analysis runs itself'), findsOneWidget);
      expect(
        find.text('Beats, key and BPM are found for you.'),
        findsOneWidget,
      );
      expect(find.text('Tune it later'), findsOneWidget);
      expect(
        find.text('Every choice you made here is also in Settings.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Nothing here is permanent — every choice lives in Settings.',
        ),
        findsNothing,
      );
      expect(find.byType(MTappable), findsNothing);

      final tips = find.byType(OnboardingTipRow);
      expect(tips, findsNWidgets(3));
      expect(
        tester.widgetList<OnboardingTipRow>(tips).every((tip) => tip.column),
        isTrue,
      );
      for (var index = 0; index < 3; index++) {
        expect(tester.getSize(tips.at(index)).width, 300);
      }
      final first = tester.getRect(tips.at(0));
      final second = tester.getRect(tips.at(1));
      expect(second.left - first.right, 56);

      for (final icon in [
        LucideIcons.disc3,
        LucideIcons.activity,
        LucideIcons.settings2,
      ]) {
        final widget = tester.widget<Icon>(find.byIcon(icon));
        expect(widget.size, 24);
        expect(widget.color, theme.colors.primary);
      }
    });

    testWidgets('minimum 1024x768 desktop wraps wide tips without overflow', (
      tester,
    ) async {
      await pumpStep(
        tester,
        const OnboardingReadyStep(),
        size: const Size(1024, 768),
      );

      expect(tester.takeException(), isNull);
      final tips = find.byType(OnboardingTipRow);
      expect(tips, findsNWidgets(3));
      expect(
        tester.widgetList<OnboardingTipRow>(tips).every((tip) => tip.column),
        isTrue,
      );
      final rects = [
        for (var index = 0; index < 3; index++) tester.getRect(tips.at(index)),
      ];
      for (final rect in rects) {
        expect(rect.width, 300);
        expect(rect.left, greaterThanOrEqualTo(80));
        expect(rect.right, lessThanOrEqualTo(1024 - 80));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(768));
      }
      // At 864 available pixels the two 300 columns stay on the first run and
      // the third wraps below with the 32 run spacing.
      expect(rects[0].top, rects[1].top);
      final firstRunBottom = rects[0].bottom > rects[1].bottom
          ? rects[0].bottom
          : rects[1].bottom;
      expect(rects[2].top - firstRunBottom, 32);
      expect(rects[2].right, lessThanOrEqualTo(1024 - 80));
      expect(tester.takeException(), isNull);
    });

    testWidgets('phones stack tip rows with the icon on the left', (
      tester,
    ) async {
      await pumpStep(
        tester,
        const OnboardingReadyStep(),
        size: const Size(390, 844),
      );

      final tips = find.byType(OnboardingTipRow);
      expect(tips, findsNWidgets(3));
      expect(
        tester.widgetList<OnboardingTipRow>(tips).every((tip) => !tip.column),
        isTrue,
      );
      final first = tester.getRect(tips.at(0));
      final second = tester.getRect(tips.at(1));
      expect(second.top - first.bottom, 32);
      expect(find.byType(MTappable), findsNothing);
      expect(tester.takeException(), isNull);

      final icon = find.byIcon(LucideIcons.disc3);
      final title = find.text('Load a track');
      expect(tester.getCenter(icon).dx, lessThan(tester.getTopLeft(title).dx));
    });
  });

  group('Setup pictures', () {
    testWidgets('privacy pictures are decorative and scale to the row box', (
      tester,
    ) async {
      final theme = MixarThemeData.dark();
      await pumpStep(
        tester,
        const Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 134,
                height: 88,
                child: OnboardingPrivacyShieldPicture(),
              ),
              SizedBox(
                width: 134,
                height: 88,
                child: OnboardingPrivacySharePicture(),
              ),
            ],
          ),
        ),
        size: const Size(400, 200),
      );

      const rowScale = 134 / 372;
      final shield = tester.widget<Icon>(find.byIcon(LucideIcons.shieldCheck));
      expect(shield.size, 88);
      expect(shield.color, theme.colors.primary);
      final shieldRect = tester.getRect(find.byIcon(LucideIcons.shieldCheck));
      expect(shieldRect.width, closeTo(88 * rowScale, 0.01));
      expect(shieldRect.height, closeTo(88 * rowScale, 0.01));
      final shieldBox = tester.getRect(
        find.byType(OnboardingPrivacyShieldPicture),
      );
      expect(shieldBox.size, const Size(134, 88));
      expect(shieldRect.left, greaterThanOrEqualTo(shieldBox.left));
      expect(shieldRect.right, lessThanOrEqualTo(shieldBox.right));
      expect(shieldRect.top, greaterThanOrEqualTo(shieldBox.top));
      expect(shieldRect.bottom, lessThanOrEqualTo(shieldBox.bottom));
      expect(
        find.descendant(
          of: find.byType(OnboardingPrivacyShieldPicture),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byType(OnboardingPrivacySharePicture),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      final share =
          tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byType(OnboardingPrivacySharePicture),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter!
              as OnboardingPrivacySharePicturePainter;
      expect(share.primary, theme.colors.primary);

      // Rasterized at row size, the bars and baseline must occupy the scaled
      // 372 x 200 frame (letterboxed top/bottom), not clip at canonical size.
      final bytes = await rasterizePainter(tester, share, const Size(134, 88));
      var minX = 134;
      var maxX = -1;
      var minY = 88;
      var maxY = -1;
      for (var y = 0; y < 88; y++) {
        for (var x = 0; x < 134; x++) {
          if (bytes[(y * 134 + x) * 4 + 3] > 0) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      final rowDy = (88 - 200 * rowScale) / 2;
      expect(minX, closeTo(90 * rowScale, 2));
      expect(maxX, closeTo(282 * rowScale, 2));
      expect(minY, closeTo((154 - 108) * rowScale + rowDy, 2));
      expect(maxY, closeTo(161 * rowScale + rowDy, 2));
      expect(bytes[(2 * 134 + 67) * 4 + 3], 0);
      expect(bytes[(85 * 134 + 67) * 4 + 3], 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('library and folder pictures are decorative and paint', (
      tester,
    ) async {
      await pumpStep(
        tester,
        const Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 372,
                height: 200,
                child: OnboardingLibraryPicture(),
              ),
              SizedBox(
                width: 134,
                height: 88,
                child: OnboardingFolderPicture(),
              ),
            ],
          ),
        ),
        size: const Size(600, 300),
      );

      expect(
        find.descendant(
          of: find.byType(OnboardingLibraryPicture),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byType(OnboardingFolderPicture),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
      const rowScale = 134 / 372;
      final folder = tester.widget<Icon>(find.byIcon(LucideIcons.folderOpen));
      expect(folder.size, 96);
      expect(folder.color, MixarThemeData.dark().colors.primary);
      final folderRect = tester.getRect(find.byIcon(LucideIcons.folderOpen));
      expect(folderRect.width, closeTo(96 * rowScale, 0.01));
      expect(folderRect.height, closeTo(96 * rowScale, 0.01));
      final folderBox = tester.getRect(find.byType(OnboardingFolderPicture));
      expect(folderBox.size, const Size(134, 88));
      expect(folderRect.left, greaterThanOrEqualTo(folderBox.left));
      expect(folderRect.right, lessThanOrEqualTo(folderBox.right));
      expect(folderRect.top, greaterThanOrEqualTo(folderBox.top));
      expect(folderRect.bottom, lessThanOrEqualTo(folderBox.bottom));
      expect(tester.takeException(), isNull);
    });
  });
}
