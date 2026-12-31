import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:gui_flutter/core/utils/app_assets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// The wordmark's drawn width.
const double kMixarLogoWidth = 78;

/// The wordmark's drawn height.
const double kMixarLogoHeight = 18;

/// How far the page name drops below the wordmark's box centre.
///
/// The dot on the "i" fills the top of the artwork, so the main letter body
/// sits low in its box. The logo stays centred in its row, and the smaller
/// text line shifts down by this much to sit on the letter body's optical
/// centre.
const double kMixarLogoTextOpticalOffset = 2;

/// The Mixar wordmark, picking the version that reads on the current theme.
class MixarLogo extends StatelessWidget {
  const new({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = context.theme.colors.brightness == Brightness.dark;
    return SizedBox(
      width: kMixarLogoWidth,
      height: kMixarLogoHeight,
      child: SvgPicture.asset(
        dark ? kMixarLogoDarkAsset : kMixarLogoLightAsset,
        width: kMixarLogoWidth,
        height: kMixarLogoHeight,
        semanticsLabel: label,
      ),
    );
  }
}
