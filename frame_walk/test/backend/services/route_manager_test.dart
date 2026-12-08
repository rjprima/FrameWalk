
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/services/route_manager.dart';

void main() {
  late RouteManager routeManager;

  setUp(() {
    routeManager = RouteManager();
  });

  group('RouteManager', () {
    test('adds a walking route', () {
      final route = WalkingRoute(
        id: 'route1',
        name: 'UW Campus Walk',
        stops: [],
        path: [],
      );

      routeManager.addRoute(route);

      expect(routeManager.getRoute('route1'), equals(route));
    });

    test('retrieves a route by ID', () {
      routeManager.addRoute(
        WalkingRoute(
          id: 'route1',
          name: 'Red Square Walk',
          stops: [],
          path: [],
        ),
      );

      final result = routeManager.getRoute('route1');

      expect(result, isNotNull);
      expect(result!.name, equals('Red Square Walk'));
    });

    test('returns all available routes', () {
      routeManager.addRoute(
        WalkingRoute(
          id: 'route1',
          name: 'UW Campus Walk',
          stops: [],
          path: [],
        ),
      );

      routeManager.addRoute(
        WalkingRoute(
          id: 'route2',
          name: 'Fountain Walk',
          stops: [],
          path: [],
        ),
      );

      expect(routeManager.getAllRoutes().length, 2);
    });

    test('returns stops for a route', () {
      final route = WalkingRoute(
        id: 'route1',
        name: 'UW Campus Walk',
        stops: [],
        path: [],
      );

      routeManager.addRoute(route);

      expect(routeManager.getStopsForRoute('route1'), route.stops);
    });

    test('removes an existing route', () {
      routeManager.addRoute(
        WalkingRoute(
          id: 'route1',
          name: 'UW Campus Walk',
          stops: [],
          path: [],
        ),
      );

      final removed = routeManager.removeRoute('route1');

      expect(removed, isTrue);
      expect(routeManager.getRoute('route1'), isNull);
    });

    test('rejects duplicate route IDs', () {
      final route = WalkingRoute(
        id: 'route1',
        name: 'UW Campus Walk',
        stops: [],
        path: [],
      );

      routeManager.addRoute(route);

      expect(
        () => routeManager.addRoute(route),
        throwsArgumentError,
      );
    });

    test('rejects empty route IDs', () {
      expect(
        () => routeManager.addRoute(
          WalkingRoute(
            id: '',
            name: 'Invalid Route',
            stops: [],
            path: [],
          ),
        ),
        throwsArgumentError,
      );
    });

    test('rejects empty route names', () {
      expect(
        () => routeManager.addRoute(
          WalkingRoute(
            id: 'route1',
            name: '',
            stops: [],
            path: [],
          ),
        ),
        throwsArgumentError,
      );
    });

    test('returns null for unknown routes', () {
      expect(routeManager.getRoute('unknown'), isNull);
    });

    test('returns empty stops for unknown routes', () {
      expect(routeManager.getStopsForRoute('unknown'), isEmpty);
    });

    test('rejects empty IDs during retrieval', () {
      expect(
        () => routeManager.getRoute(''),
        throwsArgumentError,
      );
    });

    test('rejects empty IDs during removal', () {
      expect(
        () => routeManager.removeRoute(''),
        throwsArgumentError,
      );
    });

    test('returns false when removing an unknown route', () {
      expect(routeManager.removeRoute('unknown'), isFalse);
    });

    test('prevents modifying the returned route list', () {
      routeManager.addRoute(
        WalkingRoute(
          id: 'route1',
          name: 'UW Campus Walk',
          stops: [],
          path: [],
        ),
      );

      expect(
        () => routeManager.getAllRoutes().clear(),
        throwsUnsupportedError,
      );
    });

    test('prevents modifying a route stops list', () {
      final route = WalkingRoute(
        id: 'route1',
        name: 'UW Campus Walk',
        stops: [],
        path: [],
      );

      expect(
        () => route.stops.clear(),
        throwsUnsupportedError,
      );
    });

    test('stores route metadata and filters by scenery tags', () {
      final route = WalkingRoute(
        id: 'uw',
        name: 'UW Campus Walk',
        description: 'Photography walk around campus',
        stops: [],
        path: [],
        estimatedMinutes: 30,
        distanceMiles: 1.2,
        sceneryTags: ['Nature', 'Architecture'],
      );

      routeManager.addRoute(route);

      expect(routeManager.getRoute('uw')!.estimatedMinutes, 30);
      expect(routeManager.getRoute('uw')!.distanceMiles, 1.2);

      expect(routeManager.filterBySceneryTags(['nature']), [route]);
      expect(routeManager.filterBySceneryTags(['urban']), isEmpty);
    });

    test('updates an existing route', () {
      routeManager.addRoute(
        WalkingRoute(
          id: 'uw',
          name: 'Old Name',
          stops: [],
          path: [],
        ),
      );

      final updated = routeManager.getRoute('uw')!.copyWith(
        name: 'New Name',
      );

      expect(routeManager.updateRoute(updated), isTrue);
      expect(routeManager.getRoute('uw')!.name, 'New Name');
    });

    test('bookmarks and unbookmarks a route', () {
      routeManager.addRoute(
        WalkingRoute(
          id: 'uw',
          name: 'UW Walk',
          stops: [],
          path: [],
        ),
      );

      expect(routeManager.setBookmarked('uw', true), isTrue);
      expect(routeManager.getRoute('uw')!.isBookmarked, isTrue);
      expect(routeManager.getBookmarkedRoutes(), hasLength(1));

      expect(routeManager.toggleBookmark('uw'), isTrue);
      expect(routeManager.getRoute('uw')!.isBookmarked, isFalse);
      expect(routeManager.getBookmarkedRoutes(), isEmpty);
    });

    test('prevents modifying scenery tags', () {
      final route = WalkingRoute(
        id: 'uw',
        name: 'UW Walk',
        stops: [],
        path: [],
        sceneryTags: ['Nature'],
      );

      expect(
        () => route.sceneryTags.add('Architecture'),
        throwsUnsupportedError,
      );
    });

    test('rejects invalid route duration', () {
      expect(
        () => WalkingRoute(
          id: 'uw',
          name: 'UW Walk',
          stops: [],
          path: [],
          estimatedMinutes: -1,
        ),
        throwsArgumentError,
      );
    });

    test('rejects invalid route distance', () {
      expect(
        () => WalkingRoute(
          id: 'uw',
          name: 'UW Walk',
          stops: [],
          path: [],
          distanceMiles: -0.5,
        ),
        throwsArgumentError,
      );
    });

    test('rejects non-finite route distance', () {
      expect(
        () => WalkingRoute(
          id: 'uw',
          name: 'UW Walk',
          stops: [],
          path: [],
          distanceMiles: double.infinity,
        ),
        throwsArgumentError,
      );
    });
  });
}
