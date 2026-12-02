import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:frame_walk/backend/services/walk_photo_service.dart';
import 'package:frame_walk/models/location_point.dart';
import 'package:frame_walk/models/walk_photo.dart';
import 'package:frame_walk/models/walked_route.dart';

import 'fake_photo_storage.dart';

// Everything FrameWalk stores for one user, written straight to the fakes as
// the app would have saved it: the account and its username reservation, two
// completed walks of the same route (each with 2 photos and 2 GPS points), an
// active walk (2 GPS points), and one image file with no metadata, as an
// earlier save that couldn't remove a file leaves behind.
class SeededAccount {
  SeededAccount(this.uid, this.username)
    : walkIds = ['$uid-monday', '$uid-friday', '$uid-active'];

  final String uid;
  final String username;
  final List<String> walkIds;
  final List<String> photoPaths = [];
  late final String orphanPath;

  // users/{uid} + 3 walks + 4 photo records + 6 GPS points.
  static const documentCount = 1 + 3 + 4 + 6;

  // 4 photos + the orphan.
  static const fileCount = 5;
}

final Uint8List _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2]);

Future<SeededAccount> seedAccountData(
  FirebaseFirestore firestore,
  FakePhotoStorage storage, {
  required String uid,
  required String username,
}) async {
  final seeded = SeededAccount(uid, username);
  final account = firestore.collection('users').doc(uid);
  await firestore.collection('usernames').doc(username.toLowerCase()).set({
    'uid': uid,
  });
  await account.set({
    'username': username,
    'email': '$uid@example.com',
    'routesCompleted': 2,
    'photosTaken': 4,
  });

  for (final walkId in seeded.walkIds) {
    final active = walkId.endsWith('-active');
    final walk = WalkedRoute(
      id: walkId,
      userId: uid,
      routeId: 'red',
      routeTitle: 'Red Square Walk',
      status: active ? WalkStatus.active : WalkStatus.completed,
      startedAt: DateTime(2026, 11, 10, 9),
      completedAt: active ? null : DateTime(2026, 11, 10, 10),
      stops: const [
        WalkedStop(
          stopId: 'red_1',
          stopName: 'Red Square',
          latitude: 47.6559,
          longitude: -122.3078,
          prompt: 'Find a pattern.',
        ),
      ],
    );
    final walkDoc = account.collection('walks').doc(walkId);
    await walkDoc.set(walk.toMap());
    for (var i = 0; i < 2; i++) {
      final point = LocationPoint(
        id: 'p00000$i',
        sequence: i,
        latitude: 47.65,
        longitude: -122.3,
        accuracyMeters: 5,
        recordedAt: DateTime(2026, 11, 10, 9, i),
      );
      await walkDoc
          .collection('locationPoints')
          .doc(point.id)
          .set(point.toMap());
    }
    if (active) continue;
    for (var i = 0; i < 2; i++) {
      final photoId = '$walkId-photo$i';
      final path = WalkPhotoService.storagePathFor(uid, walkId, photoId);
      final photo = WalkPhoto(
        photoId: photoId,
        userId: uid,
        walkedRouteId: walkId,
        storagePath: path,
        stopId: 'red_1',
        uploadedAt: DateTime(2026, 11, 10, 11),
        contentType: 'image/jpeg',
        sizeBytes: _jpeg.length,
      );
      await walkDoc.collection('photos').doc(photoId).set(photo.toMap());
      storage.files[path] = StoredFile(_jpeg, 'image/jpeg', const {});
      seeded.photoPaths.add(path);
    }
  }
  seeded.orphanPath = WalkPhotoService.storagePathFor(
    uid,
    seeded.walkIds.first,
    'orphan',
  );
  storage.files[seeded.orphanPath] = StoredFile(_jpeg, 'image/jpeg', const {});
  return seeded;
}

// Every Firestore document of the account: users/{uid} and everything under
// it. Subcollections outlive their parent document in Firestore, so they're
// checked by walk ID even once the walks are gone.
Future<List<String>> accountDocuments(
  FirebaseFirestore firestore,
  SeededAccount account,
) async {
  final user = firestore.collection('users').doc(account.uid);
  final paths = <String>[
    if ((await user.get()).exists) user.path,
    for (final doc in (await user.collection('walks').get()).docs)
      doc.reference.path,
  ];
  for (final walkId in account.walkIds) {
    for (final sub in ['photos', 'locationPoints']) {
      final docs = await user
          .collection('walks')
          .doc(walkId)
          .collection(sub)
          .get();
      paths.addAll(docs.docs.map((doc) => doc.reference.path));
    }
  }
  return paths;
}

// The account's files in the (fake) Storage bucket.
Iterable<String> accountFiles(FakePhotoStorage storage, String uid) =>
    storage.files.keys.where((path) => path.startsWith('users/$uid/'));
