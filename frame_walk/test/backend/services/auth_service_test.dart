import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/services/auth_service.dart';
import 'package:frame_walk/backend/services/photo_storage.dart';
import 'package:frame_walk/backend/services/walk_photo_service.dart';
import 'package:frame_walk/backend/services/walk_repository.dart';
import 'package:frame_walk/models/user_account.dart';
import 'package:mock_exceptions/mock_exceptions.dart';

import '../../fakes/account_fixtures.dart';
import '../../fakes/failing_firestore.dart';
import '../../fakes/fake_bookmark_store.dart';
import '../../fakes/fake_deletable_user.dart';
import '../../fakes/fake_photo_storage.dart';

void main() {
  late MockFirebaseAuth auth;
  late FakeFirebaseFirestore firestore;
  late AuthService service;

  setUp(() {
    auth = MockFirebaseAuth();
    firestore = FakeFirebaseFirestore();
    service = AuthService(auth: auth, firestore: firestore);
  });

  Matcher failsWith(String message) => throwsA(
    isA<AuthFailure>().having((failure) => failure.message, 'message', message),
  );

  group('createAccount', () {
    test('stores account data, starting statistics at zero', () async {
      await service.createAccount(
        email: ' walker@example.com ',
        username: 'Walker_1',
        password: 'password123',
      );

      final uid = auth.currentUser!.uid;
      final account = await firestore.collection('users').doc(uid).get();
      expect(account.data()!['username'], 'Walker_1');
      expect(account.data()!['email'], 'walker@example.com');
      expect(account.data()!['routesCompleted'], 0);
      expect(account.data()!['photosTaken'], 0);
      expect(account.data()!.containsKey('password'), isFalse);
    });

    test('reserves the username in lowercase', () async {
      await service.createAccount(
        email: 'walker@example.com',
        username: 'Walker_1',
        password: 'password123',
      );

      final reservation = await firestore
          .collection('usernames')
          .doc('walker_1')
          .get();
      expect(reservation.data()!['uid'], auth.currentUser!.uid);
    });

    test(
      'rejects a taken username regardless of case and removes the user',
      () async {
        await firestore.collection('usernames').doc('walker_1').set({
          'uid': 'someone-else',
        });
        final signUpAuth = _TrackedSignUpAuth();
        service = AuthService(auth: signUpAuth, firestore: firestore);

        await expectLater(
          service.createAccount(
            email: 'walker@example.com',
            username: 'WALKER_1',
            password: 'password123',
          ),
          failsWith('That username is already taken.'),
        );

        expect(signUpAuth.newUser.wasDeleted, isTrue);
        expect((await firestore.collection('users').get()).docs, isEmpty);
      },
    );

    test('removes the new user when saving the account fails', () async {
      final signUpAuth = _TrackedSignUpAuth();
      service = AuthService(auth: signUpAuth, firestore: _FailingFirestore());

      await expectLater(
        service.createAccount(
          email: 'walker@example.com',
          username: 'walker',
          password: 'password123',
        ),
        failsWith(
          "We couldn't finish creating your account. Please try again.",
        ),
      );

      expect(signUpAuth.newUser.wasDeleted, isTrue);
    });

    test('signs out when the new user cannot be removed', () async {
      final signUpAuth = _TrackedSignUpAuth(deleteFails: true);
      service = AuthService(auth: signUpAuth, firestore: _FailingFirestore());

      await expectLater(
        service.createAccount(
          email: 'walker@example.com',
          username: 'walker',
          password: 'password123',
        ),
        throwsA(isA<AuthFailure>()),
      );

      expect(signUpAuth.didSignOut, isTrue);
    });

    test('shows a readable message when the email is in use', () async {
      whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'email-already-in-use'));

      await expectLater(
        service.createAccount(
          email: 'walker@example.com',
          username: 'walker',
          password: 'password123',
        ),
        failsWith('An account with this email already exists.'),
      );
    });
  });

  group('logIn', () {
    test('signs in an existing user', () async {
      await service.logIn(email: 'walker@example.com', password: 'password123');

      expect(auth.currentUser, isNotNull);
    });

    test('uses one message for wrong credentials', () async {
      whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'invalid-credential'));

      await expectLater(
        service.logIn(email: 'walker@example.com', password: 'wrong-password'),
        failsWith('Incorrect email or password.'),
      );
    });

    test('shows a generic message for unknown errors', () async {
      whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'unexpected-code'));

      await expectLater(
        service.logIn(email: 'walker@example.com', password: 'password123'),
        failsWith('Something went wrong. Please try again.'),
      );
    });
  });

  group('profile editing', () {
    late _RecordingUser user;

    // Signed in as [user], with the account document createAccount writes.
    Future<void> signInAs({String email = 'walker@example.com'}) async {
      user = _RecordingUser(email: email);
      auth = MockFirebaseAuth(signedIn: true, mockUser: user);
      service = AuthService(auth: auth, firestore: firestore);
      await firestore.collection('users').doc(user.uid).set({
        'username': 'walker',
        'email': 'walker@example.com',
        'routesCompleted': 2,
        'photosTaken': 5,
      });
    }

    Future<Map<String, dynamic>> accountData() async =>
        (await firestore.collection('users').doc(user.uid).get()).data()!;

    void throwOn(Symbol method, String code) =>
        whenCalling(Invocation.method(method, null))
            .on(user)
            .thenThrow(FirebaseAuthException(code: code));

    group('requestEmailChange', () {
      test(
        'confirms the password, then sends a link to the new email',
        () async {
          await signInAs();

          await service.requestEmailChange(
            currentPassword: 'password123',
            newEmail: ' new@example.com ',
          );

          expect(user.reauthCredential?.providerId, 'password');
          expect(user.verificationSentTo, 'new@example.com');
        },
      );

      test('does not change the saved email before it is confirmed', () async {
        await signInAs();

        await service.requestEmailChange(
          currentPassword: 'password123',
          newEmail: 'new@example.com',
        );

        expect((await accountData())['email'], 'walker@example.com');
      });

      test('reports an incorrect current password and sends nothing', () async {
        await signInAs();
        throwOn(#reauthenticateWithCredential, 'invalid-credential');

        await expectLater(
          service.requestEmailChange(
            currentPassword: 'wrong',
            newEmail: 'new@example.com',
          ),
          failsWith('Your current password is incorrect.'),
        );
        expect(user.verificationSentTo, isNull);
      });

      test('asks to log in again when Firebase needs a recent login', () async {
        await signInAs();
        throwOn(#verifyBeforeUpdateEmail, 'requires-recent-login');

        await expectLater(
          service.requestEmailChange(
            currentPassword: 'password123',
            newEmail: 'new@example.com',
          ),
          failsWith(
            'For your security, please log out and log in again, then try '
            'again.',
          ),
        );
      });

      test('reports an email that belongs to another account', () async {
        await signInAs();
        throwOn(#verifyBeforeUpdateEmail, 'email-already-in-use');

        await expectLater(
          service.requestEmailChange(
            currentPassword: 'password123',
            newEmail: 'taken@example.com',
          ),
          failsWith('An account with this email already exists.'),
        );
        expect((await accountData())['email'], 'walker@example.com');
      });

      test('rejects an invalid email', () async {
        await signInAs();
        throwOn(#verifyBeforeUpdateEmail, 'invalid-email');

        await expectLater(
          service.requestEmailChange(
            currentPassword: 'password123',
            newEmail: 'not-an-email',
          ),
          failsWith('Please enter a valid email.'),
        );
      });

      test('rejects the current email, ignoring case', () async {
        await signInAs();

        await expectLater(
          service.requestEmailChange(
            currentPassword: 'password123',
            newEmail: 'Walker@Example.com',
          ),
          failsWith('That is already your email.'),
        );
        expect(user.verificationSentTo, isNull);
      });

      test('requires a signed-in user', () async {
        await expectLater(
          service.requestEmailChange(
            currentPassword: 'password123',
            newEmail: 'new@example.com',
          ),
          failsWith('Please log in again.'),
        );
      });
    });

    group('changePassword', () {
      test('confirms the current password, then updates it', () async {
        await signInAs();

        await service.changePassword(
          currentPassword: 'password123',
          newPassword: 'newPassword456',
        );

        expect(user.reauthCredential?.providerId, 'password');
        expect(user.newPassword, 'newPassword456');
      });

      test('writes nothing to Firestore', () async {
        await signInAs();
        final before = await accountData();

        await service.changePassword(
          currentPassword: 'password123',
          newPassword: 'newPassword456',
        );

        expect(await accountData(), before);
        expect((await firestore.collection('users').get()).docs, hasLength(1));
      });

      test(
        'reports an incorrect current password and changes nothing',
        () async {
          await signInAs();
          throwOn(#reauthenticateWithCredential, 'wrong-password');

          await expectLater(
            service.changePassword(
              currentPassword: 'wrong',
              newPassword: 'newPassword456',
            ),
            failsWith('Your current password is incorrect.'),
          );
          expect(user.newPassword, isNull);
        },
      );

      test('reports a weak password', () async {
        await signInAs();
        throwOn(#updatePassword, 'weak-password');

        await expectLater(
          service.changePassword(
            currentPassword: 'password123',
            newPassword: 'abc',
          ),
          failsWith('Please choose a stronger password.'),
        );
      });

      test('asks to log in again when Firebase needs a recent login', () async {
        await signInAs();
        throwOn(#updatePassword, 'requires-recent-login');

        await expectLater(
          service.changePassword(
            currentPassword: 'password123',
            newPassword: 'newPassword456',
          ),
          failsWith(
            'For your security, please log out and log in again, then try '
            'again.',
          ),
        );
      });

      test('never puts a password in the error message', () async {
        await signInAs();
        whenCalling(Invocation.method(#updatePassword, null))
            .on(user)
            .thenThrow(
              FirebaseAuthException(
                code: 'unexpected-code',
                message: 'Rejected newPassword456',
              ),
            );

        try {
          await service.changePassword(
            currentPassword: 'password123',
            newPassword: 'newPassword456',
          );
          fail('Expected an AuthFailure');
        } on AuthFailure catch (failure) {
          expect(failure.message, isNot(contains('newPassword456')));
          expect(failure.toString(), isNot(contains('password123')));
        }
      });
    });

    group('syncAccountEmail', () {
      UserAccount saved() => UserAccount(
        uid: user.uid,
        username: 'walker',
        email: 'walker@example.com',
        routesCompleted: 2,
        photosTaken: 5,
      );

      test('copies a confirmed new email to the account', () async {
        await signInAs(email: 'new@example.com');

        final account = await service.syncAccountEmail(saved());

        expect(account.email, 'new@example.com');
        expect(user.refreshedToken, isTrue);
        final data = await accountData();
        expect(data['email'], 'new@example.com');
        expect(data['username'], 'walker');
        expect(data['routesCompleted'], 2);
        expect(data['photosTaken'], 5);
      });

      test('writes nothing when the email has not changed', () async {
        await signInAs();

        final account = await service.syncAccountEmail(saved());

        expect(account.email, 'walker@example.com');
        expect(user.refreshedToken, isFalse);
      });

      test('signs out when Firebase has ended the session', () async {
        await signInAs(email: 'new@example.com');
        throwOn(#reload, 'user-token-expired');

        await expectLater(
          service.syncAccountEmail(saved()),
          failsWith('Your sign-in details changed. Please log in again.'),
        );
        expect(auth.currentUser, isNull);
        expect((await accountData())['email'], 'walker@example.com');
      });

      test(
        'signs out when the token with the new email cannot be issued',
        () async {
          await signInAs(email: 'new@example.com');
          user.tokenRefreshError = FirebaseAuthException(
            code: 'user-token-expired',
          );

          await expectLater(
            service.syncAccountEmail(saved()),
            failsWith('Your sign-in details changed. Please log in again.'),
          );
          expect(auth.currentUser, isNull);
          expect((await accountData())['email'], 'walker@example.com');
        },
      );

      test('still returns the confirmed email if saving it fails', () async {
        await signInAs(email: 'new@example.com');
        whenCalling(Invocation.method(#update, null))
            .on(firestore.collection('users').doc(user.uid))
            .thenThrow(
              FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
            );

        final account = await service.syncAccountEmail(saved());

        expect(account.email, 'new@example.com');
        expect(auth.currentUser, isNotNull);
        expect((await accountData())['email'], 'walker@example.com');
      });

      test('leaves the account unchanged when offline', () async {
        await signInAs(email: 'new@example.com');
        throwOn(#reload, 'network-request-failed');

        await expectLater(
          service.syncAccountEmail(saved()),
          throwsA(isA<FirebaseAuthException>()),
        );
        expect((await accountData())['email'], 'walker@example.com');
      });
    });
  });

  test('logOut signs the user out', () async {
    await service.logIn(email: 'walker@example.com', password: 'password123');

    await service.logOut();

    expect(auth.currentUser, isNull);
  });

  // With fakes; the rules and real SDKs are covered by rules_test/ and
  // integration_test/account_rules_emulator_test.dart.
  group('deleteAccount', () {
    const password = 'password123';
    late FailingBatchFirestore db;
    late FakePhotoStorage storage;
    late FakeBookmarkStore bookmarks;
    late FakeDeletableUser user;
    late MockFirebaseAuth userAuth;
    late AuthService accounts;
    late SeededAccount alice;
    late SeededAccount bob;

    AuthService accountsWith(PhotoStorage photoStorage) {
      final walks = WalkRepository(firestore: db);
      return AuthService(
        auth: userAuth,
        firestore: db,
        walkRepository: walks,
        photoService: WalkPhotoService(
          auth: userAuth,
          firestore: db,
          storage: photoStorage,
          walkRepository: walks,
        ),
        bookmarkStore: bookmarks,
      );
    }

    setUp(() async {
      db = FailingBatchFirestore();
      storage = FakePhotoStorage();
      bookmarks = FakeBookmarkStore()
        ..data['alice'] = ['red']
        ..data['bob'] = ['blue'];
      user = FakeDeletableUser(uid: 'alice', email: 'alice@example.com');
      userAuth = MockFirebaseAuth(signedIn: true, mockUser: user);
      accounts = accountsWith(storage);
      alice = await seedAccountData(
        db,
        storage,
        uid: 'alice',
        username: 'Alice_W',
      );
      bob = await seedAccountData(db, storage, uid: 'bob', username: 'bob');
      // A shared route definition and its image.
      await db.collection('routes').doc('red').set({'name': 'Red'});
      await db.doc('routes/red/stops/red_1').set({'name': 'Red Square'});
      storage.files['routes/red/cover.jpg'] = storage.files.values.first;
    });

    Future<bool> exists(String path) async => (await db.doc(path).get()).exists;

    Future<void> expectAliceUntouched() async {
      expect(
        await accountDocuments(db, alice),
        hasLength(SeededAccount.documentCount),
      );
      expect(await exists('usernames/alice_w'), isTrue);
      expect(
        accountFiles(storage, 'alice'),
        hasLength(SeededAccount.fileCount),
      );
      expect(bookmarks.data['alice'], ['red']);
      expect(user.wasDeleted, isFalse);
      expect(userAuth.currentUser, isNotNull);
    }

    Future<void> expectAliceGone() async {
      expect(await accountDocuments(db, alice), isEmpty);
      expect(await exists('usernames/alice_w'), isFalse);
      expect(accountFiles(storage, 'alice'), isEmpty);
      expect(bookmarks.data.containsKey('alice'), isFalse);
      expect(user.wasDeleted, isTrue);
      expect(userAuth.currentUser, isNull);
    }

    Future<void> expectOthersUntouched() async {
      expect(
        await accountDocuments(db, bob),
        hasLength(SeededAccount.documentCount),
      );
      expect(await exists('usernames/bob'), isTrue);
      expect(accountFiles(storage, 'bob'), hasLength(SeededAccount.fileCount));
      expect(bookmarks.data['bob'], ['blue']);
      expect(await exists('routes/red'), isTrue);
      expect(await exists('routes/red/stops/red_1'), isTrue);
      expect(storage.files.containsKey('routes/red/cover.jpg'), isTrue);
    }

    Matcher deletionFailure({bool dataDeleted = false, String? saying}) =>
        throwsA(
          isA<AccountDeletionFailure>()
              .having((f) => f.dataDeleted, 'dataDeleted', dataDeleted)
              .having((f) => f.message, 'message', contains(saying ?? '')),
        );

    test('removes the sign-in, account, username, walks with their nested '
        'data, photos, and bookmarks', () async {
      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
    });

    test('removes image files that have no metadata', () async {
      await accounts.deleteAccount(currentPassword: password);
      expect(storage.files.containsKey(alice.orphanPath), isFalse);
    });

    test("leaves other users' data and shared routes alone", () async {
      await accounts.deleteAccount(currentPassword: password);
      await expectOthersUntouched();
      expect(
        storage.deleteCalls.where((path) => !path.startsWith('users/alice/')),
        isEmpty,
      );
    });

    test('the released username can be taken by a new account', () async {
      await accounts.deleteAccount(currentPassword: password);

      final newcomer = AuthService(auth: MockFirebaseAuth(), firestore: db);
      await newcomer.createAccount(
        email: 'carol@example.com',
        username: 'ALICE_w',
        password: 'password456',
      );
      final reservation = await db.doc('usernames/alice_w').get();
      expect(reservation.data()!['uid'], isNot('alice'));
    });

    test('a wrong password stops it before anything is deleted', () async {
      await expectLater(
        accounts.deleteAccount(currentPassword: 'not-my-password'),
        failsWith('Your current password is incorrect.'),
      );
      await expectAliceUntouched();
      expect(
        (await db.doc('users/alice').get()).data(),
        isNot(contains('deletionRequestedAt')),
      );
    });

    test(
      'a network error while confirming the password deletes nothing',
      () async {
        user.reauthErrorCode = 'network-request-failed';
        await expectLater(
          accounts.deleteAccount(currentPassword: password),
          failsWith('Please check your internet connection and try again.'),
        );
        await expectAliceUntouched();
      },
    );

    test('signed out: nothing happens', () async {
      await userAuth.signOut();
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        failsWith('Please log in again.'),
      );
      expect(await accountDocuments(db, alice), isNotEmpty);
    });

    test('two requests at once run one deletion', () async {
      user.hold = Completer<void>();
      final first = accounts.deleteAccount(currentPassword: password);
      final second = accounts.deleteAccount(currentPassword: password);
      user.hold!.complete();
      await Future.wait([first, second]);

      expect(user.reauthCount, 1);
      expect(user.deleteCount, 1);
      await expectAliceGone();
    });

    test('a photo that cannot be deleted stops it before the sign-in goes; '
        'trying again finishes', () async {
      storage.failDeletes.add(alice.photoPaths.last);

      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        deletionFailure(saying: 'try again'),
      );
      // Still signed in, still marked, and the photo whose file remains
      // keeps its metadata, so the retry finds it.
      expect(user.wasDeleted, isFalse);
      expect(userAuth.currentUser, isNotNull);
      expect(
        (await db.doc('users/alice').get()).data()!['deletionRequestedAt'],
        isNotNull,
      );
      expect(storage.files.containsKey(alice.photoPaths.last), isTrue);
      final photoId = alice.photoPaths.last.split('/').last;
      expect(
        await exists('users/alice/walks/${alice.walkIds[1]}/photos/$photoId'),
        isTrue,
      );

      storage.failDeletes.clear();
      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
      await expectOthersUntouched();
    });

    test('a Firestore failure stops it; trying again finishes', () async {
      db.failBatchCommits = 1;
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        deletionFailure(saying: 'internet connection'),
      );
      expect(user.wasDeleted, isFalse);
      expect(await exists('users/alice'), isTrue);

      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
    });

    test('a folder that cannot be listed stops it', () async {
      storage.failLists.add(
        'users/alice/walkedRoutes/${alice.walkIds.first}/photos',
      );
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        deletionFailure(),
      );
      expect(user.wasDeleted, isFalse);
      expect(storage.files.containsKey(alice.orphanPath), isTrue);
    });

    // What happened on a device while the live rules predated deletion: the
    // marker write was refused.
    // Checked on each call, so a test can stop refusing (as after deploying).
    var refusing = false;
    void refuseMarker() {
      refusing = true;
      whenCalling(Invocation.method(#update, [predicate((_) => refusing)]))
          .on(db.doc('users/alice'))
          .thenThrow(
            FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            ),
          );
    }

    test('rules that refuse the marker: says nothing was deleted, and '
        'nothing is', () async {
      refuseMarker();
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        throwsA(
          isA<AccountDeletionFailure>()
              .having((f) => f.nothingDeleted, 'nothingDeleted', isTrue)
              .having((f) => f.dataDeleted, 'dataDeleted', isFalse)
              .having((f) => f.stage, 'stage', AccountDeletionStage.markAccount)
              .having((f) => f.code, 'code', 'permission-denied')
              .having(
                (f) => f.message,
                'message',
                allOf(
                  contains('Nothing was deleted'),
                  isNot(contains('may already be gone')),
                ),
              ),
        ),
      );
      await expectAliceUntouched();
      expect(storage.deleteCalls, isEmpty);
    });

    test('after the marker was refused, trying again (rules fixed) '
        'finishes', () async {
      refuseMarker();
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        throwsA(isA<AccountDeletionFailure>()),
      );
      refusing = false;

      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
      await expectOthersUntouched();
    });

    test('once an earlier attempt marked the account, a failure says data '
        'may be gone', () async {
      await db.doc('users/alice').update({
        'deletionRequestedAt': Timestamp.now(),
      });
      db.failBatchCommits = 1;
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        throwsA(
          isA<AccountDeletionFailure>()
              .having((f) => f.nothingDeleted, 'nothingDeleted', isFalse)
              .having((f) => f.message, 'message', contains('try again')),
        ),
      );
    });

    test('a failed file reports its stage, service, path, and code in the '
        'debug log, without personal data', () async {
      storage.failDeletes.add(alice.photoPaths.first);
      final logged = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
      addTearDown(() => debugPrint = original);

      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        throwsA(
          isA<AccountDeletionFailure>()
              .having(
                (f) => f.stage,
                'stage',
                AccountDeletionStage.deletePhotos,
              )
              .having((f) => f.code, 'code', 'unknown'),
        ),
      );
      final photoId = alice.photoPaths.first.split('/').last;
      expect(logged, [
        'FrameWalk account deletion failed: stage=deletePhotos '
            'service=firebase_storage path=users/{uid}/walkedRoutes/'
            '${alice.walkIds.first}/photos/$photoId code=unknown',
      ]);
      for (final secret in [password, 'alice@example.com', 'Alice_W']) {
        expect(logged.single, isNot(contains(secret)));
      }
      expect(logged.single, isNot(contains('users/alice/')));
    });

    test('an account with no walks or photos is deleted', () async {
      final empty = FakeDeletableUser(uid: 'dana', email: 'dana@example.com');
      userAuth = MockFirebaseAuth(signedIn: true, mockUser: empty);
      await db.doc('usernames/dana').set({'uid': 'dana'});
      await db.doc('users/dana').set({
        'username': 'dana',
        'email': 'dana@example.com',
        'routesCompleted': 0,
        'photosTaken': 0,
      });

      await accountsWith(storage).deleteAccount(currentPassword: password);

      expect(await exists('users/dana'), isFalse);
      expect(await exists('usernames/dana'), isFalse);
      expect(empty.wasDeleted, isTrue);
      expect(
        await accountDocuments(db, alice),
        hasLength(SeededAccount.documentCount),
      );
      await expectOthersUntouched();
    });

    test("a username reservation held by another account is never "
        "released", () async {
      await db.doc('usernames/alice_w').set({'uid': 'carol'});

      await accounts.deleteAccount(currentPassword: password);

      expect(await exists('users/alice'), isFalse);
      expect((await db.doc('usernames/alice_w').get()).data(), {
        'uid': 'carol',
      });
    });

    test("retrying doesn't change other users' statistics", () async {
      storage.failDeletes.add(alice.photoPaths.last);
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        throwsA(isA<AccountDeletionFailure>()),
      );
      storage.failDeletes.clear();
      await accounts.deleteAccount(currentPassword: password);

      final bobAccount = (await db.doc('users/bob').get()).data()!;
      expect(bobAccount['routesCompleted'], 2);
      expect(bobAccount['photosTaken'], 4);
    });

    test(
      'Storage refusing a deletion stops it before the sign-in goes',
      () async {
        final denying = _DenyingStorage(storage);
        await expectLater(
          accountsWith(denying).deleteAccount(currentPassword: password),
          deletionFailure(saying: 'try again'),
        );
        expect(user.wasDeleted, isFalse);
        expect(await exists('users/alice'), isTrue);
      },
    );

    test('bookmarks that cannot be cleared keep the sign-in; trying again '
        'finishes', () async {
      bookmarks.failClear = true;
      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        deletionFailure(),
      );
      expect(user.wasDeleted, isFalse);

      bookmarks.failClear = false;
      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
    });

    test('requires-recent-login at the last step: the data is gone, and '
        'trying again removes the sign-in', () async {
      user.deleteErrorCode = 'requires-recent-login';

      await expectLater(
        accounts.deleteAccount(currentPassword: password),
        deletionFailure(dataDeleted: true, saying: 'log in again'),
      );
      expect(await accountDocuments(db, alice), isEmpty);
      expect(accountFiles(storage, 'alice'), isEmpty);
      expect(user.wasDeleted, isFalse);

      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
    });

    test('a deletion stopped after the account record resumes', () async {
      // As if an earlier attempt deleted the account record and username,
      // then stopped before the walks and the sign-in.
      await db.doc('users/alice').delete();
      await db.doc('usernames/alice_w').delete();

      await accounts.deleteAccount(currentPassword: password);
      await expectAliceGone();
    });
  });
}

// Refuses every Storage deletion, as the rules do for someone else's file.
class _DenyingStorage extends FakePhotoStorage {
  _DenyingStorage(FakePhotoStorage original) {
    files.addAll(original.files);
  }

  @override
  Future<void> delete(String path) async =>
      throw const PhotoStorageException('unauthorized', 'denied');
}

// MockUser.delete does nothing and MockFirebaseAuth creates its own user during
// sign-up, so these record what the service does to the new user.
// ignore: must_be_immutable
class _TrackedUser extends MockUser {
  final bool deleteFails;
  bool wasDeleted = false;

  _TrackedUser({required this.deleteFails}) : super(uid: 'new-user');

  @override
  Future<void> delete() async {
    if (deleteFails) {
      throw FirebaseAuthException(code: 'requires-recent-login');
    }
    wasDeleted = true;
  }
}

// Records what AuthService asks Firebase Auth to do to the signed-in user.
// ignore: must_be_immutable
class _RecordingUser extends MockUser {
  AuthCredential? reauthCredential;
  String? verificationSentTo;
  String? newPassword;
  bool refreshedToken = false;

  // mock_exceptions matches users by value, so each needs its own uid to keep
  // one test's errors from reaching another.
  static int _count = 0;

  _RecordingUser({required String email})
    : super(uid: 'user-${_count++}', email: email);

  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential? credential,
  ) async {
    final result = await super.reauthenticateWithCredential(credential);
    reauthCredential = credential;
    return result;
  }

  @override
  Future<void> verifyBeforeUpdateEmail(
    String newEmail, [
    ActionCodeSettings? actionCodeSettings,
  ]) async {
    await super.verifyBeforeUpdateEmail(newEmail, actionCodeSettings);
    verificationSentTo = newEmail;
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    await super.updatePassword(newPassword);
    this.newPassword = newPassword;
  }

  // Set to act like production after an email change, where Firebase revokes
  // the session's refresh token so a forced token refresh fails.
  FirebaseAuthException? tokenRefreshError;

  @override
  Future<String> getIdToken([bool forceRefresh = false]) {
    if (forceRefresh) refreshedToken = true;
    final error = tokenRefreshError;
    if (forceRefresh && error != null) return Future.error(error);
    return super.getIdToken(forceRefresh);
  }
}

class _TrackedCredential extends Fake implements UserCredential {
  @override
  final User user;

  _TrackedCredential(this.user);
}

class _TrackedSignUpAuth extends MockFirebaseAuth {
  final _TrackedUser newUser;
  bool didSignOut = false;

  _TrackedSignUpAuth({bool deleteFails = false})
    : newUser = _TrackedUser(deleteFails: deleteFails);

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async => _TrackedCredential(newUser);

  @override
  Future<void> signOut() async {
    didSignOut = true;
  }
}

class _FailingFirestore extends FakeFirebaseFirestore {
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> updateFunction, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) {
    throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
  }
}
