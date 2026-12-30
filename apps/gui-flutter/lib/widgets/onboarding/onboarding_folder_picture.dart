import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_icon_picture.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Folder picture: a large accent `folder-open` glyph centered in the preview.
class OnboardingFolderPicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return const OnboardingIconPicture(
      icon: LucideIcons.folderOpen,
      iconSize: 96,
      left: 138,
      top: 52,
    );
  }
}
