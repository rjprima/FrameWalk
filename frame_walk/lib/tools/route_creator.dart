import 'package:xml/xml.dart';
import 'dart:io';

void main(List<String> arguments) async {
  final f = File(arguments[0]);
  final xmlString = await f.readAsString();
  final document = XmlDocument.parse(xmlString);

  final markers = document.findElements("Placemark").toList();
  for (int i = 0; i < markers.length-1; i++) {

  }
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