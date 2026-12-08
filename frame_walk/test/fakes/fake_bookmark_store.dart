import 'package:frame_walk/backend/services/bookmark_store.dart';

// Bookmarks kept in memory instead of SharedPreferences.
class FakeBookmarkStore implements BookmarkStore {
  final Map<String, List<String>> data = {};
  bool failClear = false;

  @override
  Future<List<String>> read(String userId) async => List.of(data[userId] ?? []);

  @override
  Future<void> write(String userId, List<String> routeIds) async =>
      data[userId] = List.of(routeIds);

  @override
  Future<void> clear(String userId) async {
    if (failClear) throw StateError('Could not clear bookmarks');
    data.remove(userId);
  }
}
