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

  testWidgets('is vertically centered with the page name', (tester) async {
    await loadMixarFonts();
    for (final desktop in [true, false]) {
      await pumpAppHeader(tester, desktop: desktop);
      final logo = tester.getRect(
        find.descendant(of: pagesMenuButton(), matching: find.byType(Image)),
      );
      final text = tester.getRect(
        find
            .descendant(of: pagesMenuButton(), matching: find.byType(RichText))
            .first,
      );
      // The dot on the "i" fills the top of the artwork, so the drawn letter
      // body sits low. The 6 px bottom inset lifts the image 3 px in the
      // centred row, optically centring the wordmark on the text line.
      expect(
        logo.center.dy,
        closeTo(text.center.dy - 3, 0.5),
        reason: 'desktop: $desktop',
      );
    }
    await drainFontRelayout(tester);
  });
}
