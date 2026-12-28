// Test doubles for LibraryTransport (FRB opaque). Hand-maintained stubs.
import 'package:gui_flutter/src/rust/api/library.dart';

typedef GetTrackHandler = Future<LibraryTrackSummary?> Function(String trackId);
typedef ListCollectionEntriesHandler =
    Future<List<LibraryTrackSummary>> Function(String collectionId);
typedef TrackPlayCountHandler = Future<int> Function(String trackId);

/// One recorded `LibraryTransport.updateTrackMetadata` call.
///
/// Mirrors the transport signature, so a parameter change to the method (or
/// to this record) is a compile error at the call sites instead of drift.
typedef UpdateTrackMetadataHandler = Future<void> Function(
  UpdateTrackMetadataCall call,
);

typedef UpdateTrackMetadataCall = ({
  String trackId,
  String? title,
  String? artist,
  String? album,
  String? genre,
  double? bpm,
  String? key,
  String? isrc,
  int? rating,
  String? comment,
  int? year,
  int? trackNumber,
  int? discNumber,
  LibraryColorLabel? colorLabel,
});

/// One captured `exportCdjUsb` request.
typedef CdjExportRequest = ({
  String destination,
  List<String> playlists,
  List<String> folders,
  bool refreshFiles,
});

typedef ExportCdjUsbHandler = Future<CdjExportReport> Function(
  CdjExportRequest request,
);

/// Minimal [LibraryTransport] fake: override getTrack / list as needed.
///
/// The transport no longer owns an event stream: library egress is a variant of
/// the one typed `Event` on the shared bus, so a test drives library state with
/// `dispatchBusEvent(ref, event)` (the bus transport itself is opaque FRB and
/// cannot be built from Dart).
class FakeLibraryTransport implements LibraryTransport {
  new({
    this.getTrackHandler,
    this.listCollectionEntriesHandler,
    this.trackPlayCountHandler,
    this.exportCdjUsbHandler,
    this.historySessionPreviewHandler,
    this.resolveTracksForPathsHandler,
    this.renameCollectionHandler,
    this.addFolderCollectionHandler,
    this.importMixxxLibraryHandler,
    this.importRekordboxLibraryHandler,
    this.entries = const [],
    this.collections = const [],
    this.deleteCollectionError,
  });

  GetTrackHandler? getTrackHandler;
  ListCollectionEntriesHandler? listCollectionEntriesHandler;

  /// Resolves [trackPlayCount]; defaults to a successful zero.
  TrackPlayCountHandler? trackPlayCountHandler;

  /// Optional hook so a test can make a save fail (or inspect the one value
  /// being written). Called after the call is recorded; it may throw.
  UpdateTrackMetadataHandler? updateTrackMetadataHandler;
  ExportCdjUsbHandler? exportCdjUsbHandler;
  Future<HistorySessionPreview> Function(String sessionId)?
  historySessionPreviewHandler;
  Future<List<ResolvedLibraryTrack>> Function(List<String> paths)?
  resolveTracksForPathsHandler;
  final List<String> historySessionPreviewCalls = [];
  final List<List<String>> resolveTracksForPathsCalls = [];
  Future<void> Function(String collectionId, String name)?
  renameCollectionHandler;
  Future<AddFolderCollectionResult> Function({
    required String folderPath,
    required bool scanFolderTree,
    String? name,
  })?
  addFolderCollectionHandler;
  Future<MixxxImportReport> Function({required String dbPath})?
  importMixxxLibraryHandler;
  Future<RekordboxImportReport> Function({required String dbPath})?
  importRekordboxLibraryHandler;
  final List<({String collectionId, String name})> renameCollectionCalls = [];
  final List<({String folderPath, bool scanFolderTree, String? name})>
  addFolderCollectionCalls = [];
  final List<String> importMixxxCalls = [];
  final List<String> importRekordboxCalls = [];
  List<LibraryTrackSummary> entries;
  List<LibraryCollectionSummary> collections;

