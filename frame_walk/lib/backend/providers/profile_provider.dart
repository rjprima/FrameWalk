import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/user_account.dart';
import '../../models/walked_route.dart';
import '../services/auth_service.dart';
import '../services/walk_repository.dart';

enum ProfileStatus {
  // Nothing loaded yet.
  initial,
  loading,
  loaded,

  // Nobody is signed in, so there is no profile to show.
  signedOut,

  // Loading failed. See [ProfileProvider.errorMessage].
  error,
}

// Single source of truth for the Account page: the signed-in user's account,
// their completed walks, and their statistics.
//
// It only coordinates. AuthService reads the account and WalkRepository reads
// the walks. routesCompleted is the account document's counter, which
// WalkRepository.completeWalk updates in the same write as the walk. The photo
// count is counted from the saved photo records on each refresh
// (WalkRepository.countAndSyncPhotos), because photos saved before the
// account's photosTaken counter existed were never added to it.
//
// Call [refresh] after anything that changes that data (finishing a walk,
// saving photos). It also reloads by itself whenever the user signs in or out.
class ProfileProvider extends ChangeNotifier {
  /// Creates a ProfileProvider.
  /// Params:
  ///  authService, walkRepository - default to the real Firebase-backed ones;
  ///  unit tests pass their own built on fakes
  ///  listenToAuthChanges - true to reload on sign-in and sign-out. Tests can
  ///  turn it off and call refresh themselves
  ProfileProvider({
    AuthService? authService,
    WalkRepository? walkRepository,
    bool listenToAuthChanges = true,
  }) : _authService = authService ?? AuthService(),
       _walkRepository = walkRepository ?? WalkRepository() {
    if (listenToAuthChanges) {
      _authSub = _authService.authStateChanges.listen(
        (_) => refresh(),
        onError: (Object _) {},
      );
    }
  }

  final AuthService _authService;
  final WalkRepository _walkRepository;
  StreamSubscription<Object?>? _authSub;

  ProfileStatus _status = ProfileStatus.initial;
  String? _errorMessage;
  UserAccount? _account;
  List<WalkedRoute> _walkedRoutes = const [];

  // Increases with every refresh, so a slow earlier load can't overwrite the
  // result of a newer one (for example, after switching accounts).
  int _loadCount = 0;
  bool _disposed = false;

  ProfileStatus get status => _status;
  bool get isLoading => _status == ProfileStatus.loading;
  String? get errorMessage => _errorMessage;

  // Null until loaded, and when signed out.
  UserAccount? get account => _account;
  String? get username => _account?.username;
  String? get email => _account?.email;

  // Completed walks, newest first.
  List<WalkedRoute> get walkedRoutes => List.unmodifiable(_walkedRoutes);

  // True when an earlier account deletion didn't finish: the account is
  // marked, or its data is already gone but the sign-in isn't. The Account
  // page offers to finish it.
  bool get accountDeletionPending =>
      (_account?.deletionRequested ?? false) ||
      _deletionIncomplete ||
      _accountMissing;
  bool _deletionIncomplete = false;

  // Signed in, but users/{uid} doesn't exist. Account creation never leaves
  // a sign-in without one (it removes the user if saving fails), so this is
  // an account deletion that removed the data but not the sign-in.
  bool _accountMissing = false;

  bool get isDeletingAccount => _deletion != null;
  Future<void>? _deletion;

  int get routesCompleted => _account?.routesCompleted ?? 0;
  int get photosUploaded => _account?.photosTaken ?? 0;

