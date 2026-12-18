import '../db/database.dart';

/// Favorites kept in the encrypted database, keyed by node id so moving or
/// renaming a node keeps its star.
class FavoritesStore {
  FavoritesStore(this._db);

  final OrbitDatabase _db;

  Future<Set<String>> favoriteIds() => _db.favoriteIds();

  Stream<Set<String>> watchFavoriteIds() => _db.watchFavoriteIds();

  Future<bool> isFavorite(String nodeId) => _db.isFavorite(nodeId);

  Future<void> addFavorite(String nodeId, {int? createdAt}) =>
      _db.addFavorite(nodeId, createdAt: createdAt);

  Future<void> removeFavorite(String nodeId) => _db.removeFavorite(nodeId);

  Future<bool> toggleFavorite(String nodeId, {int? createdAt}) =>
      _db.toggleFavorite(nodeId, createdAt: createdAt);

  Future<void> setFavorite(String nodeId, bool favorite) async {
    if (favorite) {
      await addFavorite(nodeId);
    } else {
      await removeFavorite(nodeId);
    }
  }

  Future<Set<String>> ids() => favoriteIds();

  Stream<Set<String>> watch() => watchFavoriteIds();

  Future<bool> contains(String nodeId) => isFavorite(nodeId);

  Future<void> add(String nodeId) => addFavorite(nodeId);

  Future<void> remove(String nodeId) => removeFavorite(nodeId);

  Future<bool> toggle(String nodeId) => toggleFavorite(nodeId);
}

/// Nodes hidden from the library. The rows stay intact and readable by id.
class HiddenStore {
  HiddenStore(this._db);

  final OrbitDatabase _db;

  Future<void> setHidden(String nodeId, bool hidden) =>
      _db.setHidden(nodeId, hidden);

  Future<bool> isHidden(String nodeId) => _db.isHidden(nodeId);

  Future<Set<String>> hiddenIds() => _db.hiddenIds();

  Stream<Set<String>> watchHiddenIds() => _db.watchHiddenIds();

  Future<void> hide(String nodeId) => _db.setHidden(nodeId, true);

  Future<void> show(String nodeId) => _db.setHidden(nodeId, false);

  Future<bool> toggle(String nodeId) async {
    final hidden = await _db.isHidden(nodeId);
    await _db.setHidden(nodeId, !hidden);
    return !hidden;
  }

  Future<Set<String>> ids() => hiddenIds();

  Stream<Set<String>> watch() => watchHiddenIds();
}
