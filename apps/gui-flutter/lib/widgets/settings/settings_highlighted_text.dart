import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_search.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsHighlightedText extends StatelessWidget {
  const new({
    required this.text,
    required this.style,
    this.query,
    this.maxLines,
    this.overflow,
    super.key,
  });

  final String text;
  final TextStyle style;
  final String? query;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final rawQuery = query?.trim() ?? '';
    if (rawQuery.isEmpty) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    final foldedQuery = foldSettingsSearchText(rawQuery);
    final foldedText = foldSettingsSearchText(text);
    final start = foldedQuery.isEmpty ? -1 : foldedText.indexOf(foldedQuery);
    if (start < 0) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    final end = start + rawQuery.length;
    final theme = context.theme;
    final highlight = style.copyWith(
      color: theme.colors.primary,
      backgroundColor: theme.colors.primaryTint,
    );
    final spans = <TextSpan>[
      if (start > 0) TextSpan(text: text.substring(0, start)),
      TextSpan(
        text: text.substring(start, end.clamp(start, text.length)),
        style: highlight,
      ),
      if (end < text.length) TextSpan(text: text.substring(end)),
    ];
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}

/// A settings card: `card` fill, square corners, 1px border and full-bleed
/// dividers between its rows.
