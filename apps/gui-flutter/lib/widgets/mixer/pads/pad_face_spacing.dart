import 'package:flutter/widgets.dart';

/// Grid-wide pad face geometry, so a one-pixel column or row difference cannot
/// switch neighbouring pads to a different padding tier or header visibility.
class PadFaceSpacing extends InheritedWidget {
  const new({
    required this.padding,
    required this.fitsHeader,
    required super.child,
    super.key,
  });

  final double padding;
  final bool fitsHeader;

  static PadFaceSpacing? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PadFaceSpacing>();

  @override
  bool updateShouldNotify(PadFaceSpacing oldWidget) =>
      padding != oldWidget.padding || fitsHeader != oldWidget.fitsHeader;
}
