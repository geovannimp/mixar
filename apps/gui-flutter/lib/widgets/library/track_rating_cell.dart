import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Star + rating number shown on rows and cards.
class TrackRatingCell extends StatelessWidget {
  const new({required this.rating, this.alignEnd = false, super.key});

  final int rating;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Semantics(
      label: 'Rating $rating out of 5',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: alignEnd
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Icon(LucideIcons.star, size: 14, color: theme.colors.mutedForeground),
          const SizedBox(width: 4),
          Text(
            '$rating',
            maxLines: 1,
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.foreground,
            ),
          ),
        ],
      ),
    );
  }
}
