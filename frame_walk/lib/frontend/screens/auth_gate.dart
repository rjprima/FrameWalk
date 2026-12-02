import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../backend/providers/profile_provider.dart';
import '../../backend/services/auth_service.dart';
import '../widgets/bottom_nav.dart';
import 'landing_page.dart';

// The app's root screen. Follows the sign-in state so returning users skip the
// landing page, and logging out returns to it without any manual navigation.
class AuthGate extends StatefulWidget {
  final AuthService? authService;

  // Shown while signed in. Tests pass a lighter screen than the real tabs,
  // which need Google Maps.
  final Widget signedInChild;

  const AuthGate({
    super.key,
    this.authService,
    this.signedInChild = const BottomNav(),
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  late final Stream<User?> _authStateChanges =
      (widget.authService ?? AuthService()).authStateChanges;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back to FrameWalk, for example after opening an email-change link
  // in the mail app, reloads the profile so the change (or the end of the
  // session that Firebase may cause) is noticed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _signedIn) {
      context.read<ProfileProvider?>()?.refresh();
    }
  }

  bool _signedIn = false;

  // When FrameWalk signed the user out because Firebase ended their session
  // (see ProfileProvider.sessionEndedMessage), closes screens opened on top of
  // the app, such as Edit Account, and says why on the landing page. Other
  // sign-outs leave open screens alone: a failed sign-up briefly signs in and
  // out, and its page must stay to show the error.
  void _showSessionEnded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      final message = context
          .read<ProfileProvider?>()
          ?.takeSessionEndedMessage();
      if (message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The session-ended message can arrive after the sign-out itself.
    final sessionEnded =
        context.watch<ProfileProvider?>()?.sessionEndedMessage != null;
    return StreamBuilder<User?>(
      stream: _authStateChanges,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final signedIn = snapshot.hasData;
        if (!signedIn && sessionEnded) _showSessionEnded();
        _signedIn = signedIn;
        return signedIn ? widget.signedInChild : const LandingPage();
      },
    );
  }
}
