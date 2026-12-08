import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/providers/profile_provider.dart';
import 'package:frame_walk/backend/services/auth_service.dart';
import 'package:frame_walk/backend/services/walk_photo_service.dart';
import 'package:frame_walk/backend/services/walk_repository.dart';
import 'package:frame_walk/models/route_stop.dart';
import 'package:frame_walk/models/walk_photo.dart';
import 'package:frame_walk/models/walked_route.dart';
import 'package:mock_exceptions/mock_exceptions.dart';

import '../../fakes/account_fixtures.dart';
import '../../fakes/fake_bookmark_store.dart';
import '../../fakes/fake_deletable_user.dart';
import '../../fakes/fake_photo_storage.dart';

const uid = 'user-1';
const email = 'walker@example.com';

const stops = [
  RouteStop(
    id: 'red_1',
    name: 'Red Square',
    prompt: 'Find a pattern.',
    latitude: 47.6559,
    longitude: -122.3078,
  ),
  RouteStop(
    id: 'red_2',
    name: 'Suzzallo Library',
    prompt: 'Light and shadow.',
    latitude: 47.6553,
    longitude: -122.3099,
  ),
];

MockFirebaseAuth signedInAuth() => MockFirebaseAuth(
  signedIn: true,
  mockUser: MockUser(uid: uid, email: email),
);

// Writes the account document the way AuthService.createAccount does.
Future<void> seedAccount(
  FakeFirebaseFirestore firestore, {
  String username = 'walker',
  int routesCompleted = 0,
  int photosTaken = 0,
}) {
  return firestore.collection('users').doc(uid).set({
    'username': username,
    'email': email,
    'routesCompleted': routesCompleted,
    'photosTaken': photosTaken,
  });
}

// Starts and finishes a walk through WalkRepository, as ActiveWalkPage does.
Future<WalkedRoute> completeWalk(
  WalkRepository repository, {
  required DateTime startedAt,
  String routeId = 'red',
}) async {
  final walk = WalkedRoute.start(
    id: repository.newWalkId(uid),
    userId: uid,
    routeId: routeId,
    routeTitle: 'Route $routeId',
    stops: stops,
    startedAt: startedAt,
  );
  await repository.createWalk(walk);
  final done = walk.copyWith(
    status: WalkStatus.completed,
    completedAt: startedAt.add(const Duration(minutes: 30)),
  );
  await repository.completeWalk(done);
  return done;
}

// Bytes WalkPhotoService.preparePhoto accepts as a JPEG.
Uint8List jpeg() => Uint8List(64)..setAll(0, [0xFF, 0xD8, 0xFF, 0xE0]);

// Writes photo records directly, as saves did before the account's
// photosTaken counter existed, so the counter is left unchanged.
Future<void> seedLegacyPhotos(
  FakeFirebaseFirestore firestore,
  String walkId,
  int count, {
  String userId = uid,
}) async {
  for (var i = 0; i < count; i++) {
    final photoId = 'legacy-$walkId-$i';
    await firestore
        .collection('users')
        .doc(userId)
        .collection('walks')
        .doc(walkId)
        .collection('photos')
        .doc(photoId)
        .set(
          WalkPhoto(
            photoId: photoId,
            userId: userId,
            walkedRouteId: walkId,
            storagePath: WalkPhotoService.storagePathFor(
              userId,
              walkId,
              photoId,
            ),
            uploadedAt: DateTime(2026, 10, 1),
            contentType: 'image/jpeg',
            sizeBytes: 64,
          ).toMap(),
        );
  }
}

Future<int?> storedPhotoCount(FakeFirebaseFirestore firestore) async {
  // Lets the provider's unawaited correction write finish first.
  await Future<void>.delayed(Duration.zero);
  final doc = await firestore.collection('users').doc(uid).get();
  return (doc.data()!['photosTaken'] as num?)?.toInt();
}

