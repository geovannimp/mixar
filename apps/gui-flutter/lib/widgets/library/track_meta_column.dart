import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';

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

/// Width consumed by [items] plus their gutters and [reservedWidth] leading and
/// trailing chrome.
double trackMetaRowsUsedWidth(
  List<TrackMetaCandidate> items, {
  required double reservedWidth,
}) {
  return reservedWidth +
      (items.length + 1) * kRowGutter +
      items.fold<double>(0, (sum, item) => sum + item.width);
}

/// Keeps trailing metadata slots from the start until the title would shrink
/// below [kMinTitleWidth].
List<TrackMetaCandidate> trackMetaCandidatesThatFit(
  List<TrackMetaCandidate> candidates, {
  required double maxWidth,
  required double reservedWidth,
}) {
  final kept = [...candidates];
  double usedWith(List<TrackMetaCandidate> items) =>
      trackMetaRowsUsedWidth(items, reservedWidth: reservedWidth);
  while (kept.isNotEmpty && maxWidth - usedWith(kept) < kMinTitleWidth) {
    kept.removeAt(0);
  }
  return kept;
}
