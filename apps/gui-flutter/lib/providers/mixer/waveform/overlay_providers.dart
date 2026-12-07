import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_layout.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_pictures.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/mixer/waveform/waveform_providers.dart';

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

/// (track, window origin, window span, picture width, edit accent)
///
/// The accent is part of the identity so a deck entering Grid mode gets its
/// own picture instead of reusing another deck's (or its own neutral) marks.
typedef StripWindowKey = (String, int, int, int, Color?);

/// (deck, window origin, window span, picture width)
typedef DeckStripWindowKey = (int, int, int, int);

class StripBeatGridPictureNotifier extends Notifier<Picture?>
    with _OverlayPicture {
  new(this.arg);

  final StripWindowKey arg;

  @override
  Picture? build() {
    final (trackId, originMs, spanMs, widthPx, editAccent) = arg;
    ref.onDispose(dropPicture);
    final grid = ref.watch(beatGridProvider(trackId));
    if (grid == null || grid.segments.isEmpty) {
      dropPicture();
      return null;
    }
    if (dropInvalidWindow(spanMs, widthPx)) {
      return null;
    }
    final size = _stripSize(widthPx);
    final marks = beatGridXs(
      segments: grid.segments,
      originMs: originMs.toDouble(),
      spanMs: spanMs.toDouble(),
      width: size.width,
    );
    final arrows = phaseMarkXs(
      segments: grid.segments,
      originMs: originMs.toDouble(),
      spanMs: spanMs.toDouble(),
      width: size.width,
    );
    return publishPicture(
      recordBeatGridPicture(
        marks: marks,
        phaseArrows: arrows,
        size: size,
        editAccent: editAccent,
      ),
    );
  }
}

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

final stripBeatGridPictureProvider = NotifierProvider.autoDispose
    .family<StripBeatGridPictureNotifier, Picture?, StripWindowKey>(
      StripBeatGridPictureNotifier.new,
    );

final stripPendingLoopInPictureProvider = NotifierProvider.autoDispose
    .family<StripPendingLoopInPictureNotifier, Picture?, DeckStripWindowKey>(
      StripPendingLoopInPictureNotifier.new,
    );
