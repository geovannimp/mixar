import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

Future<void> deckSetKeyLock(
  BuildContext context,
  WidgetRef ref,
  int deckId,
  bool enabled,
) async {
  try {
    await setDeckKeyLock(ref, deckId, enabled);
  } on Object catch (e) {
    if (!context.mounted) {
      return;
    }
    showMixarToast(
      context: context,
      variant: MixarToastVariant.destructive,
      title: Text('$e'),
    );
  }
}

/// Track-key control: musical/Camelot label + lock / lock-open icon.
///
/// Wide deck title rows show the 64 × 32 pill; narrow rows show the key and
/// lock inline through `DeckKeyLockLabel`, with key lock in the options menu.
class DeckKeyLockButton extends StatelessWidget {
  const new({
    required this.keyLabel,
    required this.keyLock,
    required this.onChanged,
    this.keyColor,
    this.enabled = true,
    super.key,
  });

  final String keyLabel;
  final Color? keyColor;
  final bool keyLock;
  final bool enabled;

  /// Absolute desired key-lock state from the visible control.
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final on = keyLock && enabled;
    final tip = keyLock ? 'Key lock on' : 'Key lock off';
    final description = keyLock
        ? 'Keeps musical pitch when you change tempo.'
        : 'Pitch follows tempo changes.';
    final iconColor = on ? theme.colors.primary : muted;
    final textColor = keyColor ?? (on ? theme.colors.primary : muted);
    return AppTooltip(
      tip: tip,
      description: description,
      child: SizedBox(
        width: MixerPaneMetrics.deckKeyLockWidth,
        height: MixerPaneMetrics.deckKeyLockHeight,
        child: MTappable(
          onPress: enabled
              ? () {
                  // Capture absolute intent from chrome; do not re-read later.
                  onChanged(!keyLock);
                }
              : null,
          selected: on,
          semanticsLabel: tip,
          builder: (context, state) {
            final fill = on
                ? theme.colors.primaryTint
                : const Color(0x00000000);
            final border = on
                ? null
                : Border.all(
                    color: theme.colors.border,
                    width: theme.style.borderWidth,
                  );
            return DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: border,
                borderRadius: theme.style.borderRadius.pill,
              ),
              child: Center(
                child: Opacity(
                  opacity: state.disabled ? 0.5 : 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Text(
                        keyLabel,
                        style: theme.typography.body.sm.copyWith(
                          color: textColor,
                          fontWeight: .w600,
                          height: 1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Icon(
                        keyLock ? LucideIcons.lock : LucideIcons.lockOpen,
                        size: 14,
                        color: iconColor,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
