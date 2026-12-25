import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/core/utils/library_row_fields.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/library/track_row_fields.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const _detailFieldGap = 16.0;
const _detailIconSize = 14.0;
const _detailIconGap = 6.0;

class _DockDetailEntry {
  const new({
    required this.text,
    required this.label,
    required this.semanticsValue,
    required this.icon,
    required this.shortenable,
  });

  final String text;
  final String label;
  final String semanticsValue;
  final IconData? icon;
  final bool shortenable;
}

/// Dock Comfortable details line: the artist in foreground followed by the
/// enabled metadata fields as a 14 px icon and value in muted foreground.
/// Energy, when present, joins the end of the line with a flame icon.
///
/// Whole fields drop from the end of the line first; only a comment may be
/// shortened. Once no fields remain, the artist ellipsizes.
class TrackDockDetailsLine extends StatelessWidget {
  const new({
    required this.artist,
    required this.fields,
    this.energy,
    super.key,
  });

  final String artist;
  final List<TrackFieldValue> fields;
  final int? energy;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final artistText = artist.trim();
    final artistStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.foreground,
    );
    final fieldStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
    );
    final iconColor = theme.colors.mutedForeground;
    final energyLevel = energy;
    final entries = <_DockDetailEntry>[
      for (final value in fields)
        _DockDetailEntry(
          text: value.text,
          label: libraryRowFieldLabel(l10n, value.field),
          semanticsValue: value.text,
          icon: libraryRowFieldIcon(value.field),
          shortenable: value.field == LibraryRowFieldSetting.comment,
        ),
      if (energyLevel != null)
        _DockDetailEntry(
          text: '$energyLevel',
          label: 'Energy',
          semanticsValue: '$energyLevel out of 10',
          icon: LucideIcons.flame,
          shortenable: false,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        double iconExtent(_DockDetailEntry entry) =>
            entry.icon == null ? 0.0 : _detailIconSize + _detailIconGap;
        double fieldExtent(_DockDetailEntry entry) =>
            iconExtent(entry) +
            measureTextWidth(context, entry.text, fieldStyle);

        final artistWidth = artistText.isEmpty
            ? 0.0
            : measureTextWidth(context, artistText, artistStyle);
        final kept = List<_DockDetailEntry>.from(entries);
        double? shortenedCommentTextWidth;

        if (available.isFinite) {
          double totalWidth() {
            var count = 0;
            var sum = 0.0;
            if (artistText.isNotEmpty) {
              count++;
              sum += artistWidth;
            }
            for (final entry in kept) {
              count++;
              sum += fieldExtent(entry);
            }
            return count <= 1 ? sum : sum + _detailFieldGap * (count - 1);
          }

          while (kept.isNotEmpty && totalWidth() > available) {
            final last = kept.last;
            if (last.shortenable) {
              final naturalTextWidth = measureTextWidth(
                context,
                last.text,
                fieldStyle,
              );
              var prefixWidth = artistText.isEmpty ? 0.0 : artistWidth;
              var prefixCount = artistText.isEmpty ? 0 : 1;
              for (var i = 0; i < kept.length - 1; i++) {
                prefixWidth += fieldExtent(kept[i]);
                prefixCount++;
              }
              final availableTextWidth =
                  available -
                  prefixWidth -
                  (prefixCount > 0 ? _detailFieldGap * prefixCount : 0.0) -
                  iconExtent(last);
              final ellipsisWidth = measureTextWidth(context, '…', fieldStyle);
              if (availableTextWidth >= ellipsisWidth) {
                shortenedCommentTextWidth =
                    availableTextWidth < naturalTextWidth
                    ? availableTextWidth.floorToDouble()
                    : naturalTextWidth;
                break;
              }
            }
            kept.removeLast();
          }
        }

        if (artistText.isEmpty && kept.isEmpty) {
          return const SizedBox.shrink();
        }

        final children = <Widget>[];
        if (artistText.isNotEmpty) {
          children.add(
            Flexible(
              child: Text(
                artistText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: artistStyle,
              ),
            ),
          );
        }
        for (var i = 0; i < kept.length; i++) {
          if (children.isNotEmpty) {
            children.add(const SizedBox(width: _detailFieldGap));
          }
          final entry = kept[i];
          children.add(
            _TrackDetailField(
              text: entry.text,
              label: entry.label,
              semanticsValue: entry.semanticsValue,
              icon: entry.icon,
              style: fieldStyle,
              iconColor: iconColor,
              textWidth: i == kept.length - 1
                  ? shortenedCommentTextWidth
                  : null,
            ),
          );
        }
        return Row(mainAxisSize: MainAxisSize.min, children: children);
      },
    );
  }
}

class _TrackDetailField extends StatelessWidget {
  const new({
    required this.text,
    required this.label,
    required this.semanticsValue,
    required this.icon,
    required this.style,
    required this.iconColor,
    required this.textWidth,
  });

  final String text;
  final String label;
  final String semanticsValue;
  final IconData? icon;
  final TextStyle style;
  final Color iconColor;
  final double? textWidth;

  @override
  Widget build(BuildContext context) {
    final value = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: _detailIconSize, color: iconColor),
          const SizedBox(width: _detailIconGap),
        ],
        if (textWidth == null)
          value
        else
          SizedBox(width: textWidth, child: value),
      ],
    );
    return Semantics(
      label: label,
      value: semanticsValue,
      excludeSemantics: true,
      child: AppTooltip(tip: label, excludeFromSemantics: true, child: content),
    );
  }
}
