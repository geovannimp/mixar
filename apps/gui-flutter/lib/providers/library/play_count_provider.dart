import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/library/history_refresh.dart';
import 'package:gui_flutter/providers/library/providers.dart';

/// Total plays for a track: the imported Serato baseline plus the plays
/// committed to retained history.
///
/// `autoDispose` + `family` keeps the work track-scoped: only the open
/// drawer's track is resolved, and its instance is dropped on close, so no
/// history file is parsed for rows the user is not looking at. The history
/// refresh tick re-resolves the value while the drawer stays open.
final trackPlayCountProvider = FutureProvider.autoDispose.family<int, String>((
  ref,
  trackId,
) async {
  ref.watch(historyRefreshTickProvider);
  final transport = await ref.watch(libraryTransportProvider.future);
  // Native uses int and web uses BigInt.
  // ignore: noop_primitive_operations
  return (await transport.trackPlayCount(trackId: trackId)).toInt();
});
