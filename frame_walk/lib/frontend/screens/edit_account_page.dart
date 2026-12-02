import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../backend/providers/profile_provider.dart';
import '../../backend/services/auth_service.dart';
import '../widgets/delete_account_dialog.dart';

// Lets the signed-in user change their email or password, or delete their
// account, through ProfileProvider. Each needs the current password, which
// Firebase requires before changing sign-in details. Passwords are only held
// in the text fields and are cleared once used.
class EditAccountPage extends StatefulWidget {
  const EditAccountPage({
    super.key,
    required this.username,
    required this.email,
  });

  final String username;
  final String email;

  @override
  State<EditAccountPage> createState() => _EditAccountPageState();
}

class _EditAccountPageState extends State<EditAccountPage> {
  // Simple shape check; Firebase does the real validation.
  static final _validEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  final _emailFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  late final _emailController = TextEditingController(text: widget.email);
  final _emailCurrentPasswordController = TextEditingController();
  final _currentPasswordController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscureEmailCurrentPassword = true;
  bool _obscureCurrentPassword = true;
  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  bool _isUpdatingEmail = false;
  bool _isUpdatingPassword = false;

  // Set after a confirmation link is sent, until the page is left.
  String? _pendingEmail;

  // Both changes confirm the current password with Firebase, so only one
  // runs at a time.
  bool get _isBusy => _isUpdatingEmail || _isUpdatingPassword;

  @override
  void dispose() {
    _emailController.dispose();
    _emailCurrentPasswordController.dispose();
    _currentPasswordController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _updateEmail() async {
    if (_isBusy || !_emailFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final newEmail = _emailController.text.trim();
    setState(() => _isUpdatingEmail = true);
    try {
      await context.read<ProfileProvider>().requestEmailChange(
        currentPassword: _emailCurrentPasswordController.text,
        newEmail: newEmail,
      );
      if (!mounted) return;
      setState(() => _pendingEmail = newEmail);
      _showMessage(
        'We sent a confirmation link to $newEmail. Your email will change '
        'after you open it.',
      );
    } on AuthFailure catch (failure) {
      if (!mounted) return;
      _showMessage(failure.message);
    } finally {
      // The password has been used either way; it's typed again next time.
      // (After the page is gone, its controllers are already disposed.)
      if (mounted) {
        _emailCurrentPasswordController.clear();
        setState(() => _isUpdatingEmail = false);
      }
    }
  }

  Future<void> _updatePassword() async {
    if (_isBusy || !_passwordFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isUpdatingPassword = true);
    try {
      await context.read<ProfileProvider>().changePassword(
        currentPassword: _currentPasswordController.text,
        newPassword: _passwordController.text,
      );
      if (!mounted) return;
      _passwordController.clear();
      _confirmPasswordController.clear();
      _showMessage('Your password has been updated.');
    } on AuthFailure catch (failure) {
      if (!mounted) return;
      _showMessage(failure.message);
    } finally {
      if (mounted) {
        _currentPasswordController.clear();
        setState(() => _isUpdatingPassword = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // The button's label, or a spinner while its request runs.
  Widget _buttonChild(String label, {required bool loading}) {
    if (!loading) return Text(label);
    return const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }

  String? _validateCurrentPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Please enter your current password';
    }
    return null;
  }

  // Shares the same field and visibility-toggle pattern as the auth screens.
  Widget _passwordField({
    required String label,
    required TextEditingController controller,
    required bool obscure,
    required VoidCallback onToggle,
    required FormFieldValidator<String> validator,
    String? helperText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: label,
            helperText: helperText,
            suffixIcon: IconButton(
              tooltip: obscure ? 'Show password' : 'Hide password',
              onPressed: onToggle,
              icon: Icon(
                obscure
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
          ),
          validator: validator,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Signed out while open, for example because Firebase ended the session
    // after an email change: there's no account left to edit.
    if (context.watch<ProfileProvider>().status == ProfileStatus.signedOut) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: theme.colorScheme.surface,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Edit Account', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(
                'Update your email or password.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              const Text('Username'),
              const SizedBox(height: 6),
              InputDecorator(
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.lock_outline),
                  helperText: 'Your username cannot be changed.',
                ),
                child: Text(widget.username),
              ),
              const SizedBox(height: 32),
              Form(
                key: _emailFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Email', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 16),
                    const Text('Email address'),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        hintText: 'you@example.com',
                      ),
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        if (email.isEmpty) return 'Please enter your email';
                        if (!_validEmail.hasMatch(email)) {
                          return 'Please enter a valid email';
                        }
                        if (email.toLowerCase() ==
                            widget.email.trim().toLowerCase()) {
                          return 'Please enter a different email';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      label: 'Current password',
                      controller: _emailCurrentPasswordController,
                      obscure: _obscureEmailCurrentPassword,
                      onToggle: () => setState(
                        () => _obscureEmailCurrentPassword =
                            !_obscureEmailCurrentPassword,
                      ),
                      validator: _validateCurrentPassword,
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isBusy ? null : _updateEmail,
                        child: _buttonChild(
                          'Update Email',
                          loading: _isUpdatingEmail,
                        ),
                      ),
                    ),
                    if (_pendingEmail != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Check $_pendingEmail for a confirmation link. Until '
                        'you open it, keep logging in with your current email.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 24),
              Form(
                key: _passwordFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Password', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 16),
                    _passwordField(
                      label: 'Current password',
                      controller: _currentPasswordController,
                      obscure: _obscureCurrentPassword,
                      onToggle: () => setState(
                        () =>
                            _obscureCurrentPassword = !_obscureCurrentPassword,
                      ),
                      validator: _validateCurrentPassword,
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      label: 'New password',
                      controller: _passwordController,
                      obscure: _obscurePassword,
                      onToggle: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      helperText: 'Use at least 8 characters.',
                      validator: (value) {
                        if (value == null || value.length < 8) {
                          return 'Use at least 8 characters';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    _passwordField(
                      label: 'Confirm new password',
                      controller: _confirmPasswordController,
                      obscure: _obscureConfirmation,
                      onToggle: () => setState(
                        () => _obscureConfirmation = !_obscureConfirmation,
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please confirm your new password';
                        }
                        if (value != _passwordController.text) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isBusy ? null : _updatePassword,
                        child: _buttonChild(
                          'Update Password',
                          loading: _isUpdatingPassword,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 24),
              // Set apart from the changes above: outlined in the error color.
              // The password is asked for in the dialog it opens.
              Text('Delete account', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'Permanently delete your account, photos, and walking history.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                    side: BorderSide(color: theme.colorScheme.error),
                    minimumSize: const Size(double.infinity, 55),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  onPressed: _isBusy
                      ? null
                      : () => deleteAccountWithConfirmation(context),
                  icon: const Icon(Icons.delete_forever_outlined, size: 18),
                  label: const Text(
                    'Delete Account',
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