List<String> ids(List<WalkedRoute> walks) => walks.map((w) => w.id).toList();

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseAuth auth;
  late WalkRepository repository;

  // Provider that only loads when refresh is called, so tests control timing.
  ProfileProvider makeProvider({WalkRepository? walkRepository}) =>
      ProfileProvider(
        authService: AuthService(auth: auth, firestore: firestore),
        walkRepository: walkRepository ?? repository,
        listenToAuthChanges: false,
      );

  setUp(() {
    firestore = FakeFirebaseFirestore();
    auth = signedInAuth();
    repository = WalkRepository(firestore: firestore);
  });

  // This group tests that ProfileProviders are constructed as expected
  group('construction', () {
    test('starts with no data before the first refresh', () {
      final provider = makeProvider();
      expect(provider.status, ProfileStatus.initial);
      expect(provider.isLoading, isFalse);
      expect(provider.errorMessage, isNull);
      expect(provider.account, isNull);
      expect(provider.username, isNull);
      expect(provider.email, isNull);
      expect(provider.walkedRoutes, isEmpty);
      expect(provider.routesCompleted, 0);
      expect(provider.photosUploaded, 0);
    });
  });

  // Tests that the account and walks load for the signed-in user
  group('loading', () {
    test('exposes the account information', () async {
      await seedAccount(firestore, username: 'walker');
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.account?.uid, uid);
      expect(provider.username, 'walker');
      expect(provider.email, email);
      expect(provider.errorMessage, isNull);
    });

    test('exposes completed walks, newest first', () async {
      await seedAccount(firestore);
      final older = await completeWalk(
        repository,
        startedAt: DateTime(2026, 11, 1, 9),
      );
      final newer = await completeWalk(
        repository,
        startedAt: DateTime(2026, 11, 2, 9),
        routeId: 'blue',
      );
      final provider = makeProvider();

      await provider.refresh();

      expect(ids(provider.walkedRoutes), [newer.id, older.id]);
    });

    test('leaves out walks that are still active', () async {
      await seedAccount(firestore);
      await repository.createWalk(
        WalkedRoute.start(
          id: repository.newWalkId(uid),
          userId: uid,
          routeId: 'red',
          routeTitle: 'Route red',
          stops: stops,
          startedAt: DateTime(2026, 11, 1, 9),
        ),
      );
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.walkedRoutes, isEmpty);
    });

    test(
      'a new account with no walks has empty history and zero stats',
      () async {
        await seedAccount(firestore);
        final provider = makeProvider();

        await provider.refresh();

        expect(provider.walkedRoutes, isEmpty);
        expect(provider.routesCompleted, 0);
        expect(provider.photosUploaded, 0);
      },
    );

    test('walkedRoutes cannot be modified by the UI', () async {
      await seedAccount(firestore);
      await completeWalk(repository, startedAt: DateTime(2026, 11, 1, 9));
      final provider = makeProvider();
      await provider.refresh();

      expect(() => provider.walkedRoutes.clear(), throwsUnsupportedError);
    });

    test('is loading while a refresh is in progress', () async {
      await seedAccount(firestore);
      final provider = makeProvider();

      final pending = provider.refresh();
      expect(provider.isLoading, isTrue);
      await pending;
      expect(provider.isLoading, isFalse);
    });
  });

  // Tests that the route count comes from the account's counter and the
  // photo count from the saved photo records
  group('statistics', () {
    test('expose the stored route count and the counted photos', () async {
      await seedAccount(firestore, routesCompleted: 4, photosTaken: 11);
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.routesCompleted, 4);
      // No photo records exist, so the stored 11 was wrong.
      expect(provider.photosUploaded, 0);
    });

    test(
      'count defaults to zero for an account saved without counters',
      () async {
        await firestore.collection('users').doc(uid).set({
          'username': 'walker',
          'email': email,
        });
        final provider = makeProvider();

        await provider.refresh();

        expect(provider.status, ProfileStatus.loaded);
        expect(provider.routesCompleted, 0);
        expect(provider.photosUploaded, 0);
      },
    );
  });

  // Tests that missing sign-in or account data is reported, not thrown
  group('missing data', () {
    test('signed out: no data and signedOut status', () async {
      auth = MockFirebaseAuth();
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.account, isNull);
      expect(provider.walkedRoutes, isEmpty);
      expect(provider.errorMessage, isNull);
    });

    test('signed in with no account document: error with a message', () async {
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.error);
      expect(provider.account, isNull);
      expect(provider.errorMessage, isNotNull);
    });

    test('signing out clears the previous user\'s data', () async {
      await seedAccount(firestore);
      await completeWalk(repository, startedAt: DateTime(2026, 11, 1, 9));
      final provider = makeProvider();
      await provider.refresh();

      await auth.signOut();
      await provider.refresh();

      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.account, isNull);
      expect(provider.walkedRoutes, isEmpty);
      expect(provider.routesCompleted, 0);
    });
  });

  // Tests that read failures become an error state instead of an exception
  group('errors', () {
    test('a failed account read reports an error', () async {
      await seedAccount(firestore);
      whenCalling(Invocation.method(#get, null))
          .on(firestore.collection('users').doc(uid))
          .thenThrow(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          );
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.error);
      expect(provider.errorMessage, isNotNull);
    });

    test('a failed walks read reports an error', () async {
      await seedAccount(firestore);
      final provider = makeProvider(
        walkRepository: _FailingWalkRepository(firestore),
      );

      await provider.refresh();

      expect(provider.status, ProfileStatus.error);
      expect(provider.errorMessage, isNotNull);
    });

    test('a failed refresh keeps the last loaded data', () async {
      await seedAccount(firestore, routesCompleted: 2);
      final failing = _FailingWalkRepository(firestore)..shouldFail = false;
      final provider = makeProvider(walkRepository: failing);
      await provider.refresh();

      failing.shouldFail = true;
      await provider.refresh();

      expect(provider.status, ProfileStatus.error);
      expect(provider.username, 'walker');
      expect(provider.routesCompleted, 2);
    });

    test('a successful refresh after an error clears the error', () async {
      await seedAccount(firestore);
      final failing = _FailingWalkRepository(firestore);
      final provider = makeProvider(walkRepository: failing);
      await provider.refresh();
      expect(provider.status, ProfileStatus.error);

      failing.shouldFail = false;
      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.errorMessage, isNull);
    });
  });

  // Tests that the real walk and photo workflows show up after a refresh
  group('staying up to date', () {
    test('completing a walk updates the history and route count', () async {
      await seedAccount(firestore);
      final provider = makeProvider();
      await provider.refresh();
      expect(provider.routesCompleted, 0);

      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 11, 1, 9),
      );
      await provider.refresh();

      expect(provider.routesCompleted, 1);
      expect(ids(provider.walkedRoutes), [walk.id]);
    });

    test('uploading photos updates the photo count', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 11, 1, 9),
      );
      final photos = WalkPhotoService(
        auth: auth,
        firestore: firestore,
        storage: FakePhotoStorage(),
        walkRepository: repository,
      );
      final provider = makeProvider();
      await provider.refresh();
      expect(provider.photosUploaded, 0);

      await photos.uploadPhotos(walk.id, [
        photos.preparePhoto(jpeg()),
        photos.preparePhoto(jpeg(), stopId: 'red_1'),
      ]);
      await provider.refresh();
      expect(provider.photosUploaded, 2);

      await photos.uploadPhotos(walk.id, [photos.preparePhoto(jpeg())]);
      await provider.refresh();
      expect(provider.photosUploaded, 3);
    });

    test('route and photo counts stay consistent with each other', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 11, 1, 9),
      );
      final photos = WalkPhotoService(
        auth: auth,
        firestore: firestore,
        storage: FakePhotoStorage(),
        walkRepository: repository,
      );
      await photos.uploadPhotos(walk.id, [photos.preparePhoto(jpeg())]);
      await completeWalk(repository, startedAt: DateTime(2026, 11, 2, 9));
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.routesCompleted, provider.walkedRoutes.length);
      expect(provider.routesCompleted, 2);
      expect(provider.photosUploaded, 1);
    });
  });

  // Tests that the photo count matches the saved photos, including ones
  // saved before the account's photosTaken counter existed
  group('photo count', () {
    late WalkPhotoService photos;

    setUp(() {
      photos = WalkPhotoService(
        auth: auth,
        firestore: firestore,
        storage: FakePhotoStorage(),
        walkRepository: repository,
      );
    });

    test('includes photos saved before the counter existed', () async {
      await seedAccount(firestore);
      final first = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      final second = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 2, 9),
      );
      await seedLegacyPhotos(firestore, first.id, 2);
      await seedLegacyPhotos(firestore, second.id, 1);
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.photosUploaded, 3);
      // The stored counter is corrected too.
      expect(await storedPhotoCount(firestore), 3);
    });

    test('a user with no photos sees 0 and nothing is written', () async {
      await seedAccount(firestore);
      await completeWalk(repository, startedAt: DateTime(2026, 10, 1, 9));
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.photosUploaded, 0);
      expect(await storedPhotoCount(firestore), 0);
    });

    test('a user with no walks sees 0', () async {
      await seedAccount(firestore);
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.photosUploaded, 0);
    });

    test('a stored count that is too high is corrected', () async {
      await seedAccount(firestore, photosTaken: 7);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 2);
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.photosUploaded, 2);
      expect(await storedPhotoCount(firestore), 2);
    });

    test(
      'uploading one and then several photos adds to older photos',
      () async {
        await seedAccount(firestore);
        final walk = await completeWalk(
          repository,
          startedAt: DateTime(2026, 10, 1, 9),
        );
        await seedLegacyPhotos(firestore, walk.id, 2);
        final provider = makeProvider();
        await provider.refresh();
        expect(provider.photosUploaded, 2);

        await photos.uploadPhotos(walk.id, [photos.preparePhoto(jpeg())]);
        await provider.refresh();
        expect(provider.photosUploaded, 3);

        await photos.uploadPhotos(walk.id, [
          photos.preparePhoto(jpeg()),
          photos.preparePhoto(jpeg(), stopId: 'red_1'),
        ]);
        await provider.refresh();
        expect(provider.photosUploaded, 5);
        expect(await storedPhotoCount(firestore), 5);
      },
    );

    test('deleting photos lowers the count, older photos included', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 2);
      final [saved] = await photos.uploadPhotos(walk.id, [
        photos.preparePhoto(jpeg()),
      ]);
      final provider = makeProvider();
      await provider.refresh();
      expect(provider.photosUploaded, 3);

      await photos.deletePhoto(walk.id, saved.photoId);
      await photos.deletePhoto(walk.id, 'legacy-${walk.id}-0');
      await provider.refresh();

      expect(provider.photosUploaded, 1);
      expect(await storedPhotoCount(firestore), 1);
    });

    test('photos from different routes are added up', () async {
      await seedAccount(firestore);
      final red = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      final blue = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 2, 9),
        routeId: 'blue',
      );
      await seedLegacyPhotos(firestore, red.id, 2);
      await photos.uploadPhotos(blue.id, [photos.preparePhoto(jpeg())]);
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.photosUploaded, 3);
    });

    test('each walk of the same route is counted once', () async {
      await seedAccount(firestore);
      final first = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      final again = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 8, 9),
      );
      await seedLegacyPhotos(firestore, first.id, 2);
      await photos.uploadPhotos(again.id, [
        photos.preparePhoto(jpeg()),
        photos.preparePhoto(jpeg()),
        photos.preparePhoto(jpeg()),
      ]);
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.walkedRoutes, hasLength(2));
      expect(provider.photosUploaded, 5);
      expect(await storedPhotoCount(firestore), 5);
    });

    test('refreshing again does not count anything twice', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 3);
      final provider = makeProvider();

      for (var i = 0; i < 3; i++) {
        await provider.refresh();
        expect(provider.photosUploaded, 3);
        expect(await storedPhotoCount(firestore), 3);
      }
    });

    test("another user's photos are not counted", () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 1);
      // Under another account, and a record in this walk that isn't this
      // user's (firestore.rules prevent that, but it must not count).
      await seedLegacyPhotos(firestore, 'their-walk', 4, userId: 'user-2');
      await firestore
          .collection('users')
          .doc(uid)
          .collection('walks')
          .doc(walk.id)
          .collection('photos')
          .doc('stray')
          .set({'userId': 'user-2'});
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.photosUploaded, 1);
    });

    test('a large difference is corrected within the rules\' limit', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 450);
      final provider = makeProvider();

      await provider.refresh();
      expect(provider.photosUploaded, 450);
      expect(await storedPhotoCount(firestore), 400);

      await provider.refresh();
      expect(provider.photosUploaded, 450);
      expect(await storedPhotoCount(firestore), 450);
    });

    test('if counting fails, the stored count is shown, not 0', () async {
      await seedAccount(firestore, photosTaken: 5);
      await completeWalk(repository, startedAt: DateTime(2026, 10, 1, 9));
      final provider = makeProvider(
        walkRepository: _FailingCountWalkRepository(firestore),
      );

      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.photosUploaded, 5);
      expect(await storedPhotoCount(firestore), 5);
    });

    test('if counting fails later, the last count is kept', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 3);
      final failing = _FailingCountWalkRepository(firestore)
        ..shouldFail = false;
      final provider = makeProvider(walkRepository: failing);
      await provider.refresh();
      expect(provider.photosUploaded, 3);

      failing.shouldFail = true;
      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.photosUploaded, 3);
    });

    test('a failed correction write still shows the counted photos', () async {
      await seedAccount(firestore);
      final walk = await completeWalk(
        repository,
        startedAt: DateTime(2026, 10, 1, 9),
      );
      await seedLegacyPhotos(firestore, walk.id, 2);
      whenCalling(Invocation.method(#update, null))
          .on(firestore.collection('users').doc(uid))
          .thenThrow(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          );
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.photosUploaded, 2);
      expect(await storedPhotoCount(firestore), 0);
    });
  });

  // Tests that the UI is told about changes
  group('notifications', () {
    late ProfileProvider provider;
    late int notifications;
    late List<ProfileStatus> statuses;

    setUp(() async {
      await seedAccount(firestore);
      provider = makeProvider();
      notifications = 0;
      statuses = [];
      provider.addListener(() {
        notifications++;
        statuses.add(provider.status);
      });
    });

    test('refresh notifies when loading starts and when it finishes', () async {
      await provider.refresh();
      expect(notifications, 2);
      expect(statuses, [ProfileStatus.loading, ProfileStatus.loaded]);
    });

    test('refresh notifies on error', () async {
      final failing = makeProvider(
        walkRepository: _FailingWalkRepository(firestore),
      );
      final seen = <ProfileStatus>[];
      failing.addListener(() => seen.add(failing.status));

      await failing.refresh();

      expect(seen, [ProfileStatus.loading, ProfileStatus.error]);
    });

    test('refresh notifies once when signed out', () async {
      await auth.signOut();
      await provider.refresh();
      expect(statuses, [ProfileStatus.signedOut]);
    });

    test('listeners see the new count after a walk is completed', () async {
      await provider.refresh();
      int? countSeen;
      provider.addListener(() => countSeen = provider.routesCompleted);

      await completeWalk(repository, startedAt: DateTime(2026, 11, 1, 9));
      await provider.refresh();

      expect(countSeen, 1);
    });

    test('does not notify after dispose', () async {
      final pending = provider.refresh();
      provider.dispose();
      await expectLater(pending, completes);
      // Only the "loading" notification from before dispose.
      expect(notifications, 1);
    });
  });

  // Tests the automatic reload on sign-in and sign-out
  group('auth changes', () {
    test('loads by itself when signed in at startup', () async {
      await seedAccount(firestore, username: 'walker');
      final provider = ProfileProvider(
        authService: AuthService(auth: auth, firestore: firestore),
        walkRepository: repository,
      );
      addTearDown(provider.dispose);

      await pumpEventQueue();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.username, 'walker');
    });

    test('clears itself when the user signs out', () async {
      await seedAccount(firestore);
      final provider = ProfileProvider(
        authService: AuthService(auth: auth, firestore: firestore),
        walkRepository: repository,
      );
      addTearDown(provider.dispose);
      await pumpEventQueue();
      expect(provider.status, ProfileStatus.loaded);

      await auth.signOut();
      await pumpEventQueue();

      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.account, isNull);
    });

    test('a stale load does not overwrite a newer one', () async {
      await seedAccount(firestore);
      final slow = _SlowWalkRepository(firestore);
      final provider = makeProvider(walkRepository: slow);

      final first = provider.refresh();
      await auth.signOut();
      await provider.refresh();
      slow.release.complete();
      await first;

      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.account, isNull);
    });
  });

  group('profile editing', () {
    // Signed in after the user confirmed a change to [authEmail]. Each test
    // uses its own email: mock_exceptions matches users by value, so errors
    // set up for one user would otherwise reach other tests.
    MockUser signInWithEmail(String authEmail) {
      final user = MockUser(uid: uid, email: authEmail);
      auth = MockFirebaseAuth(signedIn: true, mockUser: user);
      return user;
    }

    test('refresh picks up a confirmed email change', () async {
      await seedAccount(firestore, routesCompleted: 3);
      signInWithEmail('confirmed@example.com');
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.email, 'confirmed@example.com');
      expect(provider.routesCompleted, 3);
      final saved = await firestore.collection('users').doc(uid).get();
      expect(saved.data()!['email'], 'confirmed@example.com');
      expect(saved.data()!['username'], 'walker');
    });

    test('a session ended by an email change shows as signed out', () async {
      await seedAccount(firestore);
      final user = signInWithEmail('ended@example.com');
      whenCalling(Invocation.method(#reload, null))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'user-token-expired'));
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.account, isNull);
      expect(auth.currentUser, isNull);
    });

    test('offline, the stored email is shown and nothing is written', () async {
      await seedAccount(firestore);
      final user = signInWithEmail('offline@example.com');
      whenCalling(Invocation.method(#reload, null))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      final provider = makeProvider();

      await provider.refresh();

      expect(provider.status, ProfileStatus.loaded);
      expect(provider.email, email);
      final saved = await firestore.collection('users').doc(uid).get();
      expect(saved.data()!['email'], email);
    });

    test('requesting an email change keeps the current email', () async {
      await seedAccount(firestore);
      final provider = makeProvider();
      await provider.refresh();

      await provider.requestEmailChange(
        currentPassword: 'password123',
        newEmail: 'new@example.com',
      );
      await provider.refresh();

      expect(provider.email, email);
    });

    test('changing the password leaves the profile as it was', () async {
      await seedAccount(firestore, routesCompleted: 1);
      final provider = makeProvider();
      await provider.refresh();

      await provider.changePassword(
        currentPassword: 'password123',
        newPassword: 'newPassword456',
      );
      await provider.refresh();

      expect(provider.email, email);
      expect(provider.routesCompleted, 1);
    });

    test('failures reach the UI as AuthFailure', () async {
      await seedAccount(firestore);
      final user = signInWithEmail('wrongpassword@example.com');
      whenCalling(Invocation.method(#reauthenticateWithCredential, null))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'invalid-credential'));
      final provider = makeProvider();

      await expectLater(
        provider.changePassword(
          currentPassword: 'wrong',
          newPassword: 'newPassword456',
        ),
        throwsA(
          isA<AuthFailure>().having(
            (f) => f.message,
            'message',
            'Your current password is incorrect.',
          ),
        ),
      );
    });
  });

  group('account deletion', () {
    late FakeFirebaseFirestore firestore;
    late FakePhotoStorage storage;
    late FakeBookmarkStore bookmarks;
    late FakeDeletableUser user;
    late MockFirebaseAuth auth;
    late SeededAccount seeded;
    late ProfileProvider provider;

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      storage = FakePhotoStorage();
      bookmarks = FakeBookmarkStore()..data[uid] = ['red'];
      user = FakeDeletableUser(uid: uid, email: email);
      auth = MockFirebaseAuth(signedIn: true, mockUser: user);
      seeded = await seedAccountData(
        firestore,
        storage,
        uid: uid,
        username: 'walker',
      );
      final walks = WalkRepository(firestore: firestore);
      provider = ProfileProvider(
        authService: AuthService(
          auth: auth,
          firestore: firestore,
          walkRepository: walks,
          photoService: WalkPhotoService(
            auth: auth,
            firestore: firestore,
            storage: storage,
            walkRepository: walks,
          ),
          bookmarkStore: bookmarks,
        ),
        walkRepository: walks,
        listenToAuthChanges: false,
      );
      await provider.refresh();
    });

    tearDown(() => provider.dispose());

    test('clears everything it held about the account', () async {
      expect(provider.username, 'walker');
      expect(provider.walkedRoutes, isNotEmpty);

      await provider.deleteAccount(currentPassword: 'password123');

      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.account, isNull);
      expect(provider.walkedRoutes, isEmpty);
      expect(provider.photosUploaded, 0);
      expect(provider.routesCompleted, 0);
      expect(provider.isDeletingAccount, isFalse);
      expect(provider.accountDeletionPending, isFalse);
      expect(auth.currentUser, isNull);
      expect(storage.files, isEmpty);
    });

    test('a wrong password keeps the profile as it was', () async {
      await expectLater(
        provider.deleteAccount(currentPassword: 'wrong'),
        throwsA(isA<AuthFailure>()),
      );
      expect(provider.username, 'walker');
      expect(provider.accountDeletionPending, isFalse);
      expect(provider.isDeletingAccount, isFalse);
    });

    test('an unfinished deletion shows as pending until finished', () async {
      storage.failDeletes.add(seeded.photoPaths.first);
      await expectLater(
        provider.deleteAccount(currentPassword: 'password123'),
        throwsA(isA<AccountDeletionFailure>()),
      );
      await pumpEventQueue();
      expect(provider.accountDeletionPending, isTrue);

      storage.failDeletes.clear();
      await provider.deleteAccount(currentPassword: 'password123');
      expect(provider.status, ProfileStatus.signedOut);
      expect(provider.accountDeletionPending, isFalse);
    });

    test('a deletion that never started is not shown as pending', () async {
      whenCalling(Invocation.method(#update, null))
          .on(firestore.doc('users/$uid'))
          .thenThrow(
            FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            ),
          );
      await expectLater(
        provider.deleteAccount(currentPassword: 'password123'),
        throwsA(
          isA<AccountDeletionFailure>().having(
            (f) => f.nothingDeleted,
            'nothingDeleted',
            isTrue,
          ),
        ),
      );
      await pumpEventQueue();
      expect(provider.accountDeletionPending, isFalse);
      expect(provider.username, 'walker');
    });

    test('signed in with the data already deleted shows as pending', () async {
      user.deleteErrorCode = 'requires-recent-login';
      await expectLater(
        provider.deleteAccount(currentPassword: 'password123'),
        throwsA(
          isA<AccountDeletionFailure>().having(
            (f) => f.dataDeleted,
            'dataDeleted',
            isTrue,
          ),
        ),
      );
      // As after restarting the app: only the reload's view is left.
      final reloaded = ProfileProvider(
        authService: AuthService(auth: auth, firestore: firestore),
        walkRepository: WalkRepository(firestore: firestore),
        listenToAuthChanges: false,
      );
      addTearDown(reloaded.dispose);
      await reloaded.refresh();
      expect(reloaded.account, isNull);
      expect(reloaded.accountDeletionPending, isTrue);
    });

    test('a second request while one runs joins it', () async {
      user.hold = Completer<void>();
      final first = provider.deleteAccount(currentPassword: 'password123');
      expect(provider.isDeletingAccount, isTrue);
      final second = provider.deleteAccount(currentPassword: 'password123');
      user.hold!.complete();
      await Future.wait([first, second]);
      expect(user.reauthCount, 1);
      expect(user.deleteCount, 1);
    });

    test('a reload that was running for the deleted account does not bring '
        'it back', () async {
      final reloading = provider.refresh();
      await provider.deleteAccount(currentPassword: 'password123');
      await reloading;
      expect(provider.account, isNull);
      expect(provider.status, ProfileStatus.signedOut);
    });
  });
}

// WalkRepository whose completed-walks read fails, like Firestore offline
// with nothing cached.
class _FailingWalkRepository extends WalkRepository {
  _FailingWalkRepository(FirebaseFirestore firestore)
    : super(firestore: firestore);

  bool shouldFail = true;

  @override
  Future<List<WalkedRoute>> fetchCompletedWalks(String userId) {
    if (shouldFail) {
      return Future.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      );
    }
    return super.fetchCompletedWalks(userId);
  }
}

// WalkRepository whose completed-walks read waits until [release] completes.
class _SlowWalkRepository extends WalkRepository {
  _SlowWalkRepository(FirebaseFirestore firestore)
    : super(firestore: firestore);

  final Completer<void> release = Completer<void>();

  @override
  Future<List<WalkedRoute>> fetchCompletedWalks(String userId) async {
    await release.future;
    return super.fetchCompletedWalks(userId);
  }
}

// WalkRepository whose photo count fails, like Firestore offline (it can
// only count on the server).
class _FailingCountWalkRepository extends WalkRepository {
  _FailingCountWalkRepository(FirebaseFirestore firestore)
    : super(firestore: firestore);

  bool shouldFail = true;

  @override
  Future<int> countAndSyncPhotos(
    String userId,
    List<WalkedRoute> walks, {
    required int storedCount,
  }) {
    if (shouldFail) {
      return Future.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      );
    }
    return super.countAndSyncPhotos(userId, walks, storedCount: storedCount);
  }
}