  // Reloads the account and walks for whoever is signed in now. Never throws;
  // failures are reported through [status] and [errorMessage]. If a reload
  // fails, the last loaded data for the same user is kept so the page can
  // still show it.
  Future<void> refresh() async {
    final load = ++_loadCount;
    final uid = _authService.currentUserId;
    if (uid == null) {
      _deletionIncomplete = false;
      _accountMissing = false;
      _clearData();
      _errorMessage = null;
      _setStatus(ProfileStatus.signedOut);
      return;
    }

    // Another user's data must never show, even briefly.
    if (_account != null && _account!.uid != uid) _clearData();
    _errorMessage = null;
    _setStatus(ProfileStatus.loading);

    final UserAccount? account;
    final List<WalkedRoute> walks;
    try {
      (account, walks) = await (
        _authService.fetchAccount(uid),
        _walkRepository.fetchCompletedWalks(uid),
      ).wait;
    } catch (error) {
      if (load != _loadCount) return;
      _errorMessage = "Couldn't load your profile. Check your connection.";
      _setStatus(ProfileStatus.error);
      return;
    }
    if (load != _loadCount) return;

    _accountMissing = account == null;
    if (account == null) {
      _clearData();
      _errorMessage = "We couldn't find your account information.";
      _setStatus(ProfileStatus.error);
      return;
    }

    // Picks up an email change the user confirmed from the link Firebase
    // sent. If it can't be checked now (offline), the stored email is shown
    // and checked again on the next refresh.
    var synced = account;
    try {
      synced = await _authService.syncAccountEmail(account);
    } on AuthFailure catch (failure) {
      // The session ended and the user was signed out; the sign-out reloads
      // this provider as signed out. Kept in [sessionEndedMessage] so the
      // signed-out screen can explain why.
      _sessionEndedMessage = failure.message;
      if (load != _loadCount) return;
      _clearData();
      _setStatus(ProfileStatus.signedOut);
      return;
    } catch (_) {}
    if (load != _loadCount) return;

    // If photos can't be counted now, shows the last count instead, never 0.
    int photos;
    try {
      photos = await _walkRepository.countAndSyncPhotos(
        uid,
        walks,
        storedCount: account.photosTaken,
      );
    } catch (_) {
      photos = _account?.photosTaken ?? account.photosTaken;
    }
    if (load != _loadCount) return;
    _sessionEndedMessage = null;
    _account = synced.copyWith(photosTaken: photos);
    _walkedRoutes = walks;
    _setStatus(ProfileStatus.loaded);
  }

  // Why the user was signed out, when FrameWalk signed them out because
  // Firebase ended their session (as it does after an email change). Unlike
  // [errorMessage], it survives the reload that the sign-out triggers.
  String? get sessionEndedMessage => _sessionEndedMessage;
  String? _sessionEndedMessage;

  // Returns [sessionEndedMessage] and clears it, so it's shown only once.
  String? takeSessionEndedMessage() {
    final message = _sessionEndedMessage;
    _sessionEndedMessage = null;
    return message;
  }

  // For the Edit Account page. Each throws AuthFailure with a message to show.

  // Sends a confirmation link to [newEmail]. The email shown here changes
  // only after the user opens that link (picked up by [refresh]), so the UI
  // should say to check their inbox rather than that the email changed.
  Future<void> requestEmailChange({
    required String currentPassword,
    required String newEmail,
  }) => _authService.requestEmailChange(
    currentPassword: currentPassword,
    newEmail: newEmail,
  );

  // Changes the password immediately. No profile data changes.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => _authService.changePassword(
    currentPassword: currentPassword,
    newPassword: newPassword,
  );

  // Permanently deletes the account and all its data (AuthService
  // .deleteAccount). On success the user is signed out and nothing of theirs
  // is kept here. Throws AuthFailure (AccountDeletionFailure once the
  // password was accepted); then the profile reloads to show what's left. A
  // call while a deletion is running joins it.
  Future<void> deleteAccount({required String currentPassword}) {
    final running = _deletion;
    if (running != null) return running;
    final deletion = _deleteAccount(currentPassword);
    _deletion = deletion;
    _notify();
    return deletion.whenComplete(() {
      _deletion = null;
      _notify();
    });
  }

  Future<void> _deleteAccount(String currentPassword) async {
    try {
      await _authService.deleteAccount(currentPassword: currentPassword);
    } on AccountDeletionFailure catch (failure) {
      // Only once something is gone; a deletion that never started leaves
      // the account as it was.
      if (!failure.nothingDeleted) _deletionIncomplete = true;
      unawaited(refresh());
      rethrow;
    }
    // A load still running belongs to the deleted account; it must not fill
    // the provider back in.
    _loadCount++;
    _deletionIncomplete = false;
    _accountMissing = false;
    _clearData();
    _errorMessage = null;
    _sessionEndedMessage = null;
    _setStatus(ProfileStatus.signedOut);
  }

  void _clearData() {
    _account = null;
    _walkedRoutes = const [];
  }

  void _setStatus(ProfileStatus status) {
    _status = status;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authSub?.cancel();
    super.dispose();
  }
}
