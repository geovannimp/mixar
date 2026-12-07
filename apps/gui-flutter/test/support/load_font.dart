import 'dart:io';

import 'package:flutter/services.dart';

/// Registers the font at [path] under [family] so widget tests measure real
/// text metrics instead of the synthetic Ahem face.
Future<void> loadFont(String family, String path) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await loader.load();
}
