
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/providers/route_provider.dart';
import 'package:frame_walk/backend/services/bookmark_store.dart';
import 'package:frame_walk/backend/services/route_manager.dart';

class MemoryBookmarkStore implements BookmarkStore {
  final Map<String, List<String>> data = {};

  @override
  Future<List<String>> read(String uid) async {
    return List.of(data[uid] ?? []);
  }

  @override
  Future<void> write(String uid, List<String> ids) async {
    data[uid] = List.of(ids);
  }

  @override
  Future<void> clear(String uid) async => data.remove(uid);
}

/// Creates a provider without triggering a Firestore request.
///
/// The current provider loads Firestore when seedMockData is false.
/// We seed first, remove those routes, and then add only the test routes.
RouteProvider newProvider(BookmarkStore store) {
  final provider = RouteProvider(
    seedMockData: true,
    bookmarkStore: store,
  );

  for (final route in provider.routes.toList()) {
    provider.removeRoute(route.id);
  }

  provider.addRoute(
    WalkingRoute(id: 'a', name: 'Walk A', stops: [], path: []),
  );
  provider.addRoute(
    WalkingRoute(id: 'b', name: 'Walk B', stops: [], path: []),
  );

  return provider;
}

void main() {
  group('Bookmark persistence', () {
    test('bookmark survives provider recreation (simulated app restart)', () async {
      final store = MemoryBookmarkStore();

      final first = newProvider(store);
      await first.loadBookmarksForUser('alice');

      first.toggleBookmark('a');
      await first.bookmarksSaved;
      first.dispose();

      final restarted = newProvider(store);
      await restarted.loadBookmarksForUser('alice');

      expect(restarted.isBookmarked('a'), isTrue);
      expect(restarted.isBookmarked('b'), isFalse);

      restarted.dispose();
    });

    test('unbookmark also persists', () async {
      final store = MemoryBookmarkStore();

      final provider = newProvider(store);
      await provider.loadBookmarksForUser('alice');

      provider.toggleBookmark('a');
      provider.toggleBookmark('a');
      await provider.bookmarksSaved;

      final restarted = newProvider(store);
      await restarted.loadBookmarksForUser('alice');

      expect(restarted.bookmarkedRoutes, isEmpty);

      provider.dispose();
      restarted.dispose();
    });

    test('bookmarks are isolated by account and cleared on logout', () async {
      final store = MemoryBookmarkStore();
      final provider = newProvider(store);

      await provider.loadBookmarksForUser('alice');
      provider.toggleBookmark('a');
      await provider.bookmarksSaved;

      // Logging out clears the currently displayed bookmarks.
      await provider.loadBookmarksForUser(null);
      expect(provider.bookmarkedRoutes, isEmpty);

      // A different account starts with no bookmarks.
      await provider.loadBookmarksForUser('bob');
      expect(provider.bookmarkedRoutes, isEmpty);

      provider.toggleBookmark('b');
      await provider.bookmarksSaved;

      // Switching back restores Alice's saved bookmark.
      await provider.loadBookmarksForUser('alice');

      expect(provider.isBookmarked('a'), isTrue);
      expect(provider.isBookmarked('b'), isFalse);

      provider.dispose();
    });

    test('unknown route ID does not save a bookmark', () async {
      final store = MemoryBookmarkStore();
      final provider = newProvider(store);

      await provider.loadBookmarksForUser('alice');

      provider.toggleBookmark('missing');
      await provider.bookmarksSaved;

      expect(store.data['alice'], isNull);

      provider.dispose();
    });
  });
}
