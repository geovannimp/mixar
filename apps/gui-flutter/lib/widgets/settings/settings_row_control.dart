import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/core/utils/desktop.dart';

const double kSettingsRowWrapBreakpoint = 560;

/// Side padding shared by every settings row and full-bleed panel content.
const double kSettingsRowSideInset = 16;

/// Optional contract implemented by controls that sit at the right of a
/// [SettingsRow].
///
/// [preferredWidth] lets the row decide whether the control is wider than half
/// the row under [kSettingsRowWrapBreakpoint] and should wrap below the text.
/// Controls that keep their place on the right (switches, trailing groups) set
/// [staysTrailing].
mixin SettingsRowControl {
  double? get preferredWidth => null;
  bool get staysTrailing => false;
  bool get fillsWidth => true;
}

/// A horizontal group of controls that behaves as one row control.
class SettingsControlGroup extends StatelessWidget with SettingsRowControl {
  const new({
    required this.children,
    this.preferredWidth,
    this.staysTrailing = false,
    this.fillsWidth = true,
    this.expandChildren = false,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.spacing = 8,
    super.key,
  });

  final List<Widget> children;
  final bool expandChildren;
  final MainAxisAlignment mainAxisAlignment;
  final double spacing;

  @override
  final double? preferredWidth;

  @override
  final bool staysTrailing;

  @override
  final bool fillsWidth;

  @override
  Widget build(BuildContext context) {
    final children = [
      for (var i = 0; i < this.children.length; i++) ...[
        if (i > 0) SizedBox(width: spacing),
        if (expandChildren)
          Expanded(child: this.children[i])
        else if (preferredWidth != null)
          Flexible(child: this.children[i])
        else
          this.children[i],
      ],
    ];
    return Row(
      mainAxisSize: expandChildren ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: mainAxisAlignment,
      children: children,
    );
  }
}

/// Pill button size sized to the settings control height (36 desktop, 44 touch).
MixarSize settingsButtonSize() => isDesktopWindow ? MixarSize.md : MixarSize.lg;

/// Whether controls should take the 44-high touch size.
bool get isTouchSettingsHost => !isDesktopWindow;

/// Height of settings controls: 36 on desktop windows, 44 on touch hosts.
double settingsControlHeight() => isDesktopWindow ? 36 : 44;

/// One row of a settings panel.
///
/// The first row of a panel is a topic row (15 semibold, >=64 high with a
/// description / 56 without); option rows are 14 medium and at least 52 high.
/// Rows carry 16 side padding and full-bleed dividers are inserted by the
/// panel between them.
