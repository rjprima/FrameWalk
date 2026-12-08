import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/user_account.dart';
import 'bookmark_store.dart';
import 'photo_storage.dart';
import 'walk_photo_service.dart';
import 'walk_repository.dart';

// An authentication error with a message that is safe to show to the user.
class AuthFailure implements Exception {
  final String message;

  const AuthFailure(this.message);

  @override
  String toString() => 'AuthFailure: $message';
}

// The steps of AuthService.deleteAccount after the password is confirmed,
// in order.
enum AccountDeletionStage {
  markAccount,
  listWalks,
  deletePhotos,
  deleteWalk,
  deleteAccountRecords,
  clearBookmarks,
  deleteSignIn,
}

// Account deletion failed after the password was accepted.
//   nothingDeleted  no data has been deleted, by this or an earlier attempt
//                   (it stopped before the first deletion)
//   dataDeleted     all FrameWalk data is gone and only the sign-in remains
//   stage, code     where it stopped and the Firebase error code, for
//                   diagnosis (never shown as-is)
// Trying again resumes where it stopped.
class AccountDeletionFailure extends AuthFailure {
  final bool dataDeleted;
  final bool nothingDeleted;
  final AccountDeletionStage? stage;
  final String? code;

  const AccountDeletionFailure(
    super.message, {
    this.dataDeleted = false,
    this.nothingDeleted = false,
    this.stage,
    this.code,
  });
}

// Handles creating accounts, logging in and out, changing the email and
// password, and deleting accounts.
class AuthService {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  // Only account deletion uses these. The defaults are created when first
  // needed, so making an AuthService needs no Firebase Storage or
  // SharedPreferences (tests pass fakes).
  final WalkRepository? _walkRepositoryOverride;
  final WalkPhotoService? _photoServiceOverride;
  final BookmarkStore? _bookmarkStoreOverride;
  late final WalkRepository _walks =
      _walkRepositoryOverride ?? WalkRepository(firestore: _firestore);
  late final WalkPhotoService _photos =
      _photoServiceOverride ??
      WalkPhotoService(
        auth: _auth,
        firestore: _firestore,
        walkRepository: _walks,
      );
  late final BookmarkStore _bookmarks =
      _bookmarkStoreOverride ?? SharedPreferencesBookmarkStore();

  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    WalkRepository? walkRepository,
    WalkPhotoService? photoService,
    BookmarkStore? bookmarkStore,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance,
       _walkRepositoryOverride = walkRepository,
       _photoServiceOverride = photoService,
       _bookmarkStoreOverride = bookmarkStore;

  // Emits the signed-in user, or null when nobody is signed in.
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // The signed-in user's ID, or null when nobody is signed in.
  String? get currentUserId => _auth.currentUser?.uid;

  // The account saved by createAccount, or null if [uid] has no account
  // document. Firestore errors are passed on to the caller.
  Future<UserAccount?> fetchAccount(String uid) async {
    final doc = await _firestore.collection('users').doc(uid).get();
    final data = doc.data();
    return data == null ? null : UserAccount.fromMap(doc.id, data);
  }

