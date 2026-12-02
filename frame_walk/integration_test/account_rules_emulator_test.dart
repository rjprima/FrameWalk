// Integration test: account editing and deletion (AuthService) and the rules
// in firestore.rules and storage.rules, with the real FlutterFire SDKs against
// the Firebase Emulator Suite. Also checks that the counter updates from
// finishing walks and saving photos are still allowed. What account deletion
// leaves behind is checked through the emulators' admin REST access ("Bearer
// owner"), which bypasses the rules. It uses a demo- project, which the
// emulators never connect to real Firebase, so production data is never
// touched.
//
// From frame_walk/, with a simulator or emulator running:
//
//   firebase emulators:exec --project demo-framewalk \
//     --only auth,firestore,storage \
//     "flutter test integration_test/account_rules_emulator_test.dart -d <device>"
//
// On the Android emulator add --dart-define=EMULATOR_HOST=10.0.2.2.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/services/auth_service.dart';
import 'package:frame_walk/backend/services/bookmark_store.dart';
import 'package:frame_walk/backend/services/photo_storage.dart';
import 'package:frame_walk/backend/services/walk_photo_service.dart';
import 'package:frame_walk/backend/services/walk_repository.dart';
import 'package:frame_walk/models/location_point.dart';
import 'package:frame_walk/models/route_stop.dart';
import 'package:frame_walk/models/walked_route.dart';
import 'package:integration_test/integration_test.dart';

const host = String.fromEnvironment('EMULATOR_HOST', defaultValue: 'localhost');
const projectId = 'demo-framewalk';
const password = 'password123';
const bucket = '$projectId.appspot.com';

class _MemoryBookmarks implements BookmarkStore {
  final Map<String, List<String>> data = {};
  @override
  Future<List<String>> read(String userId) async => data[userId] ?? [];
  @override
  Future<void> write(String userId, List<String> routeIds) async =>
      data[userId] = routeIds;
  @override
  Future<void> clear(String userId) async => data.remove(userId);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late FirebaseAuth auth;
  late FirebaseFirestore firestore;
  late AuthService accounts;
  late WalkRepository walks;
  late WalkPhotoService photos;
  late FirebaseStorage storage;
  late _MemoryBookmarks bookmarks;
  late AuthService deleting;
  final runId = DateTime.now().millisecondsSinceEpoch;
  var userCount = 0;

  String newEmail(String name) => '$name${userCount++}-$runId@example.com';

  // Creates an account through AuthService, so its rules are exercised too.
  // Returns the new user's email.
  Future<String> signUp(String name) async {
    await auth.signOut();
    final email = newEmail(name);
    await accounts.createAccount(
      email: email,
      username: '${name}_${userCount}_${runId % 100000}',
      password: password,
    );
    return email;
  }

  String uid() => auth.currentUser!.uid;

  DocumentReference<Map<String, dynamic>> account(String id) =>
      firestore.doc('users/$id');

  Matcher denied() => throwsA(
    isA<FirebaseException>().having((e) => e.code, 'code', 'permission-denied'),
  );

