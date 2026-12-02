import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../backend/providers/profile_provider.dart';
import '../../backend/services/auth_service.dart';

// Asks the user to confirm deleting their account and to enter their
// password, which Firebase needs before the account can be deleted, then
// deletes it through ProfileProvider. Once it's deleted, closes every screen
// opened on top of the app (the sign-out has already brought back the landing
// page underneath), forgets decoded images, and says it's done.
Future<void> deleteAccountWithConfirmation(BuildContext context) async {
  // Taken now: the calling screen is gone once the user is signed out.
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const DeleteAccountDialog(),
  );
  if (deleted != true) return;
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
  navigator.popUntil((route) => route.isFirst);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(content: Text('Your account has been deleted.')),
    );
}

// Cancel, or closing it before tapping Delete account, deletes nothing.
// While deleting it can't be closed or submitted again. Pops true once the
// account is deleted.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key});

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  bool _obscure = true;
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_deleting || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await context.read<ProfileProvider>().deleteAccount(
        currentPassword: _passwordController.text,
      );
      if (mounted) Navigator.pop(context, true);
    } on AuthFailure catch (failure) {
      if (!mounted) return;
      // The password has been used either way; it's typed again to retry.
      _passwordController.clear();
      setState(() {
        _deleting = false;
        _error = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final error = _error;

    return PopScope(
      canPop: !_deleting,
      child: AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Delete account?'),
        content: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This permanently deletes your FrameWalk account and '
                  'everything in it:',
                ),
                const SizedBox(height: 8),
                const Text('•  Your uploaded photos'),
                const Text('•  Your walking and location history'),
                const Text('•  Your username, email, and statistics'),
                const Text('•  Your saved routes on this device'),
                const SizedBox(height: 8),
                const Text(
                  "This can't be undone. Photos on your device are not "
                  'affected.',
                ),
                const SizedBox(height: 16),
                const Text('Enter your password to confirm'),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _passwordController,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  enabled: !_deleting,
                  onFieldSubmitted: (_) => _delete(),
                  decoration: InputDecoration(
                    hintText: 'Password',
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Show password' : 'Hide password',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  validator: (value) => value == null || value.isEmpty
                      ? 'Please enter your password'
                      : null,
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  // Read out by screen readers when it appears.
                  Semantics(
                    liveRegion: true,
                    child: Text(error, style: TextStyle(color: colors.error)),
                  ),
                ],
                if (_deleting) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: const Row(
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 12),
                        Expanded(child: Text('Deleting your account...')),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _deleting ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: _deleting ? null : _delete,
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
  }
}
