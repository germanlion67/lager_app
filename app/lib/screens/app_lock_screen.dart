// lib/screens/app_lock_screen.dart
// Vollbild-Sperrbildschirm mit Geräteauthentifizierung über den System-Dialog.

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../services/app_lock_service.dart';

class AppLockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  final Future<bool> Function(String password)? onRecover;
  @visibleForTesting
  final LocalAuthentication? authentication;

  const AppLockScreen({
    super.key,
    required this.onUnlocked,
    this.onRecover,
    this.authentication,
  });

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  late final _auth = widget.authentication ?? LocalAuthentication();
  bool _isBiometricAvailable = false;
  bool _isAuthenticating = false;
  bool _isRecoveryDialogOpen = false;
  bool _hasAttemptedAuthentication = false;
  bool _unlocked = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _checkBiometricsAndAutoStart();
  }

  /// Prüft Biometrie-Verfügbarkeit und startet automatisch den System-Dialog.
  Future<void> _checkBiometricsAndAutoStart() async {
    try {
      final biometrics = await _auth.getAvailableBiometrics();
      if (!mounted) return;
      setState(() => _isBiometricAvailable = biometrics.isNotEmpty);
    } catch (_) {
      // Auch ohne erfolgreiche Verfügbarkeitsprüfung bleibt ein manueller
      // Geräteauthentifizierungsversuch möglich.
    }
    if (mounted &&
        _isBiometricAvailable &&
        AppLockService().isBiometricsEnabled &&
        !_hasAttemptedAuthentication) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) {
          if (mounted && !_hasAttemptedAuthentication) _authenticate();
        },
      );
    }
  }

  Future<void> _authenticate() async {
    if (!mounted || _isAuthenticating || _unlocked) return;

    setState(() {
      _hasAttemptedAuthentication = true;
      _isAuthenticating = true;
      _errorMessage = null;
    });

    try {
      var retriedFallback = false;
      while (mounted) {
        try {
          final authenticated = await _auth.authenticate(
            localizedReason: 'Bitte entsperren Sie die Lager-App',
            biometricOnly: false,
            sensitiveTransaction: false,
            persistAcrossBackgrounding: true,
          );
          if (!mounted) return;
          if (authenticated) {
            _unlocked = true;
            widget.onUnlocked();
          } else {
            setState(() {
              _errorMessage =
                  'Authentifizierung nicht erfolgreich. Bitte erneut versuchen.';
            });
          }
          return;
        } on LocalAuthException catch (e) {
          if (!mounted) return;
          if (e.code == LocalAuthExceptionCode.userRequestedFallback &&
              !retriedFallback) {
            // Guard bleibt auch zwischen den beiden Systemdialogen aktiv.
            retriedFallback = true;
            continue;
          }
          final message = switch (e.code) {
            LocalAuthExceptionCode.noBiometricsEnrolled =>
              'Keine Biometrie eingerichtet. Versuchen Sie die Geräteauthentifizierung erneut.',
            LocalAuthExceptionCode.noCredentialsSet =>
              'Keine Geräteanmeldedaten eingerichtet. Bitte richten Sie eine Gerätesperre ein.',
            LocalAuthExceptionCode.temporaryLockout =>
              'Zu viele Versuche. Bitte warten Sie einen Moment.',
            LocalAuthExceptionCode.biometricLockout =>
              'Biometrie gesperrt. Das Betriebssystem entscheidet über weitere Anmeldemethoden.',
            LocalAuthExceptionCode.noBiometricHardware =>
              'Keine Biometrie-Hardware auf diesem Gerät.',
            LocalAuthExceptionCode.userCanceled =>
              'Authentifizierung abgebrochen.',
            LocalAuthExceptionCode.userRequestedFallback =>
              'Eine andere Anmeldemethode konnte nicht geöffnet werden. Bitte erneut versuchen.',
            _ => 'Authentifizierung fehlgeschlagen. Bitte erneut versuchen.',
          };
          setState(() => _errorMessage = message);
          return;
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage =
              'Authentifizierung fehlgeschlagen. Bitte erneut versuchen.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isAuthenticating = false);
      }
    }
  }

  Future<void> _recoverWithPocketBase() async {
    final onRecover = widget.onRecover;
    if (!mounted ||
        _isAuthenticating ||
        _isRecoveryDialogOpen ||
        onRecover == null) {
      return;
    }
    setState(() => _isRecoveryDialogOpen = true);
    try {
      final password = await showDialog<String>(
        context: context,
        builder: (_) => const _PocketBaseRecoveryDialog(),
      );
      if (!mounted || password == null || password.isEmpty) return;

      setState(() {
        _isAuthenticating = true;
        _errorMessage = null;
      });
      if (await onRecover(password)) {
        if (!mounted) return;
        _unlocked = true;
        widget.onUnlocked();
      } else if (mounted) {
        setState(() {
          _errorMessage =
              'Anmeldung nicht möglich. Prüfen Sie Passwort und Verbindung. '
              'Die App bleibt gesperrt.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Anmeldung nicht möglich. Prüfen Sie die Verbindung. '
              'Die App bleibt gesperrt.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAuthenticating = false;
          _isRecoveryDialogOpen = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final useBiometrics =
        _isBiometricAvailable && AppLockService().isBiometricsEnabled;

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.lock_rounded,
                    size: 80,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'App gesperrt',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Das Betriebssystem entscheidet, welche Geräte-'
                    'Anmeldemethode verfügbar ist, z. B. Biometrie oder '
                    'Geräte-PIN. Biometrie lässt sich dabei nicht abschalten.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 48),

                  // Fehlermeldung
                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber,
                            color: colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Authentifizierungs-Button
                  if (_isAuthenticating)
                    const CircularProgressIndicator()
                  else
                    FilledButton.icon(
                      onPressed: _authenticate,
                      icon: Icon(
                        useBiometrics
                            ? Icons.fingerprint
                            : Icons.lock_open_rounded,
                      ),
                      label:
                          const Text('Mit Geräteauthentifizierung entsperren'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 16,
                        ),
                      ),
                    ),
                  if (widget.onRecover != null) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _isAuthenticating || _isRecoveryDialogOpen
                          ? null
                          : _recoverWithPocketBase,
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('Mit PocketBase-Konto entsperren'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PocketBaseRecoveryDialog extends StatefulWidget {
  const _PocketBaseRecoveryDialog();

  @override
  State<_PocketBaseRecoveryDialog> createState() =>
      _PocketBaseRecoveryDialogState();
}

class _PocketBaseRecoveryDialogState extends State<_PocketBaseRecoveryDialog> {
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Mit PocketBase-Konto entsperren'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Dazu ist eine Internetverbindung erforderlich. '
            'Das Passwort wird für das aktuell angemeldete Konto geprüft.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordController,
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (value) => Navigator.of(context).pop(value),
            decoration: const InputDecoration(
              labelText: 'Passwort',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _passwordController.text,
          ),
          child: const Text('Prüfen'),
        ),
      ],
    );
  }
}
