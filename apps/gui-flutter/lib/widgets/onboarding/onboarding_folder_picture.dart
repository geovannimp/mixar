import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Folder picture: a large accent `folder-open` glyph centered in the preview.
class OnboardingFolderPicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.theme.colors.primary;
    return ExcludeSemantics(
      child: Center(
        child: AspectRatio(
          aspectRatio: 372 / 200,
          child: FittedBox(
            child: SizedBox(
              width: 372,
              height: 200,
              child: Stack(
                children: [
                  Positioned(
                    left: 138,
                    top: 52,
                    width: 96,
                    height: 96,
                    child: Icon(LucideIcons.folderOpen, size: 96, color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
