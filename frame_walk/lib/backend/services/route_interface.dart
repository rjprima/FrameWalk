import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:frame_walk/models/route_stop.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class RouteInterface {
  final FirebaseFirestore _firestore;

  RouteInterface({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  // returns a RouteObj (see route_stop.dart) by name/ID which are currently identical
  Future<RouteObj?> getRoute(String name) async {
    final routeSnapshot = await _firestore.collection('routes').doc(name).get();
    if (routeSnapshot.data() == null) {
      return null;
    }
    final Map<String, dynamic> internals = routeSnapshot.data()!;
    List<dynamic> routeStopData = internals['stops'];
    List<dynamic> routePathData = internals['path'];

    return RouteObj(
      id: routeSnapshot.id,
      routeStops: routeStopData.map((route) => RouteStop.fromMap(route)).toList(),
      path: routePathData.map((point) => LatLng((point['lat'] as num).toDouble(), (point['lng'] as num).toDouble())).toList(),
    );
  }

  // returns all Routes in the form of a list of RouteObjs (see route_stop.dart)
  Future<List<RouteObj>> getAllRoutes() async {
    List<RouteObj> ret = [];

    final routeCollection = await _firestore.collection('routes').get();
    for (final r in routeCollection.docs) {
      final Map<String, dynamic> internals = r.data();
      List<dynamic> routeStopData = internals['stops'];
      List<dynamic> routePathData = internals['path'];

      ret.add(RouteObj(
      id: r.id,
      routeStops: routeStopData.map((route) => RouteStop.fromMap(route)).toList(),
      path: routePathData.map((point) => LatLng((point['lat'] as num).toDouble(), (point['lng'] as num).toDouble())).toList(),
      ));
    }

    return ret;
  }

  //returns the names/IDs (currently identical) of all routes
  Future<List<String>> getRouteNames() async {
    List<String> names = [];

    final routeCollection = await _firestore.collection('routes').get();
    for (final r in routeCollection.docs) {
      names.add(r.id);
    }

    return names;
  }
}