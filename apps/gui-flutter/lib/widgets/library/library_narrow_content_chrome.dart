import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/widgets/library/library_filter_field.dart';
import 'package:gui_flutter/widgets/library/library_pane_back_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Narrow content header: 64 header plus a 56 filter/sort band.
class LibraryNarrowContentChrome extends StatelessWidget {
  const new({
    required this.title,
    required this.filterHint,
    required this.onFilterChanged,
    required this.layoutButton,
    required this.menu,
    this.subtitle,
    this.sortControl,
    super.key,
  });

  final String title;
  final String? subtitle;
  final String filterHint;
  final ValueChanged<String> onFilterChanged;
  final Widget? sortControl;
  final Widget layoutButton;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.only(left: 4, right: 4),
            child: Row(
              children: [
                const LibraryPaneBackButton(),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.md.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.xs.copyWith(
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                    ],
                  ),
                ),
                layoutButton,
                menu ?? const SizedBox(width: 48, height: 48),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 56,
          child: DecoratedBox(
            key: kLibraryToolbarKey,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: theme.colors.border,
                  width: theme.style.borderWidth,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: LibraryFilterField(
                      hint: filterHint,
                      height: 40,
                      onChanged: onFilterChanged,
                    ),
                  ),
                  if (sortControl != null) ...[
                    const SizedBox(width: 8),
                    sortControl!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
