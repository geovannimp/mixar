import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One option shared by [MixarChoiceList] and `MixarChoiceTiles`.
@immutable
class MixarChoice<T> {
  const new({
    required this.value,
    required this.label,
    this.description,
    this.icon,
  });

  final T value;
  final String label;
  final String? description;
  final IconData? icon;
}

/// Vertical list of choices with a trailing radio and an optional line under
/// each label.
class MixarChoiceList<T> extends StatefulWidget {
  const new({
    required this.value,
    required this.choices,
    required this.onChanged,
    super.key,
  });

  final T value;
  final List<MixarChoice<T>> choices;
  final ValueChanged<T> onChanged;

  @override
  State<MixarChoiceList<T>> createState() => _MixarChoiceListState<T>();
}

class _MixarChoiceListState<T> extends State<MixarChoiceList<T>> {
  late List<FocusNode> _focusNodes;

  @override
  void initState() {
    super.initState();
    _focusNodes = _createFocusNodes(widget.choices.length);
  }

  @override
  void didUpdateWidget(covariant MixarChoiceList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final targetLength = widget.choices.length;
    if (targetLength > _focusNodes.length) {
      _focusNodes.addAll(
        _createFocusNodes(targetLength, start: _focusNodes.length),
      );
    } else if (targetLength < _focusNodes.length) {
      final removed = _focusNodes.sublist(targetLength);
      _focusNodes.removeRange(targetLength, _focusNodes.length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final node in removed) {
          node.dispose();
        }
      });
    }
  }

  @override
  void dispose() {
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  List<FocusNode> _createFocusNodes(int length, {int start = 0}) => [
    for (var i = start; i < length; i++)
      FocusNode(debugLabel: 'MixarChoiceList[$i]'),
  ];

  void _selectIndex(int index) {
    if (index < 0 || index >= widget.choices.length) {
      return;
    }
    final choice = widget.choices[index];
    if (choice.value != widget.value) {
      widget.onChanged(choice.value);
    }
    _focusNodes[index].requestFocus();
  }

  KeyEventResult _handleKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent || widget.choices.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      _selectIndex(index);
      return KeyEventResult.handled;
    }
    final last = widget.choices.length - 1;
    int? target;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowRight) {
      target = index == last ? 0 : index + 1;
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowLeft) {
      target = index == 0 ? last : index - 1;
    } else if (key == LogicalKeyboardKey.home) {
      target = 0;
    } else if (key == LogicalKeyboardKey.end) {
      target = last;
    }
    if (target == null) {
      return KeyEventResult.ignored;
    }
    _selectIndex(target);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        for (var i = 0; i < widget.choices.length; i++)
          _MixarChoiceRow<T>(
            key: ObjectKey(widget.choices[i].value),
            choice: widget.choices[i],
            selected: widget.choices[i].value == widget.value,
            focusNode: _focusNodes[i],
            onSelect: () => _selectIndex(i),
            onKeyEvent: (node, event) => _handleKey(i, event),
          ),
      ],
    );
  }
}

class _MixarChoiceRow<T> extends StatefulWidget {
  const new({
    required this.choice,
    required this.selected,
    required this.focusNode,
    required this.onSelect,
    required this.onKeyEvent,
    super.key,
  });

  final MixarChoice<T> choice;
  final bool selected;
  final FocusNode focusNode;
  final VoidCallback onSelect;
  final FocusOnKeyEventCallback onKeyEvent;

  @override
  State<_MixarChoiceRow<T>> createState() => _MixarChoiceRowState<T>();
}

class _MixarChoiceRowState<T> extends State<_MixarChoiceRow<T>> {
  var _hovered = false;
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final radius = theme.style.borderRadius.dialog;
    final selected = widget.selected;
    final labelColor = selected ? colors.primary : colors.foreground;
    final fill = selected
        ? colors.primaryTint
        : _hovered
        ? theme.hoverWash
        : null;

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: widget.onKeyEvent,
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        onTap: widget.onSelect,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapDown: (_) => widget.focusNode.requestFocus(),
            onTap: widget.onSelect,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: radius,
                border: _focused
                    ? Border.all(
                        color: colors.primary,
                        width: theme.style.borderWidth,
                      )
                    : null,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              widget.choice.label,
                              style: theme.typography.body.sm.copyWith(
                                color: labelColor,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                            if (widget.choice.description case final text?)
                              Text(
                                text,
                                style: theme.typography.body.xs.copyWith(
                                  color: colors.mutedForeground,
                                  height: 1.35,
                                ),
                              ),
                          ],
                        ),
                      ),
                      _MixarRadio(selected: selected),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MixarRadio extends StatelessWidget {
  const new({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.card,
        border: Border.all(
          color: selected ? colors.primary : colors.mutedForeground,
          width: theme.style.borderWidth,
        ),
      ),
      child: selected
          ? Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primary,
              ),
            )
          : null,
    );
  }
}
