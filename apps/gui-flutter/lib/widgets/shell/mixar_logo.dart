import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// The wordmark's drawn width.
const double kMixarLogoWidth = 77;

/// The wordmark's drawn height.
const double kMixarLogoHeight = 17;

/// The Mixar wordmark, picking the version that reads on the current theme.
class MixarLogo extends StatelessWidget {
  const new({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = context.theme.colors.brightness == Brightness.dark;
    // The dot on the "i" fills the top of the 17 px artwork, so the main
    // letter body sits low in its box. A 6 px bottom inset lifts the image
    // 3 px in a centred row and optically centres the wordmark on the text.
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Image.asset(
        dark ? kMixarLogoDarkAsset : kMixarLogoLightAsset,
        width: kMixarLogoWidth,
        height: kMixarLogoHeight,
        semanticLabel: label,
      ),
    );
  }
}
