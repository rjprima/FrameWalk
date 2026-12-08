
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/providers/route_provider.dart';
import 'package:frame_walk/backend/services/route_manager.dart';

WalkingRoute makeRoute(
  String id, {
  String? name,
  int minutes = 10,
  double miles = 0.5,
  List<String> tags = const [],
  String description = '',
  bool bookmarked = false,
}) {
  return WalkingRoute(
    id: id,
    name: name ?? 'Route $id',
    description: description,
    stops: [],
    path: [],
    estimatedMinutes: minutes,
    distanceMiles: miles,
    sceneryTags: tags,
    isBookmarked: bookmarked,
  );
}

/// Creates an isolated provider without making a Firestore request.
RouteProvider makeProvider(List<WalkingRoute> routes) {
  final provider = RouteProvider(seedMockData: true);

  // Remove the mock routes seeded by the constructor.
  for (final route in provider.routes.toList()) {
    provider.removeRoute(route.id);
  }

  // Add only the routes needed by this test.
  for (final route in routes) {
    provider.addRoute(route);
  }

  return provider;
}

List<String> ids(List<WalkingRoute> routes) {
  return routes.map((route) => route.id).toList();
}

void main() {
  group('RouteProvider lookup', () {
    late RouteProvider provider;

    setUp(() {
      provider = makeProvider([
        makeRoute('a'),
        makeRoute('b', bookmarked: true),
      ]);
    });

    tearDown(() {
      provider.dispose();
    });

    test('byId returns an existing route', () {
      expect(provider.byId('a')?.id, 'a');
    });

    test('byId returns null for an unknown ID', () {
      expect(provider.byId('nope'), isNull);
    });

    test('byId returns null for null, empty, or blank IDs', () {
      expect(provider.byId(null), isNull);
      expect(provider.byId(''), isNull);
      expect(provider.byId('   '), isNull);
    });

    test('isBookmarked reflects the route bookmark state', () {
      expect(provider.isBookmarked('a'), isFalse);
      expect(provider.isBookmarked('b'), isTrue);
    });

    test('isBookmarked is false for an unknown route', () {
      expect(provider.isBookmarked('nope'), isFalse);
    });
  });

  group('RouteProvider bookmarks', () {
    late RouteProvider provider;
    late int notifications;

    setUp(() {
      provider = makeProvider([
        makeRoute('a'),
        makeRoute('b'),
      ]);

      notifications = 0;
      provider.addListener(() => notifications++);
    });

    tearDown(() {
      provider.dispose();
    });

    test('toggleBookmark bookmarks and unbookmarks a route', () {
      provider.toggleBookmark('a');
      expect(provider.isBookmarked('a'), isTrue);

      provider.toggleBookmark('a');
      expect(provider.isBookmarked('a'), isFalse);
    });

    test('toggleBookmark notifies listeners once per change', () {
      provider.toggleBookmark('a');
      expect(notifications, 1);

      provider.toggleBookmark('a');
      expect(notifications, 2);
    });

    test('unknown route ID does nothing and does not notify', () {
      provider.toggleBookmark('nope');

      expect(notifications, 0);
      expect(provider.bookmarkedRoutes, isEmpty);
    });

    test('bookmarkedRoutes contains only bookmarked routes', () {
      provider.toggleBookmark('b');

      expect(ids(provider.bookmarkedRoutes), ['b']);
    });

    test('bookmarking does not change route order', () {
      provider.toggleBookmark('a');

      expect(ids(provider.routes), ['a', 'b']);
      expect(provider.isBookmarked('b'), isFalse);
    });
  });

  group('RouteProvider route management', () {
    late RouteProvider provider;
    late int notifications;

    setUp(() {
      provider = makeProvider([makeRoute('a')]);

      notifications = 0;
      provider.addListener(() => notifications++);
    });

    tearDown(() {
      provider.dispose();
    });

    test('addRoute adds a route and notifies listeners', () {
      provider.addRoute(makeRoute('b'));

      expect(ids(provider.routes), ['a', 'b']);
      expect(notifications, 1);
    });

    test('addRoute rejects duplicate IDs', () {
      expect(
        () => provider.addRoute(makeRoute('a')),
        throwsArgumentError,
      );

      expect(provider.routes, hasLength(1));
      expect(notifications, 0);
    });

    test('removeRoute removes a route and notifies listeners', () {
      provider.removeRoute('a');

      expect(provider.routes, isEmpty);
      expect(notifications, 1);
    });

    test('removeRoute on an unknown ID does not notify', () {
      provider.removeRoute('nope');

      expect(provider.routes, hasLength(1));
      expect(notifications, 0);
    });

    test('updateRoute updates a route and notifies listeners', () {
      provider.updateRoute(makeRoute('a', name: 'Renamed'));

      expect(provider.byId('a')?.name, 'Renamed');
      expect(notifications, 1);
    });

    test('updateRoute on an unknown ID does not notify', () {
      provider.updateRoute(makeRoute('nope'));

      expect(provider.byId('nope'), isNull);
      expect(notifications, 0);
    });
  });

  group('RouteProvider search', () {
    late RouteProvider provider;

    setUp(() {
      provider = makeProvider([
        makeRoute(
          'a',
          name: 'Red Square Walk',
          minutes: 10,
          miles: 0.5,
          tags: ['Architecture', 'Urban'],
        ),
        makeRoute(
          'b',
          name: 'UW Nature Walk',
          minutes: 20,
          miles: 1.2,
          tags: ['Nature', 'Urban'],
        ),
        makeRoute(
          'c',
          name: 'Waterfront Views',
          minutes: 30,
          miles: 1.8,
          tags: ['Water', 'Nature'],
        ),
        makeRoute(
          'd',
          name: 'Long Hike',
          minutes: 45,
          miles: 2.5,
          tags: ['Nature'],
        ),
      ]);
    });

    tearDown(() {
      provider.dispose();
    });

    test('no arguments returns every route in insertion order', () {
      expect(ids(provider.search()), ['a', 'b', 'c', 'd']);
    });

    test('searches route descriptions', () {
      final descriptionProvider = makeProvider([
        makeRoute(
          'description-test',
          name: 'Campus Route',
          description: 'Beautiful cherry blossoms',
        ),
      ]);

      expect(
        ids(descriptionProvider.search(query: 'CHERRY')),
        ['description-test'],
      );

      descriptionProvider.dispose();
    });

    group('query', () {
      test('matches part of a route name', () {
        expect(ids(provider.search(query: 'walk')), ['a', 'b']);
      });

      test('is case-insensitive', () {
        expect(ids(provider.search(query: 'WATERFRONT')), ['c']);
      });

      test('ignores leading and trailing spaces', () {
        expect(ids(provider.search(query: '  red  ')), ['a']);
      });

      test('returns nothing when no route matches', () {
        expect(provider.search(query: 'zzz'), isEmpty);
      });
    });

    group('duration filter', () {
      test('0-15 min', () {
        expect(ids(provider.search(duration: '0-15 min')), ['a']);
      });

      test('15-30 min', () {
        expect(ids(provider.search(duration: '15-30 min')), ['b', 'c']);
      });

      test('30+ min', () {
        expect(ids(provider.search(duration: '30+ min')), ['d']);
      });

      test('Any duration returns every route', () {
        expect(
          ids(provider.search(duration: RouteProvider.anyDuration)),
          ['a', 'b', 'c', 'd'],
        );
      });

      test('unrecognized duration does not filter', () {
        expect(provider.search(duration: 'bogus'), hasLength(4));
      });
    });

    group('distance filter', () {
      test('Under 1 mi', () {
        expect(ids(provider.search(distance: 'Under 1 mi')), ['a']);
      });

      test('1-2 mi', () {
        expect(ids(provider.search(distance: '1-2 mi')), ['b', 'c']);
      });

      test('2+ mi', () {
        expect(ids(provider.search(distance: '2+ mi')), ['d']);
      });

      test('Any distance returns every route', () {
        expect(
          ids(provider.search(distance: RouteProvider.anyDistance)),
          ['a', 'b', 'c', 'd'],
        );
      });

      test('unrecognized distance does not filter', () {
        expect(provider.search(distance: 'bogus'), hasLength(4));
      });
    });

    group('scenery filter', () {
      test('matches routes containing the requested tag', () {
        expect(ids(provider.search(scenery: 'Nature')), ['b', 'c', 'd']);
      });

      test('is case-insensitive', () {
        expect(ids(provider.search(scenery: 'nature')), ['b', 'c', 'd']);
      });

      test('Any scenery returns every route', () {
        expect(
          ids(provider.search(scenery: RouteProvider.anyScenery)),
          ['a', 'b', 'c', 'd'],
        );
      });

      test('returns nothing when no route has the requested tag', () {
        expect(provider.search(scenery: 'Desert'), isEmpty);
      });
    });

    group('combined filters', () {
      test('all filters must match', () {
        expect(
          ids(
            provider.search(
              query: 'water',
              duration: '15-30 min',
              distance: '1-2 mi',
              scenery: 'Nature',
            ),
          ),
          ['c'],
        );
      });

      test('a failing filter excludes an otherwise matching route', () {
        expect(
          provider.search(
            query: 'nature walk',
            duration: '30+ min',
          ),
          isEmpty,
        );
      });
    });

    test('search results reflect bookmark changes', () {
      provider.toggleBookmark('a');

      expect(
        provider.search(query: 'red').single.isBookmarked,
        isTrue,
      );
    });
  });

  group('RouteProvider search boundaries', () {
    late RouteProvider provider;

    setUp(() {
      provider = makeProvider([
        makeRoute('e', minutes: 15, miles: 1.0),
        makeRoute('f', minutes: 16, miles: 2.0),
        makeRoute('g', minutes: 30, miles: 0.99),
        makeRoute('h', minutes: 31, miles: 2.01),
      ]);
    });

    tearDown(() {
      provider.dispose();
    });

    test('duration boundaries are assigned to the expected buckets', () {
      expect(ids(provider.search(duration: '0-15 min')), ['e']);
      expect(ids(provider.search(duration: '15-30 min')), ['f', 'g']);
      expect(ids(provider.search(duration: '30+ min')), ['h']);
    });

    test('distance boundaries are assigned to the expected buckets', () {
      expect(ids(provider.search(distance: 'Under 1 mi')), ['g']);
      expect(ids(provider.search(distance: '1-2 mi')), ['e', 'f']);
      expect(ids(provider.search(distance: '2+ mi')), ['h']);
    });
  });
}
