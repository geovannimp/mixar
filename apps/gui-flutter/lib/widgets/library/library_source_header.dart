import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:gui_flutter/widgets/library/library_layout_scope.dart';
import 'package:gui_flutter/widgets/shell/m_loader.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Header above a library source pane's list.
///
/// Dock: 48 high, 14 px title. Narrow list: 64 high, 16 px title and a larger
/// add button. The title owns the row and truncates; the count and add button
/// keep their slots.
class LibrarySourceHeader extends StatelessWidget {
  const new({
    required this.title,
    this.count,
    this.onAdd,
    this.addLabel,
    this.adding = false,
    super.key,
  });

  final String title;
  final int? count;
  final VoidCallback? onAdd;
  final String? addLabel;
  final bool adding;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final narrow = LibraryLayoutScope.maybeOf(context)?.narrow ?? false;
    final height = narrow ? 64.0 : 48.0;
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colors.border,
              width: theme.style.borderWidth,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            (narrow
                                    ? theme.typography.body.md
                                    : theme.typography.body.sm)
                                .copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        '$count',
                        maxLines: 1,
                        style: theme.typography.body.sm.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onAdd != null || adding)
                adding
                    ? const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(child: MLoader(size: MLoaderSize.sm)),
                      )
                    : LibraryIconButton(
                        icon: LucideIcons.plus,
                        semanticsLabel: addLabel ?? 'Add',
                        tip: addLabel ?? 'Add',
                        visualSize: narrow ? 40 : 36,
                        iconSize: 20,
                        pressWidth: 48,
                        onPress: onAdd,
                      ),
            ],
          ),
        ),
      ),
    );
  }
}
