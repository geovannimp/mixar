import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/widgets/shell/mixar_logo.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/header_harness.dart';
import 'support/load_font.dart';

void main() {
  String shownAsset(WidgetTester tester) {
    final svg = tester.widget<SvgPicture>(find.byType(SvgPicture));
    return (svg.bytesLoader as SvgAssetLoader).assetName;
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
    expect(kMixarLogoWidth, 78);
    expect(kMixarLogoHeight, 18);
    expect(tester.getSize(find.byType(SvgPicture)), const Size(78, 18));
  });

  testWidgets('lifts the logo above the button centre and aligns the name', (
    tester,
  ) async {
    expect(kMixarLogoTextOpticalOffset, 2);
    await loadMixarFonts();
    for (final desktop in [true, false]) {
      await pumpAppHeader(tester, desktop: desktop);
      final button = tester.getRect(pagesMenuButton());
      final logo = tester.getRect(
        find.descendant(
          of: pagesMenuButton(),
          matching: find.byType(SvgPicture),
        ),
      );
      final text = tester.getRect(
        find
            .descendant(of: pagesMenuButton(), matching: find.byType(RichText))
            .first,
      );
      expect(
        logo.center.dy,
        closeTo(button.center.dy - 2, 0.5),
        reason: 'desktop: $desktop',
      );
      expect(
        text.center.dy,
        closeTo(logo.center.dy + 3, 0.5),
        reason: 'desktop: $desktop',
      );
    }
    await drainFontRelayout(tester);
  });
}
