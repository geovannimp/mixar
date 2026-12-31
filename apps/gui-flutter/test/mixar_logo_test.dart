import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/widgets/shell/mixar_logo.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/header_harness.dart';
import 'support/load_font.dart';

void main() {
  String shownAsset(WidgetTester tester) {
    final image = tester.widget<Image>(find.byType(Image));
    return (image.image as AssetImage).assetName;
  }

  testWidgets('shows the version for the theme', (tester) async {
    Widget build(MixarThemeData theme) => Directionality(
      textDirection: TextDirection.ltr,
      child: MixarTheme(
        data: theme,
        child: const Center(child: MixarLogo(label: 'Mixar')),
      ),
    );

    await tester.pumpWidget(build(MixarThemeData.dark()));
    expect(shownAsset(tester), kMixarLogoDarkAsset);

    await tester.pumpWidget(build(MixarThemeData.light()));
    expect(shownAsset(tester), kMixarLogoLightAsset);
    expect(tester.getSize(find.byType(Image)), const Size(77, 17));
  });

  testWidgets('sits on the same line as the page name', (tester) async {
    await loadMixarFonts();
    for (final desktop in [true, false]) {
      await pumpAppHeader(tester, desktop: desktop);
      final logo = tester.getRect(
        find.descendant(of: pagesMenuButton(), matching: find.byType(Image)),
      );
      final text = find
          .descendant(of: pagesMenuButton(), matching: find.byType(RichText))
          .first;
      final p = tester.renderObject<RenderParagraph>(text);
      final baseline =
          tester.getRect(text).top +
          p.getDryBaseline(p.constraints, TextBaseline.alphabetic)!;
      expect(logo.bottom, closeTo(baseline, 0.5), reason: 'desktop: $desktop');
    }
    await drainFontRelayout(tester);
  });
}
