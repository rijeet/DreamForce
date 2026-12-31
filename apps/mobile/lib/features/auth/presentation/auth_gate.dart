import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:dream_force/core/platform/plan_reminder_sync.dart';
import 'package:dream_force/core/platform/session_media.dart';
import 'package:dream_force/features/auth/domain/legal_content.dart';
import 'package:dream_force/features/auth/presentation/account_screens.dart';
import 'package:dream_force/features/auth/presentation/legal_reader_screen.dart';
import 'package:dream_force/features/profile/domain/profile_options.dart';
import 'package:dream_force/features/profile/presentation/notification_settings_card.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../data/dream_force_auth_api.dart';

class SignedInUser {
  const SignedInUser(this.email, this.name, this.photoUrl);
  final String email;
  final String? name;
  final String? photoUrl;
}

class AuthGate extends StatefulWidget {
  const AuthGate({required this.child, super.key});
  final Widget Function(SignedInUser user, Future<void> Function() onLogout)
  child;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  static const _serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );
  SignedInUser? _user;
  String? _error;
  var _loading = true;
  var _signingIn = false;
  var _termsAccepted = false;
  var _screenTimeSyncConsent = false;
  var _googleReady = false;
  var _canRetryRestore = false;
  var _creatingAccount = false;
  var _needsTerms = false;
  var _savingTerms = false;

  @override
  void initState() {
    super.initState();
    DreamForceAuthApi.sessionEnded.addListener(_onSessionEnded);
    unawaited(_restore());
  }

  @override
  void dispose() {
    DreamForceAuthApi.sessionEnded.removeListener(_onSessionEnded);
    super.dispose();
  }

  /// The server ended the session while the app was in use.
  void _onSessionEnded() {
    if (!mounted || _user == null) return;
    unawaited(_clearReminders());
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _user = null;
      _needsTerms = false;
      _creatingAccount = false;
      _error = 'Session expired. Log in again.';
    });
  }

  // The next person on this phone must not see the previous person's plan.
  Future<void> _clearReminders() async {
    await SessionMedia.scheduleSessionAlerts(const []);
    await PlanReminderSync.clear();
    await SessionMedia.applyNotificationSettings();
  }

  Future<void> _restore() async {
    try {
      _canRetryRestore = false;
      _error = null;
      final api = const DreamForceAuthApi();
      if (await api.hasSession()) {
        if (kDebugMode) await api.checkReadiness();
        final profile = jsonDecode(
          (await api.request('GET', '/v1/me')).body,
        ) as Map<String, dynamic>;
        final email = profile['email'];
        if (email is! String || email.isEmpty) {
          await api.clearSession();
          throw const AuthApiException(
            'The saved account could not be restored. Sign in again.',
          );
        }
        // An older agreement keeps the session; the person reads the new text once.
        _needsTerms =
            profile['termsAcceptedVersion'] !=
            DreamForceAuthApi.termsAcceptedVersion;
        unawaited(applyProfileNotifications(profile));
        _user = SignedInUser(
          email,
          profile['displayName'] as String?,
          profile['avatarUrl'] as String?,
        );
        if (profile['country'] != profileCountry ||
            profile['timezone'] != profileTimezone) {
          try {
            await api.request(
              'PATCH',
              '/v1/me',
              body: {
                'profile': {
                  'country': profileCountry,
                  'timezone': profileTimezone,
                },
              },
            );
          } catch (_) {
            // A restored session stays usable if only the fixed profile fields fail to sync.
          }
        }
      }
    } catch (error) {
      _error = error is AuthApiException
          ? error.message
          : 'Could not restore sign-in. Check the network, then retry. (${_safeError(error)})';
      try {
        if (error is AuthApiException && error.code == 'ACCOUNT_DELETED') {
          _error = 'This account was deleted.';
          await const DreamForceAuthApi().clearSession();
        }
        _canRetryRestore = await const DreamForceAuthApi().hasSession();
      } catch (_) {
        // Secure storage can fail briefly. Keep the saved login and offer Retry.
        _canRetryRestore = true;
      }
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _ensureGoogle() async {
    if (_googleReady) return;
    await GoogleSignIn.instance.initialize(serverClientId: _serverClientId);
    _googleReady = true;
  }

  Future<void> _signIn() async {
    if (_serverClientId.isEmpty) {
      setState(
        () => _error =
            'Add GOOGLE_SERVER_CLIENT_ID with --dart-define before signing in.',
      );
      return;
    }
    setState(() {
      _signingIn = true;
      _error = null;
    });
    try {
      await _ensureGoogle();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthApiException(
          'Google sign-in returned no ID token. Set the app’s GOOGLE_SERVER_CLIENT_ID to the Web application OAuth client ID. (GOOGLE_ID_TOKEN_MISSING)',
        );
      }
      await const DreamForceAuthApi().exchangeGoogleIdToken(
        idToken,
        termsVersion: _creatingAccount
            ? DreamForceAuthApi.termsAcceptedVersion
            : null,
        screenTimeConsentVersion: _creatingAccount && _screenTimeSyncConsent
            ? DreamForceAuthApi.screenTimeConsentVersion
            : null,
      );
      if (!mounted) return;
      setState(() {
        _loading = true;
        _creatingAccount = false;
        _termsAccepted = false;
        _screenTimeSyncConsent = false;
      });
      await _restore();
    } on AuthApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'ACCOUNT_NOT_FOUND') {
        await _forgetGoogleAccount();
        if (!mounted) return;
        setState(() {
          _creatingAccount = true;
          _error = 'No Dream Force account uses this Google account yet. Read the Terms to create one, or log in with another Google account.';
        });
        return;
      }
      setState(() => _error = error.message);
    } on GoogleSignInException catch (error) {
      if (!mounted || error.code == GoogleSignInExceptionCode.canceled) return;
      setState(
        () => _error =
            'Google sign-in could not finish. Check the Android package name and SHA-1 registration, Web client ID, and network. (${_safeError(error)})',
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Google sign-in could not finish. Check the Android package name and SHA-1 registration, Web client ID, and network. (${_safeError(error)})',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _signingIn = false);
      }
    }
  }

  Future<void> _forgetGoogleAccount() async {
    try {
      if (_serverClientId.isNotEmpty) {
        await _ensureGoogle();
        await GoogleSignIn.instance.signOut();
      }
    } catch (_) {
      // Google sign-out is best effort; Dream Force credentials are separate.
    }
  }

  Future<void> _readTerms() async {
    final agreed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => LegalReaderScreen(
          title: 'Terms and Privacy',
          documents: const [termsDocument, privacyDocument],
          onAgree: () => Navigator.pop(context, true),
        ),
      ),
    );
    if (agreed != true || !mounted) return;
    setState(() {
      _termsAccepted = true;
      _creatingAccount = true;
      _error = null;
    });
  }

  Future<void> _acceptUpdatedTerms() async {
    setState(() {
      _savingTerms = true;
      _error = null;
    });
    try {
      await const DreamForceAuthApi().acceptCurrentTerms();
      if (mounted) setState(() => _needsTerms = false);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AuthApiException
              ? error.message
              : 'Could not save your agreement. Check the network, then retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _savingTerms = false);
    }
  }

  Future<void> _logout() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await _clearReminders();
    try {
      await const DreamForceAuthApi().logout();
    } catch (error) {
      _error =
          'Local session cleared; server logout could not be confirmed. (${_safeError(error)})';
      try {
        await const DreamForceAuthApi().clearSession();
      } catch (_) {
        // Storage is unavailable; the login screen is still shown.
      }
    }
    await _forgetGoogleAccount();
    if (mounted) {
      setState(() {
        _user = null;
        _needsTerms = false;
        _creatingAccount = false;
        _canRetryRestore = false;
        _loading = false;
      });
    }
  }

  String _safeError(Object error) {
    final message = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return message.length > 180 ? '${message.substring(0, 180)}…' : message;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SplashScreen();
    if (_user != null && _needsTerms) {
      return LegalReaderScreen(
        title: 'Updated Terms and Privacy',
        intro: 'The Terms and Privacy Policy were updated. Read and agree once to continue. You stay logged in.',
        documents: const [termsDocument, privacyDocument],
        onAgree: _acceptUpdatedTerms,
        secondaryLabel: 'Log out',
        onSecondary: _logout,
        busy: _savingTerms,
        error: _error,
      );
    }
    if (_user != null) return widget.child(_user!, _logout);
    if (_canRetryRestore) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _error ?? 'Could not restore sign-in.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    setState(() => _loading = true);
                    unawaited(_restore());
                  },
                  child: const Text('Retry'),
                ),
                TextButton(
                  onPressed: _logout,
                  child: const Text('Log in again'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_creatingAccount) {
      return CreateAccountScreen(
        error: _error,
        loading: _signingIn,
        termsAccepted: _termsAccepted,
        screenTimeSyncConsent: _screenTimeSyncConsent,
        onReadTerms: _readTerms,
        onScreenTimeSyncConsentChanged: (value) =>
            setState(() => _screenTimeSyncConsent = value),
        onSignIn: _signIn,
        onLogin: () => setState(() {
          _creatingAccount = false;
          _error = null;
        }),
      );
    }
    return LoginScreen(
      error: _error,
      loading: _signingIn,
      onSignIn: _signIn,
      onCreateAccount: _readTerms,
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Image.asset(
              'assets/images/logo.jpg',
              width: 104,
              height: 104,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Dream Force',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 16),
          const CircularProgressIndicator(),
        ],
      ),
    ),
  );
}
