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