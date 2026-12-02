# Firebase Setup

Login and account data use one Firebase project shared by the whole team: Firebase Auth for email and password sign-in, and Cloud Firestore for account data. Unlike the Maps key, **teammates don't need their own setup**. The config is committed, so `flutter pub get` and `flutter run` are enough.

**Committed config:** these files contain a Firebase API key starting with `AIza`. That's expected, because this key identifies the project rather than granting access. Access to data is controlled by `frame_walk/firestore.rules`. These are the only files allowed to contain `AIza`:

- `frame_walk/lib/firebase_options.dart`
- `frame_walk/android/app/google-services.json`
- `frame_walk/ios/Runner/GoogleService-Info.plist`

**Firestore collections:**

| Collection | Document ID | Contents |
| --- | --- | --- |
| `users` | Firebase Auth user ID | Username, email, statistics, and created date. Readable only by that user. |
| `usernames` | Lowercase username | The owner's user ID. Keeps usernames unique. |
| `users/{uid}/walks` | Generated walk ID | One walk of a route: route ID and title, status (`active` or `completed`), start and completion times, a copy of the route's stops (ID, name, coordinates, prompt, time reached), distance walked. Cancelled walks are deleted. |
| `users/{uid}/walks/{walkId}/locationPoints` | `p000000`, `p000001`, ... | GPS history for a walk: latitude, longitude, accuracy, and time recorded. |

Passwords are handled by Firebase Auth and are never stored in Firestore.

**Account editing** (Account > **Edit Account**, `edit_account_page.dart`). The username can't be changed. The email and password can, and both ask for the current password first, because Firebase requires a recent sign-in before changing them. The page calls `ProfileProvider.requestEmailChange` and `ProfileProvider.changePassword`, which use `AuthService` (`lib/backend/services/auth_service.dart`).

- **Password:** changed immediately in Firebase Auth. Nothing is written to Firestore.
- **Email:** Firebase emails a confirmation link to the new address (`verifyBeforeUpdateEmail`). The sign-in email only changes once that link is opened, so until then the app keeps showing, and saving, the old email.
- **Keeping `users/{uid}.email` in sync:** `ProfileProvider.refresh()` reloads the Firebase user and copies a changed email into the account document (`AuthService.syncAccountEmail`). It runs on sign-in, when FrameWalk comes back on screen, when the Account tab is opened, and when leaving Edit Account, so a link opened in the mail app or on another device is noticed. The write needs a fresh ID token, because `firestore.rules` checks the email in the token. Firebase revokes the session's refresh token when the email changes, so getting that token usually fails. FrameWalk then signs the user out, closes any open screens, and the landing page says to log in again. They log in with the new email, and the sync happens then.

**Rules for `users/{uid}`** (`firestore.rules`): only the owner can read or write their document, and it can't be deleted.

- **Creating it:** only `username`, `email`, `routesCompleted`, `photosTaken`, and `createdAt` are allowed. The counters must start at 0, and `email` must match the email Firebase Auth has for the user.
- **Updating it:** only three changes are allowed. `routesCompleted` can go up by exactly 1 (`WalkRepository.completeWalk`). `photosTaken` can change by at most 400 (`WalkPhotoService.saveChanges`, and `WalkRepository.countAndSyncPhotos`, which corrects it to the number of saved photo records). The Account page shows that counted number, so photos saved before the counter existed are included. `email` can be set to the user's current Firebase Auth email. The username and any other field can't change.

**If you change `firestore.rules`,** deploy them. This requires the [Firebase CLI](https://firebase.google.com/docs/cli) and access to the project:

```bash
cd frame_walk
firebase deploy --only firestore:rules
```

**If an app ID changes or a platform is added,** regenerate the config with the [FlutterFire CLI](https://firebase.google.com/docs/flutter/setup) by running `flutterfire configure` from `frame_walk`, then commit the result.

**Running the auth tests** (they use fakes, so they don't touch the real project):

```bash
cd frame_walk
flutter test test/backend/services/auth_service_test.dart test/frontend/auth_flow_test.dart \
  test/backend/providers/profile_provider_test.dart test/frontend/screens/edit_account_page_test.dart
```

**Running the account rules tests** against the Firebase emulators. This uses a `demo-` project, so it never touches the real one, and needs a running simulator or emulator. The Firebase CLI's emulators need **Java 21 or newer**. Android Studio includes one: on macOS, prefix the command with `JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"`.

```bash
cd frame_walk
firebase emulators:exec --project demo-framewalk --only auth,firestore,storage \
  "flutter test integration_test/account_rules_emulator_test.dart -d <device-id>"
```

Run one `integration_test` file per command. Passing two at once can fail on iOS with "Unable to terminate" before any test runs. On the Android emulator, add `--dart-define=EMULATOR_HOST=10.0.2.2` to the `flutter test` command.
