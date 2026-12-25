import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/library/library_icon_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Narrow-layout layout switch. Toggles Compact and Comfortable for the
/// current session only; it deliberately does not write settings.
class LibraryRowDensityButton extends ConsumerWidget {
  const new({required this.density, super.key});

  /// The layout currently rendered (Cards already fell back to Comfortable).
  final LibraryRowDensity density;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = density.other;
    return LibraryIconButton(
      icon: density.isCompact ? LucideIcons.list : LucideIcons.rows3,
      semanticsLabel: 'Toggle row layout',
      tip: target == LibraryRowDensity.compact
          ? 'Compact rows'
          : 'Comfortable rows',
      visualSize: 40,
      iconSize: 20,
      pressWidth: 48,
      onPress: () =>
          ref.read(libraryRowDensityOverrideProvider.notifier).set(target),
    );
  }
}
