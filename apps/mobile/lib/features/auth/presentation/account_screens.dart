import 'package:material_ui/material_ui.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({
    required this.error,
    required this.loading,
    required this.onSignIn,
    required this.onCreateAccount,
    super.key,
  });

  final String? error;
  final bool loading;
  final VoidCallback onSignIn;
  final VoidCallback onCreateAccount;

  @override
  Widget build(BuildContext context) => _AccountLayout(
    title: 'Log in',
    subtitle: 'Welcome back. Continue with the Google account you used before.',
    error: error,
    children: [
      _GoogleButton(loading: loading, onPressed: onSignIn),
      const SizedBox(height: 20),
      const Text('New to Dream Force?', textAlign: TextAlign.center),
      TextButton(
        onPressed: loading ? null : onCreateAccount,
        child: const Text('Create account'),
      ),
    ],
  );
}

class CreateAccountScreen extends StatelessWidget {
  const CreateAccountScreen({
    required this.error,
    required this.loading,
    required this.termsAccepted,
    required this.screenTimeSyncConsent,
    required this.onReadTerms,
    required this.onScreenTimeSyncConsentChanged,
    required this.onSignIn,
    required this.onLogin,
    super.key,
  });

  final String? error;
  final bool loading;
  final bool termsAccepted;
  final bool screenTimeSyncConsent;
  final VoidCallback onReadTerms;
  final ValueChanged<bool> onScreenTimeSyncConsentChanged;
  final VoidCallback onSignIn;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !loading) onLogin();
    },
    child: _AccountLayout(
      title: 'Create account',
      subtitle:
          'Use Google to protect your activities, plans, and session history.',
      error: error,
      children: [
        Card(
          child: ListTile(
            leading: Icon(
              termsAccepted ? Icons.check_circle : Icons.description_outlined,
            ),
            title: Text(
              termsAccepted
                  ? 'You agreed to the Terms and Privacy Policy'
                  : 'Read the Terms and Privacy Policy',
            ),
            subtitle: Text(
              termsAccepted
                  ? 'Tap to read them again.'
                  : 'Read and agree to continue.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: loading ? null : onReadTerms,
          ),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: screenTimeSyncConsent,
          onChanged: loading
              ? null
              : (value) => onScreenTimeSyncConsentChanged(value ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'I consent to sync daily screen-time summaries to my account.',
          ),
          subtitle: const Text(
            'App names, daily totals, local dates, and time zone are stored in your account for Screen time Insights. No event timeline is uploaded. Turn sync off any time in Insights to delete synced data.',
          ),
        ),
        const SizedBox(height: 8),
        _GoogleButton(
          loading: loading,
          onPressed: termsAccepted ? onSignIn : null,
        ),
        const SizedBox(height: 12),
        const Text(
          'Screen-time sync is optional and also requires Android Usage Access.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: loading ? null : onLogin,
          child: const Text('Already have an account? Log in'),
        ),
      ],
    ),
  );
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton({required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: loading ? null : onPressed,
    icon: const Icon(Icons.account_circle_outlined),
    label: Text(loading ? 'Connecting to Google…' : 'Continue with Google'),
  );
}

class _AccountLayout extends StatelessWidget {
  const _AccountLayout({
    required this.title,
    required this.subtitle,
    required this.error,
    required this.children,
  });

  final String title;
  final String subtitle;
  final String? error;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(28),
        children: [
          const SizedBox(height: 20),
          AspectRatio(
            aspectRatio: 1936 / 544,
            child: Image.asset(
              'assets/images/cover.jpg',
              fit: BoxFit.contain,
              semanticLabel: 'Consistency Over Intensity',
            ),
          ),
          const SizedBox(height: 28),
          Text(title, style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 8),
          Text(subtitle),
          const SizedBox(height: 24),
          if (error != null) ...[
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(error!),
              ),
            ),
            const SizedBox(height: 12),
          ],
          ...children,
        ],
      ),
    ),
  );
}
