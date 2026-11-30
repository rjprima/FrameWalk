import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:frame_walk/firebase_options.dart';
import 'package:frame_walk/models/route_stop.dart';
import 'package:xml/xml.dart';


// Firestore Route Schema
//
// routes/{route_name}: {
//   "stops": [RouteStop, ...],
//   "path": [{
//     "lat": latitude,
//     "lng": longitude,
//   }]
// }
Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final f = File(arguments[0]);
  final xmlString = await f.readAsString();
  final kmldocument = XmlDocument.parse(xmlString);
  final document = kmldocument.rootElement.getElement("Document");

  var route_name_e = document?.getElement("name");
  var route_name = route_name_e?.innerText;

  final markers = document?.findElements("Placemark").toList();
  List<RouteStop> stops = [];
  for (int i = 0; i < markers!.length-1; i++) {
    var curr_id;
    var curr_name;
    var curr_prompt;
    List<String> desc = markers[i].getElement("description")!.innerText.split(";;");
    List<String> coords = markers[i].getElement("Point")!.getElement("coordinates")!.innerText.split(",");
    curr_name = desc[0];
    curr_id = desc[1];
    if (desc.length == 3) {
      curr_prompt = desc[2];
    }
    else {
      curr_prompt = "";
    }
    stops.add(RouteStop(
      id: curr_id,
      name: curr_name,
      prompt: curr_prompt,
      longitude: double.parse(coords[0]),
      latitude: double.parse(coords[1]),
    ));
  }

  List<String> raw_path = document!
    .findAllElements("LineString").toList()[0]
    .getElement("coordinates")!.innerText
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();
  List<Map<String, double>> path = [];
  for (int i = 0; i < raw_path.length; i++) {
    List<String> temp = raw_path[i].split(',');
    path.add({
      "lng": double.parse(temp[0]),
      "lat": double.parse(temp[1]),
    });
  }

  await _firestore.collection("routes").doc(route_name).set({
    "stops": stops.map((s) => s.toMap()).toList(),
    "path": path,
  });

  exit(0);
}

String CreateStopString(String id, String name, String prompt, double lat, double lng) {
  return '''  RouteStop(
    id: \'$id\',
    name: \'$name\',
    prompt: \'$prompt\',
    latitude: \'$lat\',
    longitude: \'$lng\',
  ),\n''';
}

String CreateLatLng(double lat, double lng) {
  return "LatLng($lat, $lng),\n";
}

String FormatString(List<String> stops, List<String> points, name) {
  var ret = "static const List<LatLng> ${name}_route_points = [\n";

  for (int i = 0; i < points.length; i++) {
    ret += "\t$points[i]";
  }

  ret += "];\n\nstatic const List<RouteStop> ${name}_route_stops = [\n";

  for (int i = 0; i < stops.length; i++) {
    ret += stops[i];
  }

  ret += "]\n\nstatic const Route $name = Route(\n";
  ret += "\troute_stops: ${name}_route_stops,\n";
  ret += "\tpath: ${name}_route_points\n";
  ret += ");";

  return ret;
}