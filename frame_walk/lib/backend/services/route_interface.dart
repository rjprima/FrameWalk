import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:frame_walk/models/route_stop.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:frame_walk/backend/services/route_manager.dart';

class RouteInterface {
  final FirebaseFirestore _firestore;

  RouteInterface({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  // returns all Routes in the form of a list of RouteObjs (see route_stop.dart)
  Future<List<WalkingRoute>> getAllRoutes() async {
    List<WalkingRoute> ret = [];

    final routeCollection = await _firestore.collection('routes').get();
    for (final r in routeCollection.docs) {
      final Map<String, dynamic> internals = r.data();
      List<dynamic> routeStopData = internals['stops'];
      List<dynamic> routePathData = internals['path'];

      ret.add(WalkingRoute(
      id: r.id,
      name: r.id,
      stops: routeStopData.map((route) => RouteStop.fromMap(route)).toList(),
      path: routePathData.map((point) => LatLng((point['lat'] as num).toDouble(), (point['lng'] as num).toDouble())).toList(),
      distanceMiles: double.parse(internals['distanceMiles'].toStringAsFixed(2)),
      estimatedMinutes: internals['estimatedMinutes'],
      sceneryTags: internals['tags'].cast<String>(),
      ));
    }

    return ret;
  }
}