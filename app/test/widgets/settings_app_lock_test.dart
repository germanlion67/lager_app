import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lager_app/screens/settings_controller.dart';
import 'package:lager_app/screens/settings_providers.dart';
import 'package:lager_app/screens/settings_screen.dart';
import 'package:lager_app/services/app_lock_service.dart';
import 'package:lager_app/services/pocketbase_service.dart';
// Die Platform-Interface-Abhängigkeit wird transitiv durch local_auth bereitgestellt.
// ignore: depend_on_referenced_packages
import 'package:local_auth_platform_interface/default_method_channel_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../helpers/app_lock_preferences_store.dart';

class _TestLocalAuthPlatform extends DefaultLocalAuthPlatform {
  _TestLocalAuthPlatform(this.getBiometrics);

  final List<String> Function() getBiometrics;

  @override
  Future<List<BiometricType>> getEnrolledBiometrics() async =>
      getBiometrics().map(BiometricType.values.byName).toList();
}

class _SettingsController extends SettingsController {
  _SettingsController({bool enabled = false, bool biometrics = false})
      : super(appLockService: AppLockService.testable()) {
    appLockEnabled = enabled;
    appLockBiometricsEnabled = biometrics;
  }

  @override
  Future<void> init() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/local_auth');
  late List<String> biometrics;
  late List<MethodCall> calls;
  late Future<dynamic> Function(MethodCall) authenticate;
  late LocalAuthPlatform originalAuthPlatform;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PocketBaseService.dispose();
    PackageInfo.setMockInitialValues(
      appName: 'Test',
      packageName: 'test.app',
      version: '1.0',
      buildNumber: '1',
      buildSignature: '',
    );
    biometrics = [];
    originalAuthPlatform = LocalAuthPlatform.instance;
    LocalAuthPlatform.instance = _TestLocalAuthPlatform(() => biometrics);
    calls = [];
    authenticate = (_) async => true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getAvailableBiometrics') return biometrics;
      if (call.method == 'authenticate') return authenticate(call);
      return false;
    });
  });

  tearDown(() {
    LocalAuthPlatform.instance = originalAuthPlatform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    PocketBaseService.dispose();
  });

  Future<void> showSettings(
      WidgetTester tester, _SettingsController controller,) async {
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsControllerProvider.overrideWith((ref) => controller),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String label) => find.widgetWithText(SwitchListTile, label);
  SwitchListTile switchTile(WidgetTester tester, String label) =>
      tester.widget<SwitchListTile>(tile(label));

  Future<void> tapTile(WidgetTester tester, String label) async {
    await tester.ensureVisible(tile(label));
    await tester.pumpAndSettle();
    await tester.tap(tile(label));
    await tester.pump();
  }

  const lock = 'App-Sperre verwenden';
  const biometric = 'Biometrie verwenden';

  testWidgets('Hauptschalter verlangt erfolgreiche Geräteauthentifizierung',
      (tester) async {
    final controller = _SettingsController();
    final result = Completer<bool>();
    authenticate = (_) => result.future;
    await showSettings(tester, controller);
    await tapTile(tester, lock);
    expect(controller.appLockEnabled, isFalse);
    expect(switchTile(tester, lock).onChanged, isNull);
    expect(
        calls
            .where((c) => c.method == 'authenticate')
            .single
            .arguments['biometricOnly'],
          isFalse,);
    result.complete(true);
    await tester.pumpAndSettle();
    expect(controller.appLockEnabled, isTrue);
    expect(
        (await SharedPreferences.getInstance())
            .getBool(AppLockService.prefKeyEnabled),
        isTrue,);
  });

  testWidgets('Abbruch lässt Hauptschalter unverändert und zeigt Hinweis',
      (tester) async {
    final controller = _SettingsController();
    authenticate = (_) async => false;
    await showSettings(tester, controller);
    await tapTile(tester, lock);
    expect(controller.appLockEnabled, isFalse);
    expect(find.textContaining('Die Einstellung wurde nicht geändert.'),
      findsOneWidget,);
    expect(
        (await SharedPreferences.getInstance())
            .getBool(AppLockService.prefKeyEnabled),
      isNull,);
  });

  for (final error in [
    PlatformException(code: 'NotAvailable'),
    MissingPluginException(),
  ]) {
    testWidgets('Pluginfehler $error lässt Hauptschalter unverändert',
        (tester) async {
      final controller = _SettingsController();
      authenticate = (_) async => throw error;
      await showSettings(tester, controller);
      await tapTile(tester, lock);
      expect(controller.appLockEnabled, isFalse);
      expect(find.textContaining('Die Einstellung wurde nicht geändert.'),
          findsOneWidget,);
    });
  }

  testWidgets('Deaktivieren ohne Auth und ohne ungeschütztes Rückgängig',
      (tester) async {
    final controller = _SettingsController(enabled: true);
    await showSettings(tester, controller);
    await tapTile(tester, lock);
    expect(controller.appLockEnabled, isFalse);
    expect(calls.where((c) => c.method == 'authenticate'), isEmpty);
    expect(find.text('Rückgängig'), findsNothing);
    authenticate = (_) async => false;
    await tapTile(tester, lock);
    expect(controller.appLockEnabled, isFalse);
    expect(calls.where((c) => c.method == 'authenticate'), hasLength(1));
  });

  for (final type in ['weak', 'strong']) {
    testWidgets('$type erlaubt Biometrie erst nach biometrischer Probe',
        (tester) async {
      biometrics = [type];
      final controller = _SettingsController(enabled: true);
      final result = Completer<bool>();
      authenticate = (_) => result.future;
      await showSettings(tester, controller);
      await tapTile(tester, biometric);
      expect(controller.appLockBiometricsEnabled, isFalse);
      expect(switchTile(tester, lock).onChanged, isNull);
      expect(switchTile(tester, biometric).onChanged, isNull);
      expect(
          calls
              .where((c) => c.method == 'authenticate')
              .single
              .arguments['biometricOnly'],
              isTrue,);
      result.complete(true);
      await tester.pumpAndSettle();
      expect(controller.appLockBiometricsEnabled, isTrue);
      expect(
          (await SharedPreferences.getInstance())
              .getBool(AppLockService.prefKeyBiometrics),
            isTrue,);
    });
  }

  testWidgets('Biometrische Probe abgebrochen: Zustand unverändert',
      (tester) async {
    biometrics = ['weak'];
    authenticate = (_) async => false;
    final controller = _SettingsController(enabled: true);
    await showSettings(tester, controller);
    await tapTile(tester, biometric);
    expect(controller.appLockBiometricsEnabled, isFalse);
    expect(find.textContaining('Die Einstellung wurde nicht geändert.'),
      findsOneWidget,);
  });

  testWidgets(
      'Fehlende Biometrie verhindert Aktivierung, aber nicht Abschalten',
      (tester) async {
    final controller = _SettingsController(enabled: true, biometrics: true);
    await showSettings(tester, controller);
    expect(switchTile(tester, biometric).onChanged, isNotNull);
    await tapTile(tester, biometric);
    expect(controller.appLockBiometricsEnabled, isFalse);
    expect(switchTile(tester, biometric).onChanged, isNull);
    expect(calls.where((c) => c.method == 'authenticate'), isEmpty);
  });

  testWidgets('Rückkehr aus Systemeinstellungen aktualisiert Biometrie',
      (tester) async {
    final controller = _SettingsController(enabled: true);
    await showSettings(tester, controller);
    expect(switchTile(tester, biometric).onChanged, isNull);
    biometrics = ['strong'];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(switchTile(tester, biometric).onChanged, isNotNull);
  });

  testWidgets('Kein Speichern nach Verlassen während Authentifizierung',
      (tester) async {
    final controller = _SettingsController();
    final result = Completer<bool>();
    authenticate = (_) => result.future;
    await showSettings(tester, controller);
    await tapTile(tester, lock);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    result.complete(true);
    await tester.pumpAndSettle();
    expect(
        (await SharedPreferences.getInstance())
            .getBool(AppLockService.prefKeyEnabled),
      isNull,);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Plattformfehler beim Speichern wird nicht als Authfehler angezeigt',
      (tester) async {
    final store = AppLockPreferencesStore();
    SharedPreferencesStorePlatform.instance = store;
    store.onWrite = (_, __) async => throw PlatformException(code: 'write');
    final controller = _SettingsController();
    await showSettings(tester, controller);
    await tapTile(tester, lock);
    await tester.pumpAndSettle();
    expect(controller.appLockEnabled, isFalse);
    expect(find.textContaining('App-Sperre konnte nicht gespeichert werden'),
      findsOneWidget,);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Timeout-Fehler nach Verlassen bleibt behandelt', (tester) async {
    final store = AppLockPreferencesStore();
    SharedPreferencesStorePlatform.instance = store;
    final write = Completer<bool>();
    final started = Completer<void>();
    store.onWrite = (_, __) {
      started.complete();
      return write.future;
    };
    await showSettings(tester, _SettingsController(enabled: true));
    final choice = find.widgetWithText(ChoiceChip, '1 Min');
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pump();
    expect(started.isCompleted, isTrue);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    write.complete(false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Timeout-Chips und Slider behandeln fehlgeschlagene Schreibaufrufe',
      (tester) async {
    final store = AppLockPreferencesStore();
    SharedPreferencesStorePlatform.instance = store;
    final controller = _SettingsController(enabled: true);
    await showSettings(tester, controller);

    Future<void> tapChoice(String label) async {
      final choice = find.widgetWithText(ChoiceChip, label);
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
    }

    store.onWrite = (_, __) async => false;
    await tapChoice('1 Min');
    expect(controller.appLockTimeoutMinutes, 5);
    expect(find.textContaining('Sperr-Timeout konnte nicht gespeichert werden'),
      findsOneWidget,);
    expect(tester.takeException(), isNull);

    await tapChoice('Benutzerdefiniert');
    expect(controller.appLockTimeoutMinutes, 5);
    expect(tester.takeException(), isNull);

    store.onWrite = null;
    await tapChoice('Benutzerdefiniert');
    expect(controller.appLockTimeoutMinutes, 10);
    store.onWrite = (_, __) async => throw StateError('Backendfehler');
    final slider = find.byType(Slider).last;
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.drag(slider, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(controller.appLockTimeoutMinutes, 10);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Sperr-Timeout konnte nicht gespeichert werden'),
      findsOneWidget,);
  });
}
