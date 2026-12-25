import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Library search/filter field: a pill on the `background` token with a 48 px
/// press band even though it looks 36 or 40 px high.
class LibraryFilterField extends StatefulWidget {
  const new({
    required this.hint,
    required this.onChanged,
    this.height = 36,
    super.key,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final double height;

  @override
  State<LibraryFilterField> createState() => _LibraryFilterFieldState();
}

class _LibraryFilterFieldState extends State<LibraryFilterField> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final borderWidth = theme.style.borderWidth;
    final field = SizedBox(
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: theme.style.borderRadius.pill,
          border: Border.all(
            color: _focusNode.hasFocus ? colors.primary : colors.border,
            width: borderWidth,
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(LucideIcons.search, size: 16, color: colors.mutedForeground),
            const SizedBox(width: 8),
            Expanded(
              child: MixarInput(
                hint: widget.hint,
                borderless: true,
                size: MixarSize.xs,
                horizontalPadding: 0,
                focusNode: _focusNode,
                onChanged: widget.onChanged,
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ),
    );
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        if (!_focusNode.hasFocus) {
          _focusNode.requestFocus();
        }
      },
      child: SizedBox(
        height: 48,
        child: Center(
          child: SizedBox(width: double.infinity, child: field),
        ),
      ),
    );
  }
}
