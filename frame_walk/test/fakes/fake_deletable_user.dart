import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';

// A signed-in user for account deletion tests. MockUser accepts any password
// and its delete() does nothing, so this checks the password and records
// what happens.
// ignore: must_be_immutable
class FakeDeletableUser extends MockUser {
  FakeDeletableUser({
    required super.uid,
    required String email,
    this.password = 'password123',
  }) : super(email: email);

  final String password;

  int reauthCount = 0;
  int deleteCount = 0;
  bool get wasDeleted => deleteCount > 0;

  // Makes the next delete() fail with this code, e.g. 'requires-recent-login'.
  String? deleteErrorCode;

  // Makes reauthenticating fail with this code whatever the password, e.g.
  // 'network-request-failed'.
  String? reauthErrorCode;

  // While set, reauthenticating waits for it, to look at the app mid-way.
  Completer<void>? hold;

  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential? credential,
  ) async {
    reauthCount++;
    await hold?.future;
    final error = reauthErrorCode;
    if (error != null) throw FirebaseAuthException(code: error);
    if (credential is! EmailAuthCredential || credential.password != password) {
      throw FirebaseAuthException(code: 'invalid-credential');
    }
    return super.reauthenticateWithCredential(credential);
  }

  @override
  Future<void> delete() async {
    final error = deleteErrorCode;
    if (error != null) {
      deleteErrorCode = null;
      throw FirebaseAuthException(code: error);
    }
    deleteCount++;
  }
}
