import 'package:google_maps_flutter/google_maps_flutter.dart';

//can change this
class RouteStop {
  final String id;
  final String name;
  final String prompt;

  // Coordinates for displaying this stop on the map.
  final double latitude;
  final double longitude;

  const RouteStop({
    required this.id,
    required this.name,
    required this.prompt,
    required this.latitude,
    required this.longitude,
  });

  // serialize for Firestore
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'prompt': prompt,
    'latitude': latitude,
    'longitude': longitude,
  };

  //deserialize from Firestore
  factory RouteStop.fromMap(Map<String, dynamic> map) => RouteStop(
    id: map['id'] as String,
    name: map['name'] as String,
    prompt: map['prompt'] as String,
    latitude: (map['latitude'] as num).toDouble(),
    longitude: (map['longitude'] as num).toDouble(),
  );
}

//separates routeStops from points for more accurate routes
class RouteObj {
  final String id;
  final List<RouteStop> routeStops;
  final List<LatLng> path;

  const RouteObj({
    required this.id,
    required this.routeStops,
    required this.path,
  });
}