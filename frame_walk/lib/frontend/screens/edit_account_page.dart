import 'package:flutter/material.dart';

// UI shell only. The submit handlers validate input but do not change account
// data. Connect email/password updates in those handlers when the service is ready.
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
  final _emailFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  late final _emailController = TextEditingController(text: widget.email);
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmation = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _updateEmail() {
    if (!_emailFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    // TODO: connect the email update flow, including any verification or
    // reauthentication, and refresh ProfileProvider after a confirmed change.
    _showUnavailable('Email');
  }

  void _updatePassword() {
    if (!_passwordFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    // TODO: connect the password update flow and any reauthentication. Keep
    // password values out of profile data, navigation results, and logs.
    _showUnavailable('Password');
  }

  void _showUnavailable(String section) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '$section updates are not available yet. '
            'Your account has not changed.',
          ),
        ),
      );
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
                        if (!email.contains('@') || !email.contains('.')) {
                          return 'Please enter a valid email';
                        }
                        if (email == widget.email.trim()) {
                          return 'Please enter a different email';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _updateEmail,
                        child: const Text('Update Email'),
                      ),
                    ),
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
                      label: 'New password',
                      controller: _passwordController,
                      obscure: _obscurePassword,
                      onToggle: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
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
                        onPressed: _updatePassword,
                        child: const Text('Update Password'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
