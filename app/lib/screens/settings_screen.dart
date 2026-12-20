// lib/screens/settings_screen.dart

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../core/responsive.dart';

import '../services/pocketbase_service.dart';
import '../services/app_log_service.dart';

import 'package:package_info_plus/package_info_plus.dart';
import '../widgets/backup_status_widget.dart';

import 'package:local_auth/local_auth.dart';

import 'settings_controller.dart';
import 'settings_providers.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  final VoidCallback? onLogout;
  final void Function(int seconds)? onSyncIntervalChanged;
  // F-012.5: Im embedded-Modus kein Scaffold/AppBar — nur der Body
  final bool embedded; // ← NEU

  const SettingsScreen({
    super.key,
    this.onLogout,
    this.onSyncIntervalChanged,
    this.embedded = false, // ← Default false → kein Breaking Change
  });

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _auth = LocalAuthentication();
  bool? _isBiometricAvailable;
  bool _isChangingAppLock = false;
  bool _refreshBiometricsAfterChange = false;
  int _biometricCheckGeneration = 0;
  SettingsController get _controller => ref.read(settingsControllerProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Hält den autoDispose-Provider bis zum dispose() des Screens am Leben.
    ref.listenManual(settingsControllerProvider, (_, __) {});
    _initController();
    _checkBiometricAvailability();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || kIsWeb) return;
    if (_isChangingAppLock) {
      _refreshBiometricsAfterChange = true;
    } else {
      _checkBiometricAvailability();
    }
  }

  Future<bool> _checkBiometricAvailability() async {
    if (kIsWeb) return false;
    final generation = ++_biometricCheckGeneration;
    var available = false;
    try {
      available = (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (e, st) {
      AppLogService.logger.w(
        'Biometrie-Verfügbarkeit konnte nicht ermittelt werden',
        error: e,
        stackTrace: st,
      );
    }
    if (mounted && generation == _biometricCheckGeneration) {
      setState(() => _isBiometricAvailable = available);
    }
    return available;
  }

  void _showAppLockMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changeAppLockTimeout(int minutes) async {
    try {
      await _controller.setAppLockTimeoutMinutes(minutes);
    } catch (e, st) {
      AppLogService.logger.e(
        'Sperr-Timeout konnte nicht gespeichert werden',
        error: e,
        stackTrace: st,
      );
      _showAppLockMessage(
        'Sperr-Timeout konnte nicht gespeichert werden. Bitte erneut versuchen.',
      );
    }
  }

  Future<void> _changeAppLock(
      {required bool value, required bool biometric,}) async {
    if (_isChangingAppLock) return;
    setState(() => _isChangingAppLock = true);
    try {
      if (value) {
        if (biometric) {
          final available = await _checkBiometricAvailability();
          if (!mounted) return;
          if (!available) {
            _showAppLockMessage(
              'Biometrie ist nicht verfügbar oder nicht eingerichtet. '
              'Die Einstellung wurde nicht geändert.',
            );
            return;
          }
        }

        final authenticated = await _auth.authenticate(
          localizedReason: biometric
              ? 'Bitte bestätigen Sie die Biometrie für die App-Sperre'
              : 'Bitte bestätigen Sie Ihre Identität für die App-Sperre',
          biometricOnly: biometric,
          sensitiveTransaction: false,
          persistAcrossBackgrounding: false,
        );
        if (!mounted) return;
        if (!authenticated) {
          _showAppLockMessage(
            'Authentifizierung abgebrochen oder fehlgeschlagen. '
            'Die Einstellung wurde nicht geändert.',
          );
          return;
        }
      }

      if (!mounted) return;
      try {
        if (biometric) {
          await _controller.setAppLockBiometricsEnabled(value);
        } else {
          await _controller.setAppLockEnabled(value);
        }
      } catch (e, st) {
        AppLogService.logger.e(
          'App-Sperre konnte nicht gespeichert werden',
          error: e,
          stackTrace: st,
        );
        _showAppLockMessage(
          'App-Sperre konnte nicht gespeichert werden. Bitte erneut versuchen.',
        );
        return;
      }
      if (!mounted) return;
      _showAppLockMessage(
        biometric
            ? (value ? 'Biometrie aktiviert' : 'Biometrie deaktiviert')
            : (value ? 'App-Sperre aktiviert' : 'App-Sperre deaktiviert'),
      );
    } on LocalAuthException catch (e, st) {
      AppLogService.logger.w(
        'Authentifizierung fehlgeschlagen',
        error: e,
        stackTrace: st,
      );
      _showAppLockMessage(
        'Authentifizierung nicht möglich oder abgebrochen. '
        'Die Einstellung wurde nicht geändert. Bitte Gerätesperre bzw. '
        'Biometrie in den Systemeinstellungen prüfen.',
      );
    } on PlatformException catch (e, st) {
      AppLogService.logger.w(
        'Authentifizierung nicht verfügbar',
        error: e,
        stackTrace: st,
      );
      _showAppLockMessage(
        'Authentifizierung nicht verfügbar. Die Einstellung wurde nicht geändert.',
      );
    } on MissingPluginException catch (e, st) {
      AppLogService.logger.w(
        'Authentifizierungs-Plugin nicht verfügbar',
        error: e,
        stackTrace: st,
      );
      _showAppLockMessage(
        'Authentifizierung auf dieser Plattform nicht verfügbar. '
        'Die Einstellung wurde nicht geändert.',
      );
    } catch (e, st) {
      AppLogService.logger.e(
        'App-Sperre konnte nicht geändert werden',
        error: e,
        stackTrace: st,
      );
      _showAppLockMessage(
        'App-Sperre konnte nicht geändert oder gespeichert werden. '
        'Bitte Einstellung prüfen.',
      );
    } finally {
      if (mounted) {
        setState(() => _isChangingAppLock = false);
        if (_refreshBiometricsAfterChange) {
          _refreshBiometricsAfterChange = false;
          await _checkBiometricAvailability();
        }
      }
    }
  }

  Future<void> _initController() async {
    try {
      _controller.onSyncIntervalChanged = widget.onSyncIntervalChanged;
      await _controller.init();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Einstellungen konnten nicht geladen werden: $e'),
        ),
      );
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // Dialoge & Aktionen
  // ══════════════════════════════════════════════════════════════════════

  Future<bool> _showUnsavedChangesDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ungespeicherte Änderungen'),
        content: const Text(
          'Du hast Änderungen an der PocketBase-URL oder '
          'Artikelnummer vorgenommen, die noch nicht gespeichert '
          'wurden.\n\nMöchtest du die Änderungen verwerfen?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Zurück zum Bearbeiten'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verwerfen'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showConnectionSnackBar(bool ok) {
    final colorScheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '✅ Verbindung zu PocketBase erfolgreich!'
              : '❌ PocketBase nicht erreichbar',
        ),
        backgroundColor: ok ? colorScheme.tertiary : colorScheme.error,
      ),
    );
  }

  Future<void> _testPocketBaseConnection() async {
    final ok = await _controller.testPocketBaseConnection();
    if (!mounted) return;
    _showConnectionSnackBar(ok);
  }

  Future<void> _resetPocketBaseUrl() async {
    final currentDefault = PocketBaseService.defaultUrl;
    final hasDefault = currentDefault.isNotEmpty &&
        !currentDefault.contains('your-production-server.com') &&
        !currentDefault.contains('192.168.178.XX');

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('URL zurücksetzen?'),
        content: Text(
          hasDefault
              ? 'Die PocketBase-URL wird auf den Standard zurückgesetzt:\n\n'
                  '$currentDefault'
              : 'Die gespeicherte URL wird gelöscht.\n\n'
                  'Es ist kein Build-Default konfiguriert. '
                  'Du musst danach eine neue URL eingeben.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Zurücksetzen'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirm == true) {
      final ok = await _controller.resetPocketBaseUrl();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fehler beim Zurücksetzen der URL')),
        );
      }
    }
  }

  Future<void> _deleteDatabase() async {
    if (kIsWeb) return;
    final colorScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Datenbank löschen'),
        content: const Text(
          'Möchten Sie die komplette lokale Datenbank löschen? '
          'Alle lokal gespeicherten Artikel gehen verloren!\n\n'
          'Daten in PocketBase bleiben erhalten und können neu '
          'synchronisiert werden.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
            ),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirm == true) {
      final ok = await _controller.deleteDatabase();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Lokale Datenbank gelöscht – '
                    'Sie können jetzt eine neue Start-Artikelnummer festlegen'
                : 'Fehler beim Löschen der Datenbank',
          ),
        ),
      );
    }
  }

  Future<void> _saveSettings() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final result = await _controller.saveSettings();
    if (!mounted) return;

    final colorScheme = Theme.of(context).colorScheme;

    switch (result) {
      case SaveSettingsResult.success:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Einstellungen gespeichert')),
        );
      case SaveSettingsResult.pocketBaseUrlRejected:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              '⚠️ PocketBase URL konnte nicht gesetzt werden – '
              'Server nicht erreichbar oder URL ungültig. '
              'Bestehende URL bleibt aktiv.',
            ),
            backgroundColor: colorScheme.secondary,
          ),
        );
      case SaveSettingsResult.error:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fehler beim Speichern')),
        );
    }
  }

  Future<void> _handleLogout() async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Abmelden'),
        content: const Text(
          'Möchtest du dich wirklich abmelden?\n\n'
          'Du musst dich beim nächsten Start erneut anmelden.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Abmelden'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirm == true) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onLogout?.call();
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // App-Info kopieren
  // ══════════════════════════════════════════════════════════════════════

  Future<void> _copyAppInfo() async {
    final pbService = PocketBaseService();
    String version;
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {
      version = 'Unbekannt';
    }

    final buffer = StringBuffer()
      ..writeln('Lager_app — App-Information')
      ..writeln('──────────────────────────')
      ..writeln('Version:        $version')
      ..writeln('DB-Version:     ${AppConfig.dbVersion}')
      ..writeln('Plattform:      ${kIsWeb ? "Web" : "Mobile/Desktop"}')
      ..writeln(
        'Datenbank:      ${kIsWeb ? "PocketBase (direkt)" : "SQLite (lokal) + PocketBase Sync"}',
      )
      ..writeln('PocketBase URL: ${pbService.url}')
      ..writeln(
        'Auth-Status:    ${pbService.isAuthenticated ? "Angemeldet (${pbService.currentUserEmail ?? "–"})" : "Nicht angemeldet"}',
      );

    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('📋 App-Informationen in die Zwischenablage kopiert'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════
  // Build
  // ══════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(settingsControllerProvider);
        // F-012.5: Im embedded-Modus keinen Scaffold rendern —
        // NavigationRail und Panel-Header kommen vom Wrapper.
        if (widget.embedded) {
          return PopScope(
            canPop: !_controller.hasUnsavedChanges,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop) return;
              final navigator = Navigator.of(context);
              final shouldLeave = await _showUnsavedChangesDialog();
              if (shouldLeave && mounted) navigator.pop();
            },
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppConfig.spacingLarge),
              child: Form(
                key: _formKey,
                child: _buildSettingsBody(context),
              ),
            ),
          );
        }

        // Nicht-embedded: Scaffold mit AppBar (Mobile — unverändert)
        return PopScope(
          canPop: !_controller.hasUnsavedChanges,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final navigator = Navigator.of(context);
            final shouldLeave = await _showUnsavedChangesDialog();
            if (shouldLeave && mounted) navigator.pop();
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Einstellungen'),
              actions: [
                IconButton(
                  onPressed: _saveSettings,
                  icon: Icon(
                    _controller.hasUnsavedChanges
                        ? Icons.save
                        : Icons.save_outlined,
                  ),
                  tooltip: _controller.hasUnsavedChanges
                      ? 'Änderungen speichern'
                      : 'Einstellungen speichern',
                ),
              ],
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppConfig.spacingLarge),
              child: Form(
                key: _formKey,
                child: _buildSettingsBody(context),
              ),
            ),
          ),
        );
      },
    );
  }

  // ── F-011.6: Responsive Settings-Body ─────────────────────────────
  Widget _buildSettingsBody(BuildContext context) {
    final isWide = !Responsive.isMobile(context);

    // Unsaved-Changes-Banner (immer volle Breite)
    final banner = _controller.hasUnsavedChanges
        ? Padding(
            padding: const EdgeInsets.only(bottom: AppConfig.spacingMedium),
            child: _buildStatusContainer(
              icon: Icons.edit_note,
              message: 'Du hast ungespeicherte Änderungen. '
                  'Tippe auf 💾 zum Speichern.',
              type: _StatusType.warning,
            ),
          )
        : const SizedBox.shrink();

    // Cards sammeln — plattformabhängig
    final cards = <Widget>[
      _buildAccountCard(),
      _buildPocketBaseCard(),
      if (!kIsWeb) _buildSyncCard(),
      const BackupStatusWidget(),
      if (!kIsWeb) _buildSecurityCard(),
      if (!kIsWeb) _buildArtikelNummerCard(),
      _buildDeveloperCard(),
    ];

    // Info-Card immer volle Breite (Abschluss)
    final infoCard = _buildInfoCard();

    if (isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          banner,
          _SettingsGrid(children: cards),
          const SizedBox(height: AppConfig.spacingLarge),
          infoCard,
        ],
      );
    }

    // Einspaltiges Layout (Mobile)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        banner,
        for (int i = 0; i < cards.length; i++) ...[
          cards[i],
          if (i < cards.length - 1)
            const SizedBox(height: AppConfig.spacingLarge),
        ],
        const SizedBox(height: AppConfig.spacingLarge),
        infoCard,
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════
  // Cards
  // ══════════════════════════════════════════════════════════════════════

  Widget _buildPocketBaseCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.dns, color: colorScheme.primary),
                const SizedBox(width: AppConfig.spacingSmall),
                Text(
                  'PocketBase Server',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                if (_controller.pbConnectionOk != null)
                  Icon(
                    _controller.pbConnectionOk!
                        ? Icons.check_circle
                        : Icons.error,
                    color: _controller.pbConnectionOk!
                        ? colorScheme.tertiary
                        : colorScheme.error,
                    size: AppConfig.iconSizeMedium,
                  ),
              ],
            ),
            const SizedBox(height: AppConfig.spacingLarge),
            TextFormField(
              controller: _controller.pocketBaseUrlController,
              decoration: InputDecoration(
                labelText: 'PocketBase URL',
                hintText: 'http://192.168.1.100:8080',
                prefixIcon: const Icon(Icons.link),
                border: const OutlineInputBorder(),
                helperText: 'Standard: ${PocketBaseService.defaultUrl}',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.undo),
                  tooltip: 'Auf Standard zurücksetzen',
                  onPressed: _resetPocketBaseUrl,
                ),
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Bitte eine URL eingeben';
                }
                final url = value.trim();
                if (!url.startsWith('http://') && !url.startsWith('https://')) {
                  return 'URL muss mit http:// oder https:// beginnen';
                }
                return null;
              },
            ),
            const SizedBox(height: AppConfig.spacingMedium),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _controller.isCheckingConnection
                    ? null
                    : _testPocketBaseConnection,
                icon: _controller.isCheckingConnection
                    ? const SizedBox(
                        width: AppConfig.iconSizeSmall,
                        height: AppConfig.iconSizeSmall,
                        child: CircularProgressIndicator(
                          strokeWidth: AppConfig.strokeWidthMedium,
                        ),
                      )
                    : const Icon(Icons.wifi_find),
                label: Text(
                  _controller.isCheckingConnection
                      ? 'Prüfe Verbindung...'
                      : 'Verbindung testen',
                ),
              ),
            ),
            if (_controller.pbConnectionOk != null) ...[
              const SizedBox(height: AppConfig.spacingSmall),
              _buildStatusContainer(
                icon: _controller.pbConnectionOk!
                    ? Icons.check_circle
                    : Icons.error,
                message: _controller.pbConnectionOk!
                    ? 'Verbindung erfolgreich! Server ist erreichbar.'
                    : 'Server nicht erreichbar. Bitte URL und Netzwerk prüfen.',
                type: _controller.pbConnectionOk!
                    ? _StatusType.success
                    : _StatusType.error,
              ),
            ],
            if (kIsWeb) ...[
              const SizedBox(height: AppConfig.spacingMedium),
              _buildStatusContainer(
                icon: Icons.info_outline,
                message: 'Im Web-Modus wird die API über den Reverse Proxy '
                    'bereitgestellt. Die Standard-URL (/api) sollte '
                    'normalerweise nicht geändert werden.',
                type: _StatusType.info,
              ),
            ],
            const SizedBox(height: AppConfig.spacingMedium),
            const Divider(),
            const SizedBox(height: AppConfig.spacingXSmall),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                Icons.access_time_outlined,
                color: colorScheme.onSurfaceVariant,
              ),
              title: const Text('Letzten Sync-Zeitstempel anzeigen'),
              subtitle: const Text(
                'Zeigt den Zeitpunkt der letzten Synchronisierung '
                'in der Titelzeile der Artikelliste an.',
              ),
              value: _controller.showLastSync,
              onChanged: (value) async {
                final ok = await _controller.setShowLastSync(value);
                if (!mounted || ok) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Einstellung konnte nicht gespeichert werden',
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSyncCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.sync, color: colorScheme.primary),
                const SizedBox(width: AppConfig.spacingSmall),
                Text(
                  'Synchronisierung',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppConfig.spacingMedium),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.timer_outlined,
                color: colorScheme.onSurfaceVariant,
              ),
              title: const Text('Automatisches Sync-Intervall'),
              subtitle: Text(
                _controller.syncIntervalSeconds == 0
                    ? 'Synchronisierung nur bei manuellem Auslösen'
                    : 'Daten werden automatisch im Hintergrund abgeglichen',
              ),
              trailing: DropdownButton<int>(
                value: _controller.syncIntervalSeconds,
                underline: const SizedBox.shrink(),
                items: SettingsController.allowedSyncIntervals.map((seconds) {
                  return DropdownMenuItem<int>(
                    value: seconds,
                    child: Text(
                      SettingsController.formatInterval(seconds),
                      style: textTheme.bodyMedium,
                    ),
                  );
                }).toList(),
                onChanged: (value) async {
                  if (value == null) return;
                  await _controller.setSyncInterval(value);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '🔄 Sync-Intervall: '
                        '${SettingsController.formatInterval(value)}',
                      ),
                      duration: const Duration(seconds: 3),
                    ),
                  );
                },
              ),
            ),
            if (_controller.syncIntervalSeconds == 0) ...[
              const SizedBox(height: AppConfig.spacingSmall),
              _buildStatusContainer(
                icon: Icons.info_outline,
                message: 'Bei „Nur manuell" werden Änderungen erst '
                    'synchronisiert, wenn du in der Artikelliste '
                    'nach unten ziehst (Pull-to-Refresh).',
                type: _StatusType.info,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAccountCard() {
    final pbService = PocketBaseService();
    final isLoggedIn = pbService.isAuthenticated;
    final userEmail = pbService.currentUserEmail;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isLoggedIn ? Icons.person : Icons.person_off,
                  color: isLoggedIn
                      ? colorScheme.tertiary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppConfig.spacingSmall),
                Text(
                  'Benutzerkonto',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                if (isLoggedIn)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConfig.spacingSmall,
                      vertical: AppConfig.spacingXSmall,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.tertiaryContainer,
                      borderRadius: BorderRadius.circular(
                        AppConfig.cardBorderRadiusLarge,
                      ),
                      border: Border.all(
                        color: colorScheme.tertiary
                            .withValues(alpha: AppConfig.opacityMedium),
                      ),
                    ),
                    child: Text(
                      'Angemeldet',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onTertiaryContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppConfig.spacingLarge),
            if (isLoggedIn && userEmail != null) ...[
              Container(
                padding: const EdgeInsets.all(AppConfig.spacingMedium),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(
                    AppConfig.borderRadiusMedium,
                  ),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: AppConfig.avatarRadiusSmall,
                      backgroundColor: colorScheme.primaryContainer,
                      child: Text(
                        userEmail.isNotEmpty ? userEmail[0].toUpperCase() : '?',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppConfig.spacingMedium),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Angemeldet als',
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppConfig.spacingXSmall),
                          Text(
                            userEmail,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppConfig.spacingMedium),
            ] else ...[
              _buildStatusContainer(
                icon: Icons.warning_amber,
                message: 'Nicht angemeldet. Einige Funktionen sind '
                    'möglicherweise eingeschränkt.',
                type: _StatusType.warning,
              ),
              const SizedBox(height: AppConfig.spacingMedium),
            ],
            if (isLoggedIn && widget.onLogout != null)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _handleLogout,
                  icon: Icon(Icons.logout, color: colorScheme.error),
                  label: const Text('Abmelden'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colorScheme.error,
                    side: BorderSide(color: colorScheme.error),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSecurityCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.security, color: colorScheme.primary),
                const SizedBox(width: AppConfig.spacingSmall),
                Text(
                  'Sicherheit',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppConfig.spacingMedium),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('App-Sperre verwenden'),
              subtitle: const Text(
                'Beim Zurückkehren nach der gewählten Zeit sperren',
              ),
              secondary: Icon(
                Icons.lock_outline,
                color: colorScheme.onSurfaceVariant,
              ),
              value: _controller.appLockEnabled,
              onChanged: _isChangingAppLock
                  ? null
                  : (value) => _changeAppLock(value: value, biometric: false),
            ),
            if (_controller.appLockEnabled) ...[
              const SizedBox(height: AppConfig.spacingSmall),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Biometrie verwenden'),
                subtitle: Text(
                  switch (_isBiometricAvailable) {
                    false =>
                      'Auf diesem Gerät nicht verfügbar oder nicht eingerichtet',
                    true =>
                      'Biometrie automatisch anbieten; Geräteauthentifizierung kann ebenfalls Biometrie verwenden',
                    null => 'Verfügbarkeit wird geprüft',
                  },
                ),
                secondary: Icon(
                  Icons.fingerprint,
                  color: _isBiometricAvailable == false
                      ? colorScheme.onSurfaceVariant.withValues(alpha: 0.55)
                      : colorScheme.onSurfaceVariant,
                ),
                value: _controller.appLockBiometricsEnabled,
                onChanged: _isChangingAppLock ||
                        (!_controller.appLockBiometricsEnabled &&
                            _isBiometricAvailable != true)
                    ? null
                    : (value) => _changeAppLock(value: value, biometric: true),
              ),
              const SizedBox(height: AppConfig.spacingMedium),
              Text(
                'Bei Rückkehr sperren',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppConfig.spacingSmall),
              Wrap(
                spacing: AppConfig.spacingSmall,
                runSpacing: AppConfig.spacingSmall,
                children: [
                  for (final option in const [
                    (0, 'Sofort'),
                    (1, '1 Min'),
                    (5, '5 Min'),
                    (15, '15 Min'),
                    (30, '30 Min'),
                  ])
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: _controller.appLockTimeoutMinutes == option.$1,
                      onSelected: (selected) {
                        if (!selected) return;
                        unawaited(_changeAppLockTimeout(option.$1));
                      },
                    ),
                  ChoiceChip(
                    label: const Text('Benutzerdefiniert'),
                    selected: !const {0, 1, 5, 15, 30}.contains(
                      _controller.appLockTimeoutMinutes,
                    ),
                    onSelected: (selected) {
                      if (!selected) return;
                      if (const {0, 1, 5, 15, 30}.contains(
                        _controller.appLockTimeoutMinutes,
                      )) {
                        unawaited(_changeAppLockTimeout(10));
                      }
                    },
                  ),
                ],
              ),
              if (!const {0, 1, 5, 15, 30}.contains(
                _controller.appLockTimeoutMinutes,
              )) ...[
                const SizedBox(height: AppConfig.spacingSmall),
                Slider(
                  value: _controller.appLockTimeoutMinutes.toDouble(),
                  min: 1,
                  max: 30,
                  divisions: 29,
                  label: '${_controller.appLockTimeoutMinutes} min',
                  onChanged: (value) {
                    _controller.setAppLockTimeoutPreview(value.round());
                  },
                  onChangeEnd: (value) {
                    unawaited(_changeAppLockTimeout(value.round()));
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDeveloperCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    const levels = <String, String>{
      'trace': '🔍 Trace',
      'debug': '🐛 Debug',
      'info': 'ℹ️ Info',
      'warning': '⚠️ Warning',
      'error': '❌ Error',
      'fatal': '💀 Fatal',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.developer_mode, color: colorScheme.primary),
                const SizedBox(width: AppConfig.spacingSmall),
                Text(
                  'Entwickler',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppConfig.spacingMedium),
            FutureBuilder<String>(
              future: SharedPreferences.getInstance().then(
                (p) =>
                    p.getString(AppConfig.logViewerDefaultLevelPrefsKey) ??
                    AppConfig.logViewerDefaultLevelFallback,
              ),
              builder: (context, snapshot) {
                final currentValue =
                    snapshot.data ?? AppConfig.logViewerDefaultLevelFallback;

                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.filter_list,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  title: const Text('Log-Viewer Standard-Level'),
                  subtitle: const Text(
                    'Mindest-Level beim Öffnen des Entwickler-Logs',
                  ),
                  trailing: DropdownButton<String>(
                    value: levels.containsKey(currentValue)
                        ? currentValue
                        : AppConfig.logViewerDefaultLevelFallback,
                    underline: const SizedBox.shrink(),
                    items: levels.entries.map((e) {
                      return DropdownMenuItem<String>(
                        value: e.key,
                        child: Text(
                          e.value,
                          style: textTheme.bodyMedium,
                        ),
                      );
                    }).toList(),
                    onChanged: (value) async {
                      if (value == null) return;
                      final messenger = ScaffoldMessenger.of(context);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString(
                        AppConfig.logViewerDefaultLevelPrefsKey,
                        value,
                      );
                      if (!mounted) return;
                      setState(() {});
                      messenger.clearSnackBars();
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Log-Level auf ${levels[value]} gesetzt',
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArtikelNummerCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Artikelnummer-Einstellungen',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: AppConfig.spacingLarge),
            TextFormField(
              controller: _controller.artikelNummerController,
              enabled: _controller.isDatabaseEmpty,
              decoration: InputDecoration(
                labelText: 'Start-Artikelnummer',
                hintText: 'z.B. 1000',
                prefixIcon: const Icon(Icons.tag),
                helperText: _controller.isDatabaseEmpty
                    ? 'Neue Artikel erhalten eine ID ab dieser Nummer'
                    : 'Kann nur bei leerer Datenbank geändert werden',
                border: const OutlineInputBorder(),
                suffixIcon: _controller.isDatabaseEmpty
                    ? null
                    : Icon(
                        Icons.lock,
                        color: colorScheme.onSurfaceVariant,
                      ),
              ),
              keyboardType: TextInputType.number,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Bitte eine Artikelnummer eingeben';
                }
                final nummer = int.tryParse(value.trim());
                if (nummer == null) return 'Bitte eine gültige Zahl eingeben';
                if (nummer < 1) return 'Mindestens 1';
                if (nummer > 999999) return 'Maximal 999999';
                return null;
              },
            ),
            if (!_controller.isDatabaseEmpty) ...[
              const SizedBox(height: AppConfig.spacingMedium),
              _buildStatusContainer(
                icon: Icons.info_outline,
                message: 'Die Start-Artikelnummer kann nur geändert werden, '
                    'wenn die lokale Datenbank leer ist. '
                    'Daten in PocketBase bleiben erhalten.',
                type: _StatusType.warning,
              ),
              const SizedBox(height: AppConfig.spacingMedium),
              OutlinedButton.icon(
                onPressed: _deleteDatabase,
                icon: Icon(Icons.delete_forever, color: colorScheme.error),
                label: const Text('Lokale Datenbank löschen'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  side: BorderSide(color: colorScheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── App-Info Card (erweitert: DB-Version + Kopieren) ──────────────
  Widget _buildInfoCard() {
    final pbUrl = PocketBaseService().url;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final pbService = PocketBaseService();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppConfig.spacingLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: colorScheme.primary),
                const SizedBox(width: AppConfig.spacingSmall),
                Text(
                  'App-Information',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: _copyAppInfo,
                  icon: const Icon(
                    Icons.copy,
                    size: AppConfig.iconSizeMedium,
                  ),
                  tooltip: 'App-Informationen kopieren',
                ),
              ],
            ),
            const SizedBox(height: AppConfig.spacingMedium),
            FutureBuilder<String>(
              future: _getAppVersion(),
              builder: (context, snapshot) {
                final version = snapshot.data ?? 'Laden...';
                return _infoRow('Version', version);
              },
            ),
            _infoRow('DB-Version', '${AppConfig.dbVersion}'),
            _infoRow('Plattform', kIsWeb ? 'Web' : 'Mobile/Desktop'),
            _infoRow(
              'Datenbank',
              kIsWeb
                  ? 'PocketBase (direkt)'
                  : 'SQLite (lokal) + PocketBase Sync',
            ),
            _infoRow('PocketBase URL', pbUrl),
            _infoRow(
              'Auth-Status',
              pbService.isAuthenticated
                  ? 'Angemeldet (${pbService.currentUserEmail ?? "–"})'
                  : 'Nicht angemeldet',
            ),
          ],
        ),
      ),
    );
  }

  Future<String> _getAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (e, st) {
      AppLogService.logger
          .e('Fehler beim Laden der App-Version', error: e, stackTrace: st);
      return 'Unbekannt';
    }
  }

  Widget _infoRow(String label, String value) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppConfig.spacingXSmall),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: AppConfig.infoLabelWidth,
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusContainer({
    required IconData icon,
    required String message,
    required _StatusType type,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final Color containerColor;
    final Color borderColor;
    final Color contentColor;

    switch (type) {
      case _StatusType.success:
        containerColor = colorScheme.tertiaryContainer;
        borderColor =
            colorScheme.tertiary.withValues(alpha: AppConfig.opacityMedium);
        contentColor = colorScheme.onTertiaryContainer;
      case _StatusType.error:
        containerColor = colorScheme.errorContainer;
        borderColor =
            colorScheme.error.withValues(alpha: AppConfig.opacityMedium);
        contentColor = colorScheme.onErrorContainer;
      case _StatusType.warning:
        containerColor = colorScheme.secondaryContainer;
        borderColor =
            colorScheme.secondary.withValues(alpha: AppConfig.opacityMedium);
        contentColor = colorScheme.onSecondaryContainer;
      case _StatusType.info:
        containerColor = colorScheme.primaryContainer;
        borderColor =
            colorScheme.primary.withValues(alpha: AppConfig.opacityMedium);
        contentColor = colorScheme.onPrimaryContainer;
    }

    return Container(
      padding: const EdgeInsets.all(AppConfig.spacingMedium),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(AppConfig.borderRadiusMedium),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, color: contentColor),
          const SizedBox(width: AppConfig.spacingSmall),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(color: contentColor),
            ),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════
// F-011.6: Zweispaltiges Grid für Settings-Cards
// ══════════════════════════════════════════════════════════════════════════

class _SettingsGrid extends StatelessWidget {
  const _SettingsGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const columns = AppConfig.settingsGridColumnCount;
    const spacing = AppConfig.spacingLarge;

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final rowChildren = <Widget>[];
      for (var col = 0; col < columns; col++) {
        final index = i + col;
        if (index < children.length) {
          rowChildren.add(Expanded(child: children[index]));
        } else {
          rowChildren.add(const Expanded(child: SizedBox.shrink()));
        }
        if (col < columns - 1) {
          rowChildren.add(const SizedBox(width: spacing));
        }
      }
      rows.add(
        Padding(
          padding: EdgeInsets.only(
            bottom: i + columns < children.length ? spacing : 0,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rowChildren,
            ),
          ),
        ),
      );
    }

    return Column(children: rows);
  }
}

enum _StatusType { success, error, warning, info }
