// lib/services/app_lock_service.dart

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef SharedPreferencesProvider = Future<SharedPreferences> Function();
typedef NowProvider = DateTime Function();

class AppLockService {
  // ── Singleton ─────────────────────────────────────────────────────────────
  static AppLockService? _instance;

  factory AppLockService() {
    _instance ??= AppLockService._internal();
    return _instance!;
  }

  AppLockService._internal({
    SharedPreferencesProvider? prefsProvider,
    NowProvider? nowProvider,
  })  : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _now = nowProvider ?? DateTime.now;

  @visibleForTesting
  factory AppLockService.testable({
    SharedPreferencesProvider? prefsProvider,
    NowProvider? nowProvider,
  }) {
    return AppLockService._internal(
      prefsProvider: prefsProvider,
      nowProvider: nowProvider,
    );
  }

  @visibleForTesting
  static void resetForTesting() {
    _instance = null;
  }

  // ── Konfiguration ─────────────────────────────────────────────────────────
  static const String prefKeyEnabled = 'app_lock_enabled';
  static const String prefKeyTimeout = 'app_lock_timeout_seconds';
  static const String prefKeyBiometrics = 'app_lock_biometrics_enabled';
  static const int defaultTimeoutSeconds = 300; // 5 Minuten

  // ── Abhängigkeiten ────────────────────────────────────────────────────────
  final SharedPreferencesProvider _prefsProvider;
  final NowProvider _now;

  // ── State ─────────────────────────────────────────────────────────────────
  DateTime? _pausedAt;
  bool _enabled = false;
  int _timeoutSeconds = defaultTimeoutSeconds;
  bool _biometricsEnabled = false;
  bool _initialized = false;
  Future<void> _timeoutWrites = Future<void>.value();

  // ── Getter ────────────────────────────────────────────────────────────────
  bool get isEnabled => _enabled;
  int get timeoutSeconds => _timeoutSeconds;
  bool get isBiometricsEnabled => _biometricsEnabled;

  // ── Initialisierung (aus main.dart aufrufen) ──────────────────────────────
  Future<void> init() async {
    if (_initialized) return;
    final prefs = await _prefsProvider();
    _enabled = prefs.getBool(prefKeyEnabled) ?? false;
    _timeoutSeconds = prefs.getInt(prefKeyTimeout) ?? defaultTimeoutSeconds;
    _biometricsEnabled = prefs.getBool(prefKeyBiometrics) ?? false;
    _initialized = true;
  }

  // ── Einstellungen ändern ──────────────────────────────────────────────────
  Future<void> setEnabled(bool value) async {
    final prefs = await _prefsProvider();
    final saved = await prefs.setBool(prefKeyEnabled, value);
    if (!saved) {
      throw StateError('App-Sperre konnte nicht gespeichert werden.');
    }
    _enabled = value;
  }

  Future<void> setTimeoutSeconds(int seconds) {
    final write = _timeoutWrites.then((_) async {
      final prefs = await _prefsProvider();
      final saved = await prefs.setInt(prefKeyTimeout, seconds);
      if (!saved) {
        throw StateError('Sperr-Timeout konnte nicht gespeichert werden.');
      }
      _timeoutSeconds = seconds;
    });
    // Ein Fehler darf die Warteschlange nicht für spätere Änderungen blockieren.
    _timeoutWrites =
        write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  Future<void> setBiometricsEnabled(bool value) async {
    final prefs = await _prefsProvider();
    final saved = await prefs.setBool(prefKeyBiometrics, value);
    if (!saved) {
      throw StateError(
        'Biometrie-Einstellung konnte nicht gespeichert werden.',
      );
    }
    _biometricsEnabled = value;
  }

  // ── Lifecycle-Hooks ───────────────────────────────────────────────────────

  /// Wird aufgerufen wenn die App in den Hintergrund geht.
  void onAppPaused() {
    _pausedAt = _now();
  }

  /// Wird aufgerufen wenn die App wieder in den Vordergrund kommt.
  /// Gibt `true` zurück wenn die App gesperrt werden soll.
  bool onAppResumed() {
    if (!_enabled) return false;
    if (_pausedAt == null) return false;

    final elapsed = _now().difference(_pausedAt!);
    _pausedAt = null;

    return elapsed.inSeconds >= _timeoutSeconds;
  }
}
