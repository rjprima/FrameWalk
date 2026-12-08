import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/user_account.dart';

// An authentication error with a message that is safe to show to the user.
class AuthFailure implements Exception {
  final String message;

  const AuthFailure(this.message);

  @override
  String toString() => 'AuthFailure: $message';
}

// Handles creating accounts, logging in, and logging out.
class AuthService {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  AuthService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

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
