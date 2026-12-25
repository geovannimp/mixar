import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/widgets/library/library_filter_field.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

export 'library_narrow_content_chrome.dart' show LibraryNarrowContentChrome;

/// The dock content header: 48 high, title/subtitle, filter, sort (optional),
/// layout switch and actions menu.
class LibraryDockToolbar extends StatelessWidget {
  const new({
    required this.title,
    required this.filterHint,
    required this.onFilterChanged,
    required this.layoutSwitch,
    required this.layoutSwitchWidth,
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
  final Widget layoutSwitch;
  final double layoutSwitchWidth;
  final Widget? menu;

  static const double _minFilterWidth = 140;
  static const double _maxFilterWidth = 220;
  static const double _sortEstimate = 140;
  static const double _menuWidth = 36;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox(
      height: kLibraryHeaderHeight,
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
          padding: const EdgeInsets.only(left: 12, right: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final gaps = sortControl == null ? 3 : 4;
              final fixed =
                  _maxFilterWidth +
                  (sortControl == null ? 0 : _sortEstimate) +
                  layoutSwitchWidth +
                  _menuWidth +
                  gaps * _gap;
              final deficit = fixed - constraints.maxWidth;
              final filterWidth = math.max(
                _minFilterWidth,
                math.min(_maxFilterWidth, _maxFilterWidth - deficit),
              );
              return Row(
                children: [
                  Expanded(
                    child: _TitleBlock(title: title, subtitle: subtitle),
                  ),
                  const SizedBox(width: _gap),
                  SizedBox(
                    width: filterWidth,
                    child: LibraryFilterField(
                      hint: filterHint,
                      height: 36,
                      onChanged: onFilterChanged,
                    ),
                  ),
                  if (sortControl != null) ...[
                    const SizedBox(width: _gap),
                    sortControl!,
                  ],
                  const SizedBox(width: _gap),
                  layoutSwitch,
                  const SizedBox(width: _gap),
                  menu ?? const SizedBox(width: _menuWidth, height: 48),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const new({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Row(
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.body.md.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
