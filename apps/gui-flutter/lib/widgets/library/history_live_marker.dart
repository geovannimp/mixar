import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Green live marker for an open session: a dot when space is tight, a pill
/// otherwise.
class HistoryLiveMarker extends StatelessWidget {
  const new({required this.compact, super.key});

  static const liveGreen = Color(0xFF22C55E);

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final dot = const SizedBox(
      width: 8,
      height: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(color: liveGreen, shape: BoxShape.circle),
      ),
    );
    return Semantics(
      label: 'Live',
      child: compact
          ? SizedBox(width: 16, height: 48, child: Center(child: dot))
          : SizedBox(
              height: 48,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: theme.style.borderRadius.pill,
                    border: Border.all(
                      color: theme.colors.border,
                      width: theme.style.borderWidth,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        dot,
                        const SizedBox(width: 6),
                        Text(
                          'live',
                          style: theme.typography.body.xs.copyWith(
                            color: liveGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
