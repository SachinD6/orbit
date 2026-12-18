import '../db/database.dart';

/// Recent search queries kept in the encrypted database, newest first.
class SearchHistoryStore {
  SearchHistoryStore(this._db);

  final OrbitDatabase _db;

  Future<void> add(String query, {int? usedAt}) => _db.addRecentSearch(
        query,
        usedAt ?? DateTime.now().millisecondsSinceEpoch,
      );

  Future<List<RecentSearchRow>> recentSearches([int limit = 20]) =>
      _db.recentSearches(limit);

  Future<List<String>> recentQueries({int limit = 20}) async => [
        for (final row in await _db.recentSearches(limit)) row.query,
      ];

  Future<void> clear() => _db.clearRecentSearches();

  Future<void> addRecentSearch(String query, int usedAt) =>
      _db.addRecentSearch(query, usedAt);

  Future<void> clearRecentSearches() => clear();
}
