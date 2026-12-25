import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The single source rail used by the dock, the drawer and the narrow list.
///
/// 56 px wide with 40 px buttons in the dock; 64 px wide with 48 px buttons in
/// a narrow surface. Selecting a source keeps a narrow surface on its list page.
class LibrarySourceRail extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final selected = ref.watch(librarySourceTabProvider);
    final width = narrow ? 64.0 : 56.0;
    final buttonSize = narrow ? 48.0 : 40.0;
    final iconSize = narrow ? 20.0 : 18.0;

    void select(LibrarySourceTab tab) {
      ref.read(librarySourceTabProvider.notifier).set(tab);
      ref.read(libraryFocusZoneProvider.notifier).set(LibraryFocusZone.sidebar);
    }

    Widget button(LibrarySourceTab tab, IconData icon, String label) {
      return LibraryIconButton(
        icon: icon,
        semanticsLabel: label,
        tip: label,
        visualSize: buttonSize,
        pressWidth: buttonSize,
        pressHeight: buttonSize,
        iconSize: iconSize,
        selected: selected == tab,
        onPress: () => select(tab),
      );
    }

    return Container(
      width: width,
      color: theme.colors.background,
      foregroundDecoration: BoxDecoration(
        border: Border(
          right: BorderSide(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
        ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(8, narrow ? 8 : 4, 8, 8),
        child: Column(
          spacing: 12,
          children: [
            button(
              LibrarySourceTab.collections,
              LucideIcons.libraryBig,
              'Collections',
            ),
            button(LibrarySourceTab.drive, LucideIcons.hardDrive, 'Drive'),
            button(LibrarySourceTab.history, LucideIcons.history, 'History'),
          ],
        ),
      ),
    );
  }
}