  // Opens the link the Auth emulator "sent" to confirm an email change, as the
  // user would by tapping it in their inbox.
  Future<void> confirmEmailChange(String toEmail) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse('http://$host:9099/emulator/v1/projects/$projectId/oobCodes'),
      );
      final response = await request.close();
      final body = jsonDecode(await response.transform(utf8.decoder).join());
      final codes = (body['oobCodes'] as List).cast<Map<String, dynamic>>();
      final code = codes.lastWhere(
        (c) =>
            c['requestType'] == 'VERIFY_AND_CHANGE_EMAIL' &&
            c['newEmail'] == toEmail,
      );
      // The emulator writes the link for its own host; reach it the same way
      // as the rest of the test does.
      final link = Uri.parse(code['oobLink'] as String).replace(host: host);
      await (await client.getUrl(link)).close();
    } finally {
      client.close();
    }
  }

  setUpAll(() async {
    final app = await Firebase.initializeApp(
      name: 'account-rules-test',
      options: const FirebaseOptions(
        // Not a real key. The iOS SDK only accepts keys shaped like one: 39
        // characters, starting with A.
        apiKey: 'Ademo-key-for-the-firebase-emulators-00',
        appId: '1:952755882028:ios:3487de7547042a9c87e989',
        messagingSenderId: '952755882028',
        projectId: projectId,
        storageBucket: '$projectId.appspot.com',
      ),
    );
    auth = FirebaseAuth.instanceFor(app: app);
    await auth.useAuthEmulator(host, 9099);
    firestore = FirebaseFirestore.instanceFor(app: app);
    firestore.useFirestoreEmulator(host, 8080);
    firestore.settings = const Settings(persistenceEnabled: false);
    storage = FirebaseStorage.instanceFor(app: app);
    await storage.useStorageEmulator(host, 9199);
    accounts = AuthService(auth: auth, firestore: firestore);
    walks = WalkRepository(firestore: firestore);
    photos = WalkPhotoService(
      auth: auth,
      firestore: firestore,
      storage: FirebasePhotoStorage(storage: storage),
      walkRepository: walks,
    );
    bookmarks = _MemoryBookmarks();
    deleting = AuthService(
      auth: auth,
      firestore: firestore,
      walkRepository: walks,
      photoService: photos,
      bookmarkStore: bookmarks,
    );
  });

  testWidgets('account creation only allows a fresh, matching account', (
    tester,
  ) async {
    await auth.signOut();
    final email = newEmail('creator');
    await auth.createUserWithEmailAndPassword(email: email, password: password);
    final id = uid();
    final name = 'creator_${runId % 100000}';

    Future<void> create(Map<String, dynamic> fields) =>
        (firestore.batch()
              ..set(firestore.doc('usernames/$name'), {'uid': id})
              ..set(account(id), {
                'username': name,
                'email': email,
                'routesCompleted': 0,
                'photosTaken': 0,
                'createdAt': FieldValue.serverTimestamp(),
                ...fields,
              }))
            .commit();

    await expectLater(create({'routesCompleted': 5}), denied());
    await expectLater(create({'photosTaken': 5}), denied());
    await expectLater(create({'email': 'someone@example.com'}), denied());
    await expectLater(create({'isAdmin': true}), denied());
    // The same write without the bad field succeeds, so the denials above
    // came from those fields.
    await create({});
    expect((await account(id).get()).data()!['username'], name);
  });

  testWidgets('a user cannot edit protected or arbitrary account fields', (
    tester,
  ) async {
    await signUp('owner');
    final id = uid();
    final me = account(id);

    await expectLater(me.update({'username': 'renamed'}), denied());
    await expectLater(me.update({'email': 'attacker@example.com'}), denied());
    await expectLater(me.update({'isAdmin': true}), denied());
    await expectLater(me.update({'password': 'hunter2'}), denied());
    await expectLater(me.update({'routesCompleted': 99}), denied());
    await expectLater(me.update({'routesCompleted': -1}), denied());
    await expectLater(
      me.update({'photosTaken': FieldValue.increment(1000)}),
      denied(),
    );
    await expectLater(me.update({'photosTaken': 'many'}), denied());
    await expectLater(me.delete(), denied());

    final data = (await me.get()).data()!;
    expect(data['routesCompleted'], 0);
    expect(data['photosTaken'], 0);
  });

  testWidgets('a user cannot read or edit another user\'s account', (
    tester,
  ) async {
    await signUp('victim');
    final victim = uid();
    await signUp('intruder');

    await expectLater(account(victim).get(), denied());
    await expectLater(
      account(victim).update({'routesCompleted': FieldValue.increment(1)}),
      denied(),
    );
    await expectLater(
      account(victim).update({'email': auth.currentUser!.email}),
      denied(),
    );
    await expectLater(
      account(victim).set({'username': 'stolen', 'email': 'x@example.com'}),
      denied(),
    );
  });

  testWidgets('finishing walks and saving photos still update the counters', (
    tester,
  ) async {
    await signUp('walker');
    final id = uid();
    final started = WalkedRoute.start(
      id: walks.newWalkId(id),
      userId: id,
      routeId: 'red',
      routeTitle: 'Red Square Walk',
      stops: const [
        RouteStop(
          id: 'red_1',
          name: 'Red Square',
          prompt: 'Find a pattern.',
          latitude: 47.6559,
          longitude: -122.3078,
        ),
      ],
      startedAt: DateTime.now().subtract(const Duration(hours: 1)),
    );
    await walks.createWalk(started);
    final walk = started.copyWith(
      status: WalkStatus.completed,
      completedAt: DateTime.now(),
    );
    await walks.completeWalk(walk);

    final jpeg = Uint8List(2048)..setAll(0, [0xFF, 0xD8, 0xFF, 0xE0]);
    final saved = await photos.uploadPhotos(walk.id, [
      photos.preparePhoto(jpeg, stopId: 'red_1'),
      photos.preparePhoto(Uint8List.fromList(jpeg), stopId: null),
    ]);
    var data = (await account(id).get()).data()!;
    expect(data['routesCompleted'], 1);
    expect(data['photosTaken'], 2);

    await photos.deletePhoto(walk.id, saved.first.photoId);
    data = (await account(id).get()).data()!;
    expect(data['photosTaken'], 1);
  });

  testWidgets('changing the password signs in with the new one only', (
    tester,
  ) async {
    final email = await signUp('changer');

    await expectLater(
      accounts.changePassword(
        currentPassword: 'not-my-password',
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
    await accounts.changePassword(
      currentPassword: password,
      newPassword: 'newPassword456',
    );
    await accounts.logOut();

    await expectLater(
      accounts.logIn(email: email, password: password),
      throwsA(isA<AuthFailure>()),
    );
    await accounts.logIn(email: email, password: 'newPassword456');
    expect(auth.currentUser!.email, email);
  });

  testWidgets('a confirmed email change reaches the account document', (
    tester,
  ) async {
    final oldEmail = await signUp('mover');
    final id = uid();
    final changedTo = newEmail('moved');

    await accounts.requestEmailChange(
      currentPassword: password,
      newEmail: changedTo,
    );
    // Not confirmed yet: Auth and the account both keep the old email.
    var stored = (await accounts.fetchAccount(id))!;
    expect(stored.email, oldEmail);
    expect((await accounts.syncAccountEmail(stored)).email, oldEmail);

    await confirmEmailChange(changedTo);

    try {
      stored = await accounts.syncAccountEmail(stored);
    } on AuthFailure {
      // Firebase may end the session after an email change. Logging in with
      // the new email is then how the user gets back in.
      expect(auth.currentUser, isNull);
      await accounts.logIn(email: changedTo, password: password);
      stored = await accounts.syncAccountEmail(
        (await accounts.fetchAccount(id))!,
      );
    }
    expect(stored.email, changedTo);
    final data = (await account(id).get()).data()!;
    expect(data['email'], changedTo);
    expect(data['username'], startsWith('mover_'));
  });

  // ------------------------------------------------------ account deletion

  Future<Map<String, dynamic>> adminGet(String url) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set('Authorization', 'Bearer owner');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode == 404) return {'notFound': true};
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  String documentsUrl(String path) =>
      'http://$host:8080/v1/projects/$projectId/databases/(default)/documents/$path';

  Future<bool> adminExists(String path) async =>
      (await adminGet(documentsUrl(path)))['notFound'] != true;

  Future<List<Object?>> adminList(String collection) async =>
      (await adminGet(documentsUrl(collection)))['documents'] as List? ?? [];

  Future<List<Object?>> adminFiles(String prefix) async =>
      (await adminGet(
            'http://$host:9199/v0/b/$bucket/o?prefix=${Uri.encodeQueryComponent(prefix)}',
          ))['items']
          as List? ??
      [];

  Future<WalkedRoute> walk(String id, {bool complete = true}) async {
    final started = WalkedRoute.start(
      id: walks.newWalkId(id),
      userId: id,
      routeId: 'red',
      routeTitle: 'Red Square Walk',
      stops: const [
        RouteStop(
          id: 'red_1',
          name: 'Red Square',
          prompt: 'Find a pattern.',
          latitude: 47.6559,
          longitude: -122.3078,
        ),
      ],
      startedAt: DateTime.now().subtract(const Duration(hours: 1)),
    );
    await walks.createWalk(started);
    await walks.appendLocationPoints(started, [
      LocationPoint(
        id: 'p000000',
        sequence: 0,
        latitude: 47.6559,
        longitude: -122.3078,
        accuracyMeters: 5,
        recordedAt: DateTime.now().subtract(const Duration(minutes: 50)),
      ),
    ]);
    if (!complete) return started;
    final done = started.copyWith(
      status: WalkStatus.completed,
      completedAt: DateTime.now(),
    );
    await walks.completeWalk(done);
    return done;
  }

  // Two completed walks of the same route with photos and GPS history, an
  // active walk, and an image file with no metadata: 4 files in all.
  Future<List<String>> seedHistory(String id) async {
    final monday = await walk(id);
    final friday = await walk(id);
    final active = await walk(id, complete: false);
    final jpeg = Uint8List(4096)..setAll(0, [0xFF, 0xD8, 0xFF, 0xE0]);
    await photos.uploadPhotos(monday.id, [
      photos.preparePhoto(jpeg, stopId: 'red_1'),
      photos.preparePhoto(Uint8List.fromList(jpeg)),
    ]);
    await photos.uploadPhotos(friday.id, [photos.preparePhoto(jpeg)]);
    await storage
        .ref(WalkPhotoService.storagePathFor(id, monday.id, 'orphan'))
        .putData(jpeg, SettableMetadata(contentType: 'image/jpeg'));
    return [monday.id, friday.id, active.id];
  }

  testWidgets('account deletion removes every piece of the account and '
      'nothing else', (tester) async {
    final bobEmail = await signUp('bob');
    final bob = uid();
    final bobWalks = await seedHistory(bob);
    final aliceEmail = await signUp('alice');
    final alice = uid();
    final aliceName =
        (await firestore.doc('users/$alice').get()).data()!['username']
            as String;
    final aliceWalks = await seedHistory(alice);
    bookmarks.data[alice] = ['red'];
    expect(await adminFiles('users/$alice/'), hasLength(4));

    await deleting.deleteAccount(currentPassword: password);

    // Firebase Auth: signed out, and the sign-in no longer works.
    expect(auth.currentUser, isNull);
    await expectLater(
      accounts.logIn(email: aliceEmail, password: password),
      throwsA(isA<AuthFailure>()),
    );
    // Firestore, including every walk's subcollections.
    expect(await adminExists('users/$alice'), isFalse);
    expect(await adminExists('usernames/${aliceName.toLowerCase()}'), isFalse);
    expect(await adminList('users/$alice/walks'), isEmpty);
    for (final walkId in aliceWalks) {
      for (final sub in ['photos', 'locationPoints']) {
        expect(await adminList('users/$alice/walks/$walkId/$sub'), isEmpty);
      }
    }
    // Storage, including the file with no metadata; and the bookmarks.
    expect(await adminFiles('users/$alice/'), isEmpty);
    expect(bookmarks.data.containsKey(alice), isFalse);

    // Bob's data is untouched, and still works for him.
    expect(await adminList('users/$bob/walks'), hasLength(3));
    expect(await adminFiles('users/$bob/'), hasLength(4));
    await accounts.logIn(email: bobEmail, password: password);
    expect(await photos.fetchPhotos(bobWalks.first), hasLength(2));

    // Alice's username can be taken again.
    await auth.signOut();
    await accounts.createAccount(
      email: newEmail('newcomer'),
      username: aliceName,
      password: password,
    );
    expect(uid(), isNot(alice));
  });

  testWidgets('a wrong password deletes nothing', (tester) async {
    await signUp('carol');
    final carol = uid();
    await seedHistory(carol);

    await expectLater(
      deleting.deleteAccount(currentPassword: 'not-my-password'),
      throwsA(isA<AuthFailure>()),
    );

    expect(auth.currentUser?.uid, carol);
    expect(
      (await account(carol).get()).data(),
      isNot(contains('deletionRequestedAt')),
    );
    expect(await adminList('users/$carol/walks'), hasLength(3));
    expect(await adminFiles('users/$carol/'), hasLength(4));
  });

  testWidgets('an interrupted deletion is finished by trying again', (
    tester,
  ) async {
    await signUp('dave');
    final dave = uid();
    final daveWalks = await seedHistory(dave);
    // As if a first attempt marked the account, removed one walk, and
    // stopped.
    await account(dave)
        .update({'deletionRequestedAt': FieldValue.serverTimestamp()});
    await photos.deleteAllPhotos(daveWalks.first);
    await walks.deleteWalkById(dave, daveWalks.first);

    await deleting.deleteAccount(currentPassword: password);

    expect(auth.currentUser, isNull);
    expect(await adminExists('users/$dave'), isFalse);
    expect(await adminList('users/$dave/walks'), isEmpty);
    expect(await adminFiles('users/$dave/'), isEmpty);
  });

  testWidgets('without the marker, the rules refuse what account deletion '
      'deletes', (tester) async {
    await signUp('erin');
    final erin = uid();
    final name = (await account(erin).get()).data()!['username'] as String;
    final [done, _, _] = await seedHistory(erin);

    await expectLater(
      firestore.doc('users/$erin/walks/$done').delete(),
      denied(),
    );
    await expectLater(
      firestore.doc('usernames/${name.toLowerCase()}').delete(),
      denied(),
    );
    await expectLater(account(erin).delete(), denied());
    expect(await adminList('users/$erin/walks'), hasLength(3));
  });
}
