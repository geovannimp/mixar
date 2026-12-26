import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

List<Widget> settingsPanelChildren(
  BuildContext context,
  List<Widget> children, {
  bool leadingRule = false,
}) {
  final theme = context.theme;
  final rule = SizedBox(
    height: theme.style.borderWidth,
    width: double.infinity,
    child: ColoredBox(color: theme.colors.border),
  );
  final result = <Widget>[];
  if (leadingRule) {
    result.add(rule);
  }
  for (var i = 0; i < children.length; i++) {
    if (i > 0) {
      result.add(rule);
    }
    result.add(children[i]);
  }
  return result;
}

const double kSettingsPanelGap = 12;
