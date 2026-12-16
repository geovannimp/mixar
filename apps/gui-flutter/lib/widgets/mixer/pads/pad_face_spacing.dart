import 'package:flutter/widgets.dart';

/// Grid-wide pad face inset, so a one-pixel column or row difference cannot
/// switch neighbouring pads to a different padding tier.
class PadFaceSpacing extends InheritedWidget {
  const new({required this.padding, required super.child, super.key});

  final double padding;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PadFaceSpacing>()?.padding;

  @override
  bool updateShouldNotify(PadFaceSpacing oldWidget) =>
      padding != oldWidget.padding;
}
