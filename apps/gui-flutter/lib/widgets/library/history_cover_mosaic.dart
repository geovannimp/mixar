import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/providers/library/history_providers.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// 2x2 mosaic of the first four distinct tracks in play order.
class HistoryCoverMosaic extends StatelessWidget {
  const new({
    required this.tracks,
    required this.artwork,
    required this.size,
    super.key,
  });

  final List<HistoryPreviewTrackData> tracks;
  final Map<String, Uint8List?> artwork;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final tile = size / 2;

    if (tracks.isEmpty) {
      return SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: colors.muted,
          child: Center(
            child: Icon(
              LucideIcons.history,
              size: size * 0.5,
              color: colors.mutedForeground,
            ),
          ),
        ),
      );
    }

    Widget cell(int index) {
      Uint8List? bytes;
      if (index < tracks.length) {
        final id = tracks[index].trackId;
        if (id != null && id.isNotEmpty) {
          bytes = artwork[id];
        }
      }
      final plain = SizedBox.square(
        dimension: tile,
        child: ColoredBox(color: colors.muted),
      );
      if (bytes == null || bytes.isEmpty) {
        return plain;
      }
      return SizedBox.square(
        dimension: tile,
        child: Image.memory(
          bytes,
          width: tile,
          height: tile,
          fit: BoxFit.cover,
          cacheWidth: (tile * 2).round(),
          cacheHeight: (tile * 2).round(),
          errorBuilder: (_, _, _) => plain,
        ),
      );
    }

    return SizedBox.square(
      dimension: size,
      child: ClipRect(
        child: Column(
          children: [
            Row(children: [cell(0), cell(1)]),
            Row(children: [cell(2), cell(3)]),
          ],
        ),
      ),
    );
  }
}
