import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Key label honoring the configured notation and colour mode.
class TrackKeyText extends ConsumerWidget {
  const new({
    required this.rawKey,
    required this.keyDisplayMode,
    required this.keyColorMode,
    this.style,
    super.key,
  });

  final String rawKey;
  final KeyDisplayMode keyDisplayMode;
  final KeyColorMode keyColorMode;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final reference = ref.watch(harmonicReferenceKeyProvider);
    final color = colorForKey(
      rawKey,
      keyColorMode,
      harmonicReferenceKey: reference,
    );
    return Text(
      formatDeckKey(rawKey, keyDisplayMode),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (style ?? theme.typography.body.sm).copyWith(
        color: color ?? theme.colors.mutedForeground,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
