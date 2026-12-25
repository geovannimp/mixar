import 'package:flutter/widgets.dart';

/// Fixed-width trailing metadata column aligned down library rows.
class TrackMetaColumn extends StatelessWidget {
  const new({
    required this.width,
    required this.child,
    this.alignment = Alignment.centerRight,
    super.key,
  });

  final double width;
  final Widget? child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Align(alignment: alignment, child: child),
    );
  }
}

/// One fixed metadata slot in a row's trailing candidates list.
typedef TrackMetaCandidate = ({Widget widget, double width});

TrackMetaCandidate trackMetaCandidate(
  double width,
  Widget? child, {
  AlignmentGeometry alignment = Alignment.centerRight,
}) {
  return (
    width: width,
    widget: TrackMetaColumn(width: width, alignment: alignment, child: child),
  );
}
