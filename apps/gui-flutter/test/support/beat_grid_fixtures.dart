import 'package:gui_flutter/src/rust/api/library.dart'
    show BeatGridData, BeatGridSegmentData;

/// A two-segment 120/100 BPM grid whose first downbeat is source 0.
BeatGridData segmentedBeatGrid() => const BeatGridData(
  bpm: 120,
  firstBeatMs: 0,
  beatsPerBar: 4,
  beatUnit: 4,
  firstDownbeatMs: 0,
  segmentCount: 2,
  segments: [
    BeatGridSegmentData(
      startTimeMs: 0,
      bpm: 120,
      beatsPerBar: 4,
      beatUnit: 4,
      startBeatIndex: 0,
      beatsToNext: 16,
      downbeatOffsetBeats: 0,
    ),
    BeatGridSegmentData(
      startTimeMs: 8000,
      bpm: 100,
      beatsPerBar: 4,
      beatUnit: 4,
      startBeatIndex: 16,
      downbeatOffsetBeats: 1,
    ),
  ],
);