  /// When set, [deleteCollection] throws it after the collection row is gone.
  final Exception? deleteCollectionError;
  final List<String> getTrackCalls = [];
  final List<String> trackPlayCountCalls = [];
  final List<String> refreshTrackCalls = [];
  final List<(String trackId, int slot)> deleteLoopCalls = [];
  final List<String> listCollectionEntriesCalls = [];
  int listCollectionsCalls = 0;
  final List<UpdateTrackMetadataCall> updateTrackMetadataCalls = [];
  final List<CdjExportRequest> exportCdjUsbCalls = [];
  int outstandingGetTracks = 0;
  int maxOutstandingGetTracks = 0;
  var _disposed = false;

  @override
  Future<SamplerBankInfo> createSamplerBank({
    required String name,
    SamplerPlayMode? playMode,
  }) async {
    final bank = SamplerBankInfo(
      id: 'fake-bank-${_createdBanks.length + 1}',
      name: name,
      playMode: playMode,
      sortIndex: _createdBanks.length,
    );
    _createdBanks.add(bank);
    return bank;
  }

  final List<SamplerBankInfo> _createdBanks = [];

  @override
  void dispose() {
    _disposed = true;
  }

  @override
  bool get isDisposed => _disposed;

  @override
  Future<LibraryTrackSummary?> getTrack({required String trackId}) {
    getTrackCalls.add(trackId);
    outstandingGetTracks++;
    if (outstandingGetTracks > maxOutstandingGetTracks) {
      maxOutstandingGetTracks = outstandingGetTracks;
    }
    // Avoid `async` + `return future` + `finally`: Dart runs that finally
    // before the returned future completes, which under-counts concurrency.
    final handler = getTrackHandler;
    try {
      final result = handler != null
          ? handler(trackId)
          : Future<LibraryTrackSummary?>.value(
              LibraryTrackSummary(
                id: trackId,
                displayName: trackId,
                path: '/$trackId.flac',
              ),
            );
      return result.whenComplete(() {
        outstandingGetTracks--;
      });
    } catch (_) {
      outstandingGetTracks--;
      rethrow;
    }
  }

  @override
  Future<List<LibraryTrackSummary>> listCollectionEntries({
    required String collectionId,
  }) {
    listCollectionEntriesCalls.add(collectionId);
    final handler = listCollectionEntriesHandler;
    if (handler != null) {
      return handler(collectionId);
    }
    return Future.value(entries);
  }

  @override
  Future<int> trackPlayCount({required String trackId}) {
    trackPlayCountCalls.add(trackId);
    final handler = trackPlayCountHandler;
    return handler != null ? handler(trackId) : Future<int>.value(0);
  }

  @override
  Future<List<LibraryCollectionSummary>> listCollections() async {
    listCollectionsCalls++;
    return collections;
  }

  @override
  Future<AddFolderCollectionResult> addFolderCollection({
    required String folderPath,
    required bool scanFolderTree,
    String? name,
  }) {
    addFolderCollectionCalls.add((
      folderPath: folderPath,
      scanFolderTree: scanFolderTree,
      name: name,
    ));
    final handler = addFolderCollectionHandler;
    if (handler != null) {
      return handler(
        folderPath: folderPath,
        scanFolderTree: scanFolderTree,
        name: name,
      );
    }
    return Future.error(UnimplementedError('addFolderCollection'));
  }

  @override
  Future<LibraryCollectionSummary> addPlaylistCollection({
    required String name,
    required bool sortable,
  }) async => throw UnimplementedError('addPlaylistCollection');

  @override
  Future<AnalyzeCollectionResult> analyzeCollection({
    required String collectionId,
    required bool force,
    required bool generateStems,
  }) async => throw UnimplementedError('analyzeCollection');

  final List<({String collectionId, List<String> entryIds})>
  updateCollectionEntriesCalls = [];

  /// When set, [updateCollectionEntries] throws it instead of recording.
  Exception? updateCollectionEntriesError;

  @override
  Future<void> updateCollectionEntries({
    required String collectionId,
    required List<String> entryIds,
  }) async {
    final error = updateCollectionEntriesError;
    if (error != null) {
      throw error;
    }
    updateCollectionEntriesCalls.add((
      collectionId: collectionId,
      entryIds: entryIds,
    ));
  }

  final List<({String collectionId, String trackId, int? position})>
  addCollectionEntryCalls = [];

  /// When set, [addCollectionEntry] throws it instead of recording success.
  Exception? addCollectionEntryError;

  @override
  Future<void> addCollectionEntry({
    required String collectionId,
    required String trackId,
    int? position,
  }) async {
    final error = addCollectionEntryError;
    if (error != null) {
      throw error;
    }
    addCollectionEntryCalls.add((
      collectionId: collectionId,
      trackId: trackId,
      position: position,
    ));
  }

  @override
  Future<void> renameCollection({
    required String collectionId,
    required String name,
  }) async {
    final handler = renameCollectionHandler;
    if (handler != null) {
      await handler(collectionId, name);
    }
    renameCollectionCalls.add((collectionId: collectionId, name: name));
    collections = [
      for (final collection in collections)
        if (collection.id == collectionId)
          LibraryCollectionSummary(
            id: collection.id,
            name: name,
            kind: collection.kind,
            path: collection.path,
            trackCount: collection.trackCount,
            sortable: collection.sortable,
          )
        else
          collection,
    ];
  }

  List<String> deleteCollectionCalls = [];

  @override
  Future<void> deleteCollection({required String collectionId}) async {
    deleteCollectionCalls.add(collectionId);
    collections = [
      for (final collection in collections)
        if (collection.id != collectionId) collection,
    ];
    final error = deleteCollectionError;
    if (error != null) {
      throw error;
    }
  }

  final List<({String trackId, bool force})> analyzeTrackCalls = [];

  @override
  Future<void> analyzeTrack({
    required String trackId,
    required bool force,
  }) async {
    analyzeTrackCalls.add((trackId: trackId, force: force));
  }

  @override
  Future<void> applyCueThreshold() async {}

  @override
  Future<void> applyHistorySettings({
    required bool enabled,
    required int sessionIdleMinutes,
    required int minPlaySeconds,
    required double minDeckVolume,
  }) async {}

  @override
  Future<void> applyLibrarySettings({
    required LibraryAnalysisDurationSetting analysisDuration,
    required String stemsFormat,
    required String stemsModel,
    required String stemsScnetOverlap,
    required bool tagWriteBack,
  }) async {}

  @override
  Future<void> clearModelCache() async {}

  @override
  Future<void> clearStemCache() async {}

  @override
  Future<void> clearWaveformCache() async {}

  @override
  Future<void> deleteHistorySession({required String sessionId}) async {}

  @override
  Future<void> deleteLoop({required String trackId, required int slot}) async {
    deleteLoopCalls.add((trackId, slot));
  }

  @override
  Future<CdjExportReport> exportCdjUsb({
    required String destination,
    required List<String> playlists,
    required List<String> folders,
    required bool refreshFiles,
  }) {
    final request = (
      destination: destination,
      playlists: playlists,
      folders: folders,
      refreshFiles: refreshFiles,
    );
    exportCdjUsbCalls.add(request);
    final handler = exportCdjUsbHandler;
    if (handler != null) {
      return handler(request);
    }
    throw UnimplementedError('exportCdjUsb');
  }

  @override
  Future<String> renderHistorySession({
    required String sessionId,
    required HistoryExportFormatSetting format,
  }) async => '';

  @override
  Future<void> exportHistorySession({
    required String sessionId,
    required HistoryExportFormatSetting format,
    required String destPath,
  }) async {}

  @override
  Future<void> generateStems({required String trackId}) async {}

  @override
  Future<BeatGridData?> getBeatGrid({required String trackId}) async => null;

  @override
  Future<WaveformPeaks?> getWaveformOverview({required String trackId}) async =>
      null;

  @override
  Future<WaveformPeaks> getWaveformWindow({
    required String trackId,
    required int startMs,
    required int endMs,
    required int buckets,
  }) async => throw UnimplementedError('getWaveformWindow');

  @override
  Future<bool> historyCanResume() async => false;

  @override
  Future<void> historyDeclineRestore() async {}

  @override
  Future<String> historyDir() async => '';

  @override
  Future<void> historyNewSession() async {}

  @override
  Future<HistoryRestorePromptInfo?> historyRestorePrompt() async => null;

  @override
  Future<void> historyRestoreSession({required String sessionId}) async {}

  @override
  Future<void> historyResumeSession() async {}

  @override
  Future<HistorySessionPreview> historySessionPreview({
    required String sessionId,
  }) {
    historySessionPreviewCalls.add(sessionId);
    final handler = historySessionPreviewHandler;
    if (handler != null) {
      return handler(sessionId);
    }
    return Future.value(const HistorySessionPreview(tracks: []));
  }

  @override
  Future<List<HistoryEntryInfo>> historySessionEntries({
    required String sessionId,
  }) async => const [];

  @override
  Future<MixxxImportReport> importMixxxLibrary({required String dbPath}) {
    importMixxxCalls.add(dbPath);
    final handler = importMixxxLibraryHandler;
    if (handler != null) {
      return handler(dbPath: dbPath);
    }
    return Future.error(UnimplementedError('importMixxxLibrary'));
  }

  @override
  Future<RekordboxImportReport> importRekordboxLibrary({
    required String dbPath,
  }) {
    importRekordboxCalls.add(dbPath);
    final handler = importRekordboxLibraryHandler;
    if (handler != null) {
      return handler(dbPath: dbPath);
    }
    return Future.error(UnimplementedError('importRekordboxLibrary'));
  }

  @override
  Future<List<HistorySessionSummary>> listHistorySessions() async => const [];

  @override
  Future<List<SamplerBankInfo>> listSamplerBanks() async => const [];

  @override
  Future<void> refreshTrack({required String trackId}) async {
    refreshTrackCalls.add(trackId);
  }

  @override
  Future<void> renameHistorySession({
    required String sessionId,
    required String title,
  }) async {}

  @override
  Future<List<ResolvedLibraryTrack>> resolveTracksForPaths({
    required List<String> paths,
  }) {
    resolveTracksForPathsCalls.add(paths);
    final handler = resolveTracksForPathsHandler;
    if (handler != null) {
      return handler(paths);
    }
    return Future.value(const []);
  }

  @override
  Future<void> revealHistoryFolder() async {}

  @override
  Future<void> saveBeatGrid({
    required String trackId,
    required double bpm,
    required double firstBeatSecs,
    required bool replace,
  }) async {}

  @override
  Future<LibraryCollectionSummary> saveHistoryAsPlaylist({
    required String sessionId,
    required String name,
    required bool sortable,
  }) async => throw UnimplementedError('saveHistoryAsPlaylist');

  @override
  Future<void> saveLoop({
    required String trackId,
    required int slot,
    required int inMs,
    required int outMs,
  }) async {}

  @override
  Future<StorageUsage> storageUsage() async =>
      throw UnimplementedError('storageUsage');

  @override
  Future<int> syncStemCache() async => 0;

  @override
  Future<void> updateTrackMetadata({
    required String trackId,
    String? title,
    String? artist,
    String? album,
    String? genre,
    double? bpm,
    String? key,
    String? isrc,
    int? rating,
    String? comment,
    int? year,
    int? trackNumber,
    int? discNumber,
    LibraryColorLabel? colorLabel,
  }) async {
    final call = (
      trackId: trackId,
      title: title,
      artist: artist,
      album: album,
      genre: genre,
      bpm: bpm,
      key: key,
      isrc: isrc,
      rating: rating,
      comment: comment,
      year: year,
      trackNumber: trackNumber,
      discNumber: discNumber,
      colorLabel: colorLabel,
    );
    updateTrackMetadataCalls.add(call);
    final handler = updateTrackMetadataHandler;
    if (handler != null) {
      await handler(call);
    }
  }
}
