import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Narrow-layout back button: returns from the content page to the source list.
class LibraryPaneBackButton extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LibraryIconButton(
      icon: LucideIcons.arrowLeft,
      semanticsLabel: 'Back to library list',
      tip: 'Back to library list',
      visualSize: 40,
      iconSize: 20,
      pressWidth: 48,
      onPress: () {
        ref
            .read(libraryFocusZoneProvider.notifier)
            .set(LibraryFocusZone.sidebar);
        ref
            .read(libraryNarrowPageProvider.notifier)
            .set(LibraryNarrowPage.list);
      },
    );
  }
}
