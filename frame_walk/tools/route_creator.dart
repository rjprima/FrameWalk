import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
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
  await FirebaseAuth.instance.signInAnonymously();
  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  final f = File(arguments[0]);
  final xmlString = await f.readAsString();
  final kmldocument = XmlDocument.parse(xmlString);
  final document = kmldocument.rootElement.getElement("Document");

  var routeNameE = document?.getElement("name");
  var routeName = routeNameE?.innerText;

  final markers = document?.findElements("Placemark").toList();
  List<RouteStop> stops = [];
  for (int i = 0; i < markers!.length-1; i++) {
    String currID;
    String currName;
    String currPrompt;
    List<String> desc = markers[i].getElement("description")!.innerText.split(";;");
    List<String> coords = markers[i].getElement("Point")!.getElement("coordinates")!.innerText.split(",");
    currName = desc[0];
    currID = desc[1];
    if (desc.length == 3) {
      currPrompt = desc[2];
    }
    else {
      currPrompt = "";
    }
    stops.add(RouteStop(
      id: currID,
      name: currName,
      prompt: currPrompt,
      longitude: double.parse(coords[0]),
      latitude: double.parse(coords[1]),
    ));
  }

  List<String> rawPath = document!
    .findAllElements("LineString").toList()[0]
    .getElement("coordinates")!.innerText
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();
  List<Map<String, double>> path = [];
  for (int i = 0; i < rawPath.length; i++) {
    List<String> temp = rawPath[i].split(',');
    path.add({
      "lng": double.parse(temp[0]),
      "lat": double.parse(temp[1]),
    });
  }

  await firestore.collection("routes").doc(routeName).set({
    "stops": stops.map((s) => s.toMap()).toList(),
    "path": path,
  });

  exit(0);
}