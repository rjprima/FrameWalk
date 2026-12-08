import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_walk/backend/providers/profile_provider.dart';
import 'package:frame_walk/backend/services/auth_service.dart';
import 'package:frame_walk/backend/services/walk_repository.dart';
import 'package:frame_walk/frontend/screens/account_page.dart';
import 'package:frame_walk/frontend/screens/auth_gate.dart';
import 'package:frame_walk/frontend/screens/edit_account_page.dart';
import 'package:frame_walk/frontend/screens/landing_page.dart';
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:provider/provider.dart';

const email = 'walker@example.com';

// [email] under another name, for _RecordingUser, whose own `email` hides it.
const _startEmail = email;

void main() {
  late _RecordingUser user;
  late MockFirebaseAuth auth;
  late FakeFirebaseFirestore firestore;
  late AuthService service;
  late ProfileProvider profile;

  setUp(() async {
    user = _RecordingUser();
    auth = MockFirebaseAuth(signedIn: true, mockUser: user);
    firestore = FakeFirebaseFirestore();
    service = AuthService(auth: auth, firestore: firestore);
    await firestore.collection('users').doc(user.uid).set({
      'username': 'walker',
      'email': email,
      'routesCompleted': 0,
      'photosTaken': 0,
    });
    profile = ProfileProvider(
      authService: service,
      walkRepository: WalkRepository(firestore: firestore),
      listenToAuthChanges: false,
    );
    await profile.refresh();
  });

  tearDown(() => profile.dispose());

  // Opens EditAccountPage on top of a root route, with the ProfileProvider
  // the app provides above MaterialApp.
  Future<void> openEditPage(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ProfileProvider>.value(
        value: profile,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      const EditAccountPage(username: 'walker', email: email),
                ),
              ),
              child: const Text('Root'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Root'));
    await tester.pumpAndSettle();
  }

  // The fields are found by their hint text. Both forms have a "Current
  // password" field: the email form's comes first.
  Finder field(String hint, {int index = 0}) =>
      find.widgetWithText(TextFormField, hint).at(index);

  Finder emailCurrentPassword() => field('Current password');
  Finder passwordCurrentPassword() => field('Current password', index: 1);

  // The email form's button comes first. Found by position because a button
  // shows a spinner instead of its label while its request runs.
  Finder button(String label) =>
      find.byType(ElevatedButton).at(label == 'Update Email' ? 0 : 1);

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(button(label));
    await tester.tap(button(label));
  }

  Future<void> requestEmailChange(
    WidgetTester tester, {
    String newEmail = 'new@example.com',
    String currentPassword = 'password123',
  }) async {
    await tester.enterText(field('you@example.com'), newEmail);
    await tester.enterText(emailCurrentPassword(), currentPassword);
    await tapButton(tester, 'Update Email');
  }

  Future<void> changePassword(
    WidgetTester tester, {
    String currentPassword = 'password123',
    String newPassword = 'newPassword456',
    String? confirmation,
  }) async {
    await tester.enterText(passwordCurrentPassword(), currentPassword);
    await tester.enterText(field('New password'), newPassword);
    await tester.enterText(
      field('Confirm new password'),
      confirmation ?? newPassword,
    );
    await tapButton(tester, 'Update Password');
  }

  String textOf(Finder formField) =>
      _controllerText(formField.evaluate().single);

  bool isEnabled(WidgetTester tester, String label) =>
      tester.widget<ElevatedButton>(button(label)).onPressed != null;

  testWidgets('the Account page opens Edit Account with the account details', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ProfileProvider>.value(
        value: profile,
        child: MaterialApp(
          home: Scaffold(body: AccountPage(authService: service)),
        ),
      ),
    );

    await tester.tap(find.text('Edit Account'));
    await tester.pumpAndSettle();

    expect(find.byType(EditAccountPage), findsOneWidget);
    expect(find.text('walker'), findsOneWidget);
    expect(find.text('Your username cannot be changed.'), findsOneWidget);
    expect(textOf(field('you@example.com')), email);
  });

  testWidgets('every password field is obscured', (tester) async {
    await openEditPage(tester);

    for (final finder in [
      emailCurrentPassword(),
      passwordCurrentPassword(),
      field('New password'),
      field('Confirm new password'),
    ]) {
      final textField = tester.widget<TextField>(
        find.descendant(of: finder, matching: find.byType(TextField)),
      );
      expect(textField.obscureText, isTrue);
    }
  });

  group('email', () {
    testWidgets('a sent link is explained without claiming the email changed', (
      tester,
    ) async {
      await openEditPage(tester);

      await requestEmailChange(tester);
      await tester.pumpAndSettle();

      expect(user.verificationSentTo, 'new@example.com');
      expect(
        find.text(
          'We sent a confirmation link to new@example.com. Your email will '
          'change after you open it.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Check new@example.com for a confirmation link'),
        findsOneWidget,
      );
      expect(textOf(emailCurrentPassword()), isEmpty);
      // Still the old email until the link is opened.
      expect(profile.email, email);
      final saved = await firestore.collection('users').doc(user.uid).get();
      expect(saved.data()!['email'], email);
    });

    testWidgets('an incorrect current password shows the error', (
      tester,
    ) async {
      whenCalling(Invocation.method(#reauthenticateWithCredential, null))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'invalid-credential'));
      await openEditPage(tester);

      await requestEmailChange(tester, currentPassword: 'wrong');
      await tester.pumpAndSettle();

      expect(find.text('Your current password is incorrect.'), findsOneWidget);
      expect(find.textContaining('Check new@example.com'), findsNothing);
      expect(user.verificationSentTo, isNull);
      expect(textOf(emailCurrentPassword()), isEmpty);
      expect(isEnabled(tester, 'Update Email'), isTrue);
    });

    testWidgets('an invalid email is not submitted', (tester) async {
      await openEditPage(tester);

      await requestEmailChange(tester, newEmail: 'not an email');
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid email'), findsOneWidget);
      expect(user.reauthCount, 0);
    });

    testWidgets('the current email is not submitted', (tester) async {
      await openEditPage(tester);

      await requestEmailChange(tester, newEmail: 'Walker@Example.com');
      await tester.pumpAndSettle();

      expect(find.text('Please enter a different email'), findsOneWidget);
      expect(user.reauthCount, 0);
    });

    testWidgets('the email and current password are required', (tester) async {
      await openEditPage(tester);
      await tester.enterText(field('you@example.com'), '');

      await tapButton(tester, 'Update Email');
      await tester.pumpAndSettle();

      expect(find.text('Please enter your email'), findsOneWidget);
      expect(find.text('Please enter your current password'), findsOneWidget);
      expect(user.reauthCount, 0);
    });

    testWidgets('shows progress and ignores more taps until it finishes', (
      tester,
    ) async {
      final release = user.holdReauthentication();
      await openEditPage(tester);

      await requestEmailChange(tester);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(isEnabled(tester, 'Update Email'), isFalse);
      expect(isEnabled(tester, 'Update Password'), isFalse);
      await tester.tap(button('Update Email'), warnIfMissed: false);
      await tester.pump();
      expect(user.reauthCount, 1);

      release.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(isEnabled(tester, 'Update Email'), isTrue);
      expect(user.verificationSentTo, 'new@example.com');
    });
  });

  group('password', () {
    testWidgets('a successful change is confirmed and the fields cleared', (
      tester,
    ) async {
      await openEditPage(tester);

      await changePassword(tester);
      await tester.pumpAndSettle();

      expect(user.newPassword, 'newPassword456');
      expect(find.text('Your password has been updated.'), findsOneWidget);
      expect(textOf(passwordCurrentPassword()), isEmpty);
      expect(textOf(field('New password')), isEmpty);
      expect(textOf(field('Confirm new password')), isEmpty);
    });

    testWidgets('an incorrect current password shows the error', (
      tester,
    ) async {
      whenCalling(Invocation.method(#reauthenticateWithCredential, null))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'wrong-password'));
      await openEditPage(tester);

      await changePassword(tester, currentPassword: 'wrong');
      await tester.pumpAndSettle();

      expect(find.text('Your current password is incorrect.'), findsOneWidget);
      expect(user.newPassword, isNull);
      expect(textOf(passwordCurrentPassword()), isEmpty);
      // The new password stays, so only the current one needs retyping.
      expect(textOf(field('New password')), 'newPassword456');
    });

    testWidgets('a weak password shows the error', (tester) async {
      whenCalling(Invocation.method(#updatePassword, null))
          .on(user)
          .thenThrow(FirebaseAuthException(code: 'weak-password'));
      await openEditPage(tester);

      await changePassword(tester);
      await tester.pumpAndSettle();

      expect(find.text('Please choose a stronger password.'), findsOneWidget);
    });

    testWidgets('mismatched new passwords are not submitted', (tester) async {
      await openEditPage(tester);

      await changePassword(tester, confirmation: 'somethingElse1');
      await tester.pumpAndSettle();

      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(user.reauthCount, 0);
    });

    testWidgets('all three fields are required', (tester) async {
      await openEditPage(tester);

      await tapButton(tester, 'Update Password');
      await tester.pumpAndSettle();

      expect(find.text('Please enter your current password'), findsOneWidget);
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      expect(find.text('Please confirm your new password'), findsOneWidget);
      expect(user.reauthCount, 0);
    });

    testWidgets('shows progress and ignores more taps until it finishes', (
      tester,
    ) async {
      final release = user.holdReauthentication();
      await openEditPage(tester);

      await changePassword(tester);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(isEnabled(tester, 'Update Password'), isFalse);
      expect(isEnabled(tester, 'Update Email'), isFalse);
      await tester.tap(button('Update Password'), warnIfMissed: false);
      await tester.pump();
      expect(user.reauthCount, 1);

      release.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Your password has been updated.'), findsOneWidget);
    });

    testWidgets('leaving the page mid-request causes no errors', (
      tester,
    ) async {
      final release = user.holdReauthentication();
      await openEditPage(tester);
      await changePassword(tester);
      await tester.pump();

      await tester.pageBack();
      await tester.pumpAndSettle();
      release.complete();
      await tester.pumpAndSettle();

      expect(find.text('Root'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the Account page after an email change', () {
    const newEmail = 'new@example.com';

    Future<Map<String, dynamic>> savedAccount() async =>
        (await firestore.collection('users').doc(user.uid).get()).data()!;

    // The account document must keep everything but the email.
    Future<void> expectOnlyEmailChanged(String expectedEmail) async {
      final data = await savedAccount();
      expect(data['email'], expectedEmail);
      expect(data['username'], 'walker');
      expect(data['routesCompleted'], 0);
      expect(data['photosTaken'], 0);
    }

    Future<void> openEditAccount(WidgetTester tester) async {
      await tester.tap(find.text('Edit Account'));
      await tester.pumpAndSettle();
    }

    // The lifecycle steps a phone goes through when switching apps.
    void leaveApp(WidgetTester tester) {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    void returnToApp(WidgetTester tester) {
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    Future<void> goBack(WidgetTester tester) async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    testWidgets('shows the new email after returning from Edit Account', (
      tester,
    ) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<ProfileProvider>.value(
          value: profile,
          child: MaterialApp(
            home: Scaffold(body: AccountPage(authService: service)),
          ),
        ),
      );
      expect(find.text('Email: $email'), findsOneWidget);

      // Requested, but the link isn't opened yet: still the old email.
      await openEditAccount(tester);
      await requestEmailChange(tester, newEmail: newEmail);
      await tester.pumpAndSettle();
      await goBack(tester);
      expect(find.text('Email: $email'), findsOneWidget);
      expect(find.text('Email: $newEmail'), findsNothing);
      await expectOnlyEmailChanged(email);

      // The link is opened (say, on a laptop) while the page is open.
      await openEditAccount(tester);
      user.confirmedEmail = newEmail;
      await goBack(tester);

      expect(find.text('Email: $newEmail'), findsOneWidget);
      expect(find.text('Email: $email'), findsNothing);
      expect(find.text('walker'), findsOneWidget);
      await expectOnlyEmailChanged(newEmail);
    });

    testWidgets('shows the new email when FrameWalk comes back on screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<ProfileProvider>.value(
          value: profile,
          child: MaterialApp(
            home: AuthGate(
              authService: service,
              signedInChild: Scaffold(body: AccountPage(authService: service)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Email: $email'), findsOneWidget);

      // The user leaves for the mail app and opens the link.
      leaveApp(tester);
      user.confirmedEmail = newEmail;
      returnToApp(tester);
      await tester.pumpAndSettle();

      expect(find.text('Email: $newEmail'), findsOneWidget);
      expect(find.text('Email: $email'), findsNothing);
      await expectOnlyEmailChanged(newEmail);
    });

    testWidgets('when Firebase ended the session, logging back in with the '
        'new email shows it', (tester) async {
      // Reloads on sign-in and sign-out, as in the app.
      final listening = ProfileProvider(
        authService: service,
        walkRepository: WalkRepository(firestore: firestore),
      );
      addTearDown(listening.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<ProfileProvider>.value(
          value: listening,
          child: MaterialApp(
            home: AuthGate(
              authService: _CurrentStateAuthService(auth, firestore),
              signedInChild: Scaffold(body: AccountPage(authService: service)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openEditAccount(tester);

      // As in production: the link is opened, Firebase revokes the session,
      // and the user comes back to FrameWalk.
      user.confirmedEmail = newEmail;
      user.tokenRefreshError = FirebaseAuthException(
        code: 'user-token-expired',
      );
      leaveApp(tester);
      returnToApp(tester);
      await tester.pumpAndSettle();

      expect(find.byType(EditAccountPage), findsNothing);
      expect(find.byType(LandingPage), findsOneWidget);
      expect(
        find.text('Your sign-in details changed. Please log in again.'),
        findsOneWidget,
      );
      // Nothing could be saved with the revoked session.
      await expectOnlyEmailChanged(email);

      // Logging in again starts a new session.
      user.tokenRefreshError = null;
      await service.logIn(email: newEmail, password: 'password123');
      await tester.pumpAndSettle();

      expect(find.byType(AccountPage), findsOneWidget);
      expect(find.text('Email: $newEmail'), findsOneWidget);
      expect(listening.account!.uid, user.uid);
      await expectOnlyEmailChanged(newEmail);
    });
  });

  testWidgets('when the session ends, Edit Account closes and the landing '
      'page explains why', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ProfileProvider>.value(
        value: profile,
        child: MaterialApp(home: AuthGate(authService: _SignedOutGate())),
      ),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const EditAccountPage(username: 'walker', email: email),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EditAccountPage), findsOneWidget);

    // Firebase ended the session after an email change; the profile notices
    // on its next refresh.
    whenCalling(Invocation.method(#reload, null))
        .on(user)
        .thenThrow(FirebaseAuthException(code: 'user-token-expired'));
    await profile.refresh();
    await tester.pumpAndSettle();

    expect(find.byType(EditAccountPage), findsNothing);
    expect(find.byType(LandingPage), findsOneWidget);
    expect(
      find.text('Your sign-in details changed. Please log in again.'),
      findsOneWidget,
    );
    expect(profile.sessionEndedMessage, isNull);
  });
}

String _controllerText(Element element) =>
    (element.widget as TextFormField).controller!.text;

// AuthService whose sign-in state is always "signed out", so AuthGate shows
// the landing page without building the signed-in tabs (which need maps).
class _SignedOutGate extends AuthService {
  _SignedOutGate()
    : super(auth: MockFirebaseAuth(), firestore: FakeFirebaseFirestore());

  @override
  Stream<User?> get authStateChanges => Stream.value(null);
}

// Like Firebase, tells each new listener the current sign-in state first.
// (MockFirebaseAuth gives its first event only to its first listener.)
class _CurrentStateAuthService extends AuthService {
  _CurrentStateAuthService(this._auth, FakeFirebaseFirestore firestore)
    : super(auth: _auth, firestore: firestore);

  final FirebaseAuth _auth;

  @override
  Stream<User?> get authStateChanges async* {
    yield _auth.currentUser;
    yield* _auth.authStateChanges();
  }
}

// Records what the page asks Firebase Auth to do, and can hold
// reauthentication open to test the loading state.
// ignore: must_be_immutable
class _RecordingUser extends MockUser {
  // mock_exceptions matches users by value, so each test needs its own uid.
  static int _count = 0;

  _RecordingUser() : super(uid: 'editor-${_count++}', email: _startEmail);

  int reauthCount = 0;
  String? verificationSentTo;

  // Set to act as if the email-change link was opened: Firebase Auth then
  // reports this email (picked up by reload, which does nothing here).
  String? confirmedEmail;

  // Set to act like production after an email change, where Firebase revokes
  // the session's refresh token so a forced token refresh fails.
  FirebaseAuthException? tokenRefreshError;

  @override
  String? get email => confirmedEmail ?? super.email;

  @override
  Future<String> getIdToken([bool forceRefresh = false]) {
    final error = tokenRefreshError;
    if (forceRefresh && error != null) return Future.error(error);
    return super.getIdToken(forceRefresh);
  }

  String? newPassword;
  Completer<void>? _hold;

  Completer<void> holdReauthentication() => _hold = Completer<void>();

  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential? credential,
  ) async {
    reauthCount++;
    await _hold?.future;
    return super.reauthenticateWithCredential(credential);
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
}
