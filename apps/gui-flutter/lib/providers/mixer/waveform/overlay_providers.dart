import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/waveform_layout.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_pictures.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';

void _dropPictureAfterFrame(Picture? picture) {
  if (picture == null) {
    return;
  }
  SchedulerBinding.instance.addPostFrameCallback((_) {
    picture.dispose();
  });
}

/// Overlays live in the same source-time window as the strip, so they re-record
/// (cheaply) whenever the lane recentres or zooms; peaks are not involved.
Size _stripSize(int widthPx) => Size(widthPx.toDouble(), kWaveformStripHeight);

/// Picture ownership shared by every strip overlay notifier.
///
/// Each overlay drops, guards and replaces its picture the same way; keeping
/// that in one place stops the teardown from drifting between them.
mixin _OverlayPicture on Notifier<Picture?> {
  Picture? _picture;

  /// Releases the picture after the frame that may still paint it.
  void dropPicture() {
    _dropPictureAfterFrame(_picture);
    _picture = null;
  }

  /// Drops the picture and reports whether the window cannot be painted.
  bool dropInvalidWindow(int spanMs, int widthPx) {
    if (spanMs > 0 && widthPx > 0) {
      return false;
    }
    dropPicture();
    return true;
  }

  /// Replaces the owned picture and returns it for the notifier's state.
  Picture? publishPicture(Picture? next) {
    _dropPictureAfterFrame(_picture);
    _picture = next;
    return next;
  }
}

/// (deck, window origin, window span, picture width)
typedef DeckStripWindowKey = (int, int, int, int);

class StripPendingLoopInPictureNotifier extends Notifier<Picture?>
    with _OverlayPicture {
  new(this.arg);

  final DeckStripWindowKey arg;

  @override
  Picture? build() {
    final (deckId, originMs, spanMs, widthPx) = arg;
    ref.onDispose(dropPicture);
    if (dropInvalidWindow(spanMs, widthPx)) {
      return null;
    }
    return publishPicture(
      recordPendingLoopInPicture(
        pendingInMs: ref.watch(deckPendingLoopInMsProvider(deckId)),
        originMs: originMs,
        spanMs: spanMs,
        size: _stripSize(widthPx),
      ),
    );
  }
}

final stripPendingLoopInPictureProvider = NotifierProvider.autoDispose
    .family<StripPendingLoopInPictureNotifier, Picture?, DeckStripWindowKey>(
      StripPendingLoopInPictureNotifier.new,
    );
