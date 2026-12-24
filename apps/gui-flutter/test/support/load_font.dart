import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Registers the font at [path] under [family] so widget tests measure real
/// text metrics instead of the synthetic Ahem face.
Future<void> loadFont(String family, String path) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await loader.load();
}

/// Loads the app's regular text faces for tests that assert layout geometry.
Future<void> loadMixarFonts() async {
  await loadFont('Outfit', 'fonts/Outfit-Variable.ttf');
  await loadFont('Space Grotesk', 'fonts/SpaceGrotesk-Variable.ttf');
  await loadFont('Noto Sans Mono', 'fonts/NotoSansMono-Variable.ttf');
}

/// Drains the system-font relayout scheduled by [loadFont] before the test
/// framework's end-of-test invariant check.
Future<void> drainFontRelayout(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pump();
  await tester.pump();
}