  Future<void> createAccount({
    required String email,
    required String username,
    required String password,
  }) async {
    final User user;
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      user = credential.user!;
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_messageForAuthError(error));
    }

    // Firestore can only be used once signed in, so the username check has to
    // come after creating the user. Any failure here must remove that user, or
    // their email would stay taken by an account with no data.
    // Saved exactly as Firebase Auth reports it, which is what firestore.rules
    // compares the email field against.
    final account = UserAccount(
      uid: user.uid,
      username: username.trim(),
      email: user.email ?? email.trim(),
    );
    final bool isSaved;
    try {
      isSaved = await _saveNewAccount(account);
    } on FirebaseException {
      await _discardUser(user);
      throw const AuthFailure(
        "We couldn't finish creating your account. Please try again.",
      );
    }
    if (!isSaved) {
      await _discardUser(user);
      throw const AuthFailure('That username is already taken.');
    }
  }

  Future<void> logIn({required String email, required String password}) async {
    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_messageForAuthError(error));
    }
  }

  Future<void> logOut() => _auth.signOut();

  // ------------------------------------------------------ profile editing

  // Starts changing the signed-in user's email. Firebase sends a link to
  // [newEmail]; the sign-in email only changes once the user opens it, so
  // nothing in Firestore changes here. syncAccountEmail copies the new email
  // to users/{uid} once Firebase reports it.
  //
  // [currentPassword] confirms it's really the user, which Firebase requires
  // for changes to sign-in details. Throws AuthFailure.
  Future<void> requestEmailChange({
    required String currentPassword,
    required String newEmail,
  }) async {
    final email = newEmail.trim();
    final user = await _reauthenticate(currentPassword);
    if (email.toLowerCase() == (user.email ?? '').toLowerCase()) {
      throw const AuthFailure('That is already your email.');
    }
    try {
      await user.verifyBeforeUpdateEmail(email);
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_messageForAccountChangeError(error));
    }
  }

  // Changes the signed-in user's password. Only Firebase Auth stores it;
  // nothing is written to Firestore. Throws AuthFailure.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = await _reauthenticate(currentPassword);
    try {
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_messageForAccountChangeError(error));
    }
  }

  // Makes [account].email match the signed-in user's email in Firebase Auth,
  // which changes when the user opens an email-change link (in FrameWalk's
  // absence, possibly on another device). Returns the account with the email
  // Firebase Auth has now, which is what the app should show.
  //
  // Copying it to users/{uid} needs an ID token that carries the new email
  // (firestore.rules checks it), so the token is refreshed first. Firebase
  // revokes the session's refresh token when the email changes, so this
  // usually fails: then the user is signed out (AuthFailure) and logs in again
  // with the new email, and the copy happens on that sign-in.
  //
  // Offline, the reload fails and its error is passed on with the account
  // unchanged. If only the Firestore write fails, the new email is still
  // returned and the write is retried on the next sync, since the document
  // still differs.
  Future<UserAccount> syncAccountEmail(UserAccount account) async {
    var user = _auth.currentUser;
    if (user == null || user.uid != account.uid) return account;
    await _endSessionIfExpired(user.reload);
    user = _auth.currentUser;
    final authEmail = user?.email;
    if (user == null || authEmail == null || authEmail == account.email) {
      return account;
    }
    // The cached token still has the old email until it's refreshed.
    final refreshed = user;
    await _endSessionIfExpired(() => refreshed.getIdToken(true));
    try {
      await _firestore
          .collection('users')
          .doc(account.uid)
          .update({'email': authEmail})
          // Firestore only completes a write once the server confirms it; the
          // write stays queued if this gives up.
          .timeout(_syncWriteTimeout);
    } catch (error) {
      debugPrint('Could not save the new email yet: $error');
    }
    return account.copyWith(email: authEmail);
  }

  static const _syncWriteTimeout = Duration(seconds: 10);

  // ------------------------------------------------------ account deletion

  // Permanently deletes the signed-in user's account and everything FrameWalk
  // stores for them:
  //
  //   Storage    users/{uid}/walkedRoutes/{walkId}/photos/*   image files
  //   Firestore  users/{uid}/walks/{walkId}/photos/*          photo metadata
  //              users/{uid}/walks/{walkId}/locationPoints/*  GPS history
  //              users/{uid}/walks/{walkId}                   walks (WalkedRoutes)
  //              users/{uid}, usernames/{name}                account, username
  //   Device     bookmarks (BookmarkStore)
  //   Auth       the Firebase Auth user
  //
  // Shared routes and their stops (WalkingRoutes, RouteStops) and other users'
  // data are never touched: every path is built from the signed-in user's own
  // ID, and the rules refuse anything else.
  //
  // It runs on the device with the user's own sign-in. Everything above is
  // the user's own and the rules let them delete only that, so no trusted
  // backend (and no privileged credential) is needed.
  //
  // Order, and why:
  //   1. Confirm the password. Firebase requires a recent sign-in to delete
  //      the user, and a wrong password must stop this before anything is
  //      deleted.
  //   2. Mark users/{uid} (deletionRequestedAt). firestore.rules only allows
  //      deleting completed walks, the account and its username once it's
  //      marked, and the Account page shows an unfinished deletion from it.
  //   3. For each walk: its photos (files, then metadata; WalkPhotoService),
  //      then its GPS history and the walk itself (WalkRepository).
  //   4. users/{uid} and usernames/{name} together, in one batch.
  //   5. This device's bookmarks.
  //   6. The Firebase Auth user, last, because every step above needs the
  //      user signed in.
  //
  // Every step skips what's already gone, so after a failure the user tries
  // again and it resumes where it stopped. Success is only reported once all
  // of it succeeded. The password goes straight to Firebase Auth; it's never
  // stored or logged. A second call while one is running joins it.
  //
  // Throws AuthFailure (wrong password, signed out) or AccountDeletionFailure.
  Future<void> deleteAccount({required String currentPassword}) {
    return _deletion ??= _deleteAccount(currentPassword)
        .whenComplete(() => _deletion = null);
  }

  Future<void>? _deletion;

  Future<void> _deleteAccount(String currentPassword) async {
    // 1.
    final User user;
    try {
      user = await _reauthenticate(currentPassword);
    } on AuthFailure catch (failure) {
      _logDeletion('reauthenticate', 'firebase_auth', null, failure.message);
      rethrow;
    }
    final uid = user.uid;

    // Whether anything may have been deleted, by this attempt or an earlier
    // one; decides what the user is told if a step fails.
    var started = false;

    // Runs one step. On failure, logs where (debug builds) and throws an
    // AccountDeletionFailure saying whether anything was deleted.
    Future<T> step<T>(
      AccountDeletionStage stage,
      String service,
      String path,
      Future<T> Function() action,
    ) async {
      try {
        return await action();
      } catch (error) {
        final (code, errorService, errorPath) = _describeError(error);
        _logDeletion(
          stage.name,
          errorService ?? service,
          errorPath ?? path,
          code,
        );
        throw AccountDeletionFailure(
          _messageForDeletionError(code, started: started),
          nothingDeleted: !started,
          stage: stage,
          code: code,
        );
      }
    }

    // 2.
    final account = await step(
      AccountDeletionStage.markAccount,
      'cloud_firestore',
      'users/{uid}',
      () => _markForDeletion(uid),
    );
    // Marked by an earlier attempt, or already deleted by one.
    started = account != _AccountState.newlyMarked;
    // 3.
    final walkIds = await step(
      AccountDeletionStage.listWalks,
      'cloud_firestore',
      'users/{uid}/walks',
      () => _walks.fetchAllWalkIds(uid),
    );
    started = true;
    for (final walkId in walkIds) {
      await step(
        AccountDeletionStage.deletePhotos,
        'firebase_storage',
        'users/{uid}/walkedRoutes/$walkId/photos',
        () => _photos.deleteAllPhotos(walkId),
      );
      await step(
        AccountDeletionStage.deleteWalk,
        'cloud_firestore',
        'users/{uid}/walks/$walkId',
        () => _walks.deleteWalkById(uid, walkId),
      );
    }
    // 4.
    if (account != _AccountState.missing) {
      await step(
        AccountDeletionStage.deleteAccountRecords,
        'cloud_firestore',
        'users/{uid} + usernames/{username}',
        () => _deleteAccountRecords(uid),
      );
    }
    // 5.
    await step(
      AccountDeletionStage.clearBookmarks,
      'device',
      'bookmarks',
      () => _bookmarks.clear(uid),
    );

    // 6. Firebase signs the user out as it deletes them.
    try {
      await user.delete();
    } on FirebaseAuthException catch (error) {
      _logDeletion(
        AccountDeletionStage.deleteSignIn.name,
        'firebase_auth',
        'user',
        error.code,
      );
      throw AccountDeletionFailure(
        'Your FrameWalk data was deleted, but your sign-in could not be '
        'removed. ${_messageForAccountChangeError(error)}',
        dataDeleted: true,
        stage: AccountDeletionStage.deleteSignIn,
        code: error.code,
      );
    }
    try {
      await _auth.signOut();
    } catch (_) {}
  }

  // Adds the deletion marker to users/{uid} unless it's there already.
  Future<_AccountState> _markForDeletion(String uid) async {
    final account = _firestore.collection('users').doc(uid);
    final snapshot = await account.get();
    if (!snapshot.exists) return _AccountState.missing;
    if (snapshot.data()?['deletionRequestedAt'] != null) {
      return _AccountState.alreadyMarked;
    }
    await account.update({'deletionRequestedAt': FieldValue.serverTimestamp()});
    return _AccountState.newlyMarked;
  }

  // The error code, and when known the service and the path that failed (the
  // user ID left as {uid}).
  (String, String?, String?) _describeError(Object error) {
    String? path;
    var cause = error;
    if (cause is PhotoFailure) {
      final photoId = cause.photoId;
      if (photoId != null && cause.walkedRouteId != null) {
        path =
            'users/{uid}/walkedRoutes/${cause.walkedRouteId}/photos/$photoId';
      }
      if (cause.cause != null) cause = cause.cause!;
    }
    return switch (cause) {
      FirebaseException(:final code, :final plugin) => (code, plugin, path),
      PhotoStorageException(:final code) => (code, 'firebase_storage', path),
      _ => (cause.runtimeType.toString(), null, path),
    };
  }

  // Debug builds only. Never logs the password, tokens, email, username, or
  // user ID.
  static void _logDeletion(
    String stage,
    String service,
    String? path,
    String code,
  ) {
    if (kReleaseMode) return;
    debugPrint(
      'FrameWalk account deletion failed: stage=$stage service=$service '
      'path=${path ?? '-'} code=$code',
    );
  }

  // Deletes users/{uid} and releases its username in one batch, so the name
  // is never free while the account exists. Only a reservation that names
  // [uid] is released.
  Future<void> _deleteAccountRecords(String uid) async {
    final account = _firestore.collection('users').doc(uid);
    final snapshot = await account.get();
    if (!snapshot.exists) return;
    final batch = _firestore.batch();
    final username = snapshot.data()?['username'];
    if (username is String && username.isNotEmpty) {
      final reservation = _firestore
          .collection('usernames')
          .doc(username.toLowerCase());
      if ((await reservation.get()).data()?['uid'] == uid) {
        batch.delete(reservation);
      }
    }
    batch.delete(account);
    await batch.commit();
  }

  // Never includes the error's own text, which could contain user data.
  String _messageForDeletionError(String code, {required bool started}) {
    final offline = const {
      'unavailable',
      'deadline-exceeded',
      'network-request-failed',
      'retry-limit-exceeded',
    }.contains(code);
    final refused = const {
      'permission-denied',
      'unauthorized',
      'unauthenticated',
    }.contains(code);
    if (!started) {
      const nothing = 'Nothing was deleted.';
      if (offline) {
        return 'Please check your internet connection and try again. $nothing';
      }
      if (refused) {
        return "FrameWalk couldn't start deleting your account because the "
            'server refused the request. $nothing Please try again later.';
      }
      return 'Your account could not be deleted. $nothing Please try again.';
    }
    const unfinished =
        'Your account was not fully deleted, and some of your data may '
        'already be gone. Please try again to finish.';
    if (offline) return 'Please check your internet connection. $unfinished';
    if (refused) {
      return 'FrameWalk was not allowed to delete some of your data. '
          '$unfinished';
    }
    return unfinished;
  }

  // Runs [action]. If Firebase says the session has ended, signs out and
  // throws AuthFailure; other errors are passed on.
  Future<void> _endSessionIfExpired(Future<Object?> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      if (!_sessionEndedCodes.contains(error.code)) rethrow;
      await _auth.signOut();
      throw const AuthFailure(
        'Your sign-in details changed. Please log in again.',
      );
    }
  }

  static const _sessionEndedCodes = {
    'user-token-expired',
    'user-not-found',
    'user-disabled',
    'invalid-user-token',
  };

  // Confirms the user's identity with their current password, as Firebase
  // requires before changing the email or password.
  Future<User> _reauthenticate(String currentPassword) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      throw const AuthFailure('Please log in again.');
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: currentPassword),
      );
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_messageForAccountChangeError(error));
    }
    return user;
  }

  // Messages for reauthenticating and changing the email or password. Never
  // includes Firebase's own message, which can echo what was entered.
  String _messageForAccountChangeError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-mismatch':
        return 'Your current password is incorrect.';
      case 'requires-recent-login':
      case 'user-token-expired':
      case 'user-not-found':
      case 'invalid-user-token':
        return 'For your security, please log out and log in again, then '
            'try again.';
      case 'email-already-in-use':
        return 'An account with this email already exists.';
      case 'invalid-email':
      case 'invalid-new-email':
        return 'Please enter a valid email.';
      case 'weak-password':
        return 'Please choose a stronger password.';
      case 'operation-not-allowed':
        return 'This change is not available right now.';
      case 'user-disabled':
      case 'too-many-requests':
      case 'network-request-failed':
        return _messageForAuthError(error);
      default:
        return 'Something went wrong. Please try again.';
    }
  }

  // Reserves the username and writes the account together, so two people can't
  // claim the same name. Returns false if the username is already taken.
  Future<bool> _saveNewAccount(UserAccount account) {
    final usernameDoc = _firestore
        .collection('usernames')
        .doc(account.username.toLowerCase());
    final accountDoc = _firestore.collection('users').doc(account.uid);

    return _firestore.runTransaction<bool>((transaction) async {
      final existingUsername = await transaction.get(usernameDoc);
      if (existingUsername.exists) {
        return false;
      }
      transaction.set(usernameDoc, {'uid': account.uid});
      transaction.set(accountDoc, {
        ...account.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
  }

  Future<void> _discardUser(User user) async {
    try {
      await user.delete();
    } on FirebaseAuthException {
      await _auth.signOut();
    }
  }

  String _messageForAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'An account with this email already exists.';
      case 'invalid-email':
        return 'Please enter a valid email.';
      case 'weak-password':
        return 'Please choose a stronger password.';
      // Firebase may report any of these for a failed login. They share one
      // message so the app doesn't reveal which emails have accounts.
      case 'invalid-credential':
      case 'user-not-found':
      case 'wrong-password':
        return 'Incorrect email or password.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'Please check your internet connection and try again.';
      default:
        return 'Something went wrong. Please try again.';
    }
  }
}

// What _markForDeletion found.
enum _AccountState { newlyMarked, alreadyMarked, missing }
