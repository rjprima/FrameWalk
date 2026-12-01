import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:frame_walk/firebase_options.dart';
import 'package:frame_walk/models/route_stop.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class RouteInterface {
  final FirebaseFirestore _firestore;

  RouteInterface({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  Future<RouteObj> getRoute(String name) async {
    final route_snapshot = await _firestore.collection('routes').doc(name).get();
    final Map<String, dynamic> internals = route_snapshot.data()!;
    List<dynamic> route_stop_data = internals['stops'];
    List<dynamic> route_path_data = internals['path'];

    return RouteObj(
      id: route_snapshot.id,
      route_stops: route_stop_data.map((route) => RouteStop.fromMap(route)).toList(),
      path: route_path_data.map((point) => LatLng((point['lat'] as num).toDouble(), (point['lng'] as num).toDouble())).toList(),
    );
  }

  Future<List<RouteObj>> getAllRoutes() async {
    List<RouteObj> ret = [];

    final route_collection = await _firestore.collection('routes').get();
    for (final r in route_collection.docs) {
      final Map<String, dynamic> internals = r.data();
      List<dynamic> route_stop_data = internals['stops'];
      List<dynamic> route_path_data = internals['path'];

      ret.add(RouteObj(
      id: r.id,
      route_stops: route_stop_data.map((route) => RouteStop.fromMap(route)).toList(),
      path: route_path_data.map((point) => LatLng((point['lat'] as num).toDouble(), (point['lng'] as num).toDouble())).toList(),
      ));
    }

    return ret;
  }

  Future<List<String>> getRouteNames() async {
    List<String> names = [];

    final route_collection = await _firestore.collection('routes').get();
    for (final r in route_collection.docs) {
      names.add(r.id);
    }

    return names;
  }
}