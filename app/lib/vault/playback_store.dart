import '../db/database.dart';

/// Remembers playback positions per file node in the encrypted database.
class PlaybackPositionStore {
  PlaybackPositionStore(this._db);

  final OrbitDatabase _db;

  Future<void> save(String nodeId, int positionMs, {int? updatedAt}) =>
      _db.savePlaybackPosition(
        nodeId,
        positionMs,
        updatedAt ?? DateTime.now().millisecondsSinceEpoch,
      );

  Future<PlaybackPositionRow?> positionFor(String nodeId) =>
      _db.playbackPositionFor(nodeId);

  Future<int?> positionMsFor(String nodeId) async =>
      (await _db.playbackPositionFor(nodeId))?.positionMs;

  Future<void> delete(String nodeId) => _db.deletePlaybackPosition(nodeId);

  Future<void> clear(String nodeId) => delete(nodeId);

  Future<void> savePlaybackPosition(
    String nodeId,
    int positionMs,
    int updatedAt,
  ) =>
      _db.savePlaybackPosition(nodeId, positionMs, updatedAt);

  Future<PlaybackPositionRow?> playbackPositionFor(String nodeId) =>
      _db.playbackPositionFor(nodeId);

  Future<void> deletePlaybackPosition(String nodeId) => delete(nodeId);
}
