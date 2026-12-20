// test/services/settings_controller_test.dart

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:lager_app/screens/settings_controller.dart';
import 'package:lager_app/screens/settings_state.dart';
import 'package:lager_app/services/app_lock_service.dart';
import 'package:lager_app/services/pocketbase_service.dart';

import '../helpers/app_lock_preferences_store.dart';

class FakePocketBaseService extends PocketBaseService {
  FakePocketBaseService({
    this.initialUrl = '',
    this.updateUrlResult = true,
    this.checkHealthResult = true,
    this.defaultUrlAfterReset = '',
    this.throwOnUpdate = false,
  }) : super.testable() {
    _url = initialUrl;
  }

  final String initialUrl;
  final bool updateUrlResult;
  final bool checkHealthResult;
  final String defaultUrlAfterReset;
  final bool throwOnUpdate;

  String _url = '';
  bool resetCalled = false;
  String? lastUpdateUrl;

  @override
  String get url => _url;

  @override
  Future<bool> updateUrl(String newUrl) async {
    if (throwOnUpdate) {
      throw Exception('updateUrl failed');
    }

    lastUpdateUrl = newUrl;
    if (updateUrlResult) {
      _url = newUrl.trim();
    }
    return updateUrlResult;
  }

  @override
  Future<bool> checkHealth() async {
    return checkHealthResult;
  }

  @override
  Future<void> resetToDefault() async {
    resetCalled = true;
    _url = defaultUrlAfterReset;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PocketBaseService.dispose();
  });

  tearDown(() {
    PocketBaseService.dispose();
  });

  group('SettingsController', () {
    test('Timeout-Änderungen und Vorschau überholen sich nicht', () async {
      final store = AppLockPreferencesStore();
      SharedPreferencesStorePlatform.instance = store;
      final firstWrite = Completer<bool>();
      final started = Completer<void>();
      store.onWrite = (_, value) {
        if (value == 60) {
          started.complete();
          return firstWrite.future;
        }
        return Future.value(true);
      };
      final service = AppLockService.testable();
      final controller = SettingsController(appLockService: service);
      final first = controller.setAppLockTimeoutMinutes(1);
      await started.future;
      controller.setAppLockTimeoutPreview(12);
      firstWrite.complete(true);
      await first;
      expect(controller.appLockTimeoutMinutes, 12);
      await controller.setAppLockTimeoutMinutes(12);
      expect(service.timeoutSeconds, 720);
      expect((await store.getAll())['flutter.${AppLockService.prefKeyTimeout}'],
          720,);
      controller.dispose();
    });

    test('Fehler der letzten Timeout-Änderung stellt letzten Erfolg wieder her',
        () async {
      final store = AppLockPreferencesStore();
      SharedPreferencesStorePlatform.instance = store;
      final firstWrite = Completer<bool>();
      final started = Completer<void>();
      store.onWrite = (_, value) {
        if (value == 60) {
          started.complete();
          return firstWrite.future;
        }
        return Future.value(false);
      };
      final service = AppLockService.testable();
      final controller = SettingsController(appLockService: service);
      final first = controller.setAppLockTimeoutMinutes(1);
      await started.future;
      final second = controller.setAppLockTimeoutMinutes(15);
      final failure = expectLater(second, throwsStateError);
      firstWrite.complete(true);
      await first;
      await failure;
      expect(controller.appLockTimeoutMinutes, 1);
      expect(service.timeoutSeconds, 60);
      expect((await store.getAll())['flutter.${AppLockService.prefKeyTimeout}'],
          60,);
      controller.dispose();
    });

    test('Parallele erfolgreiche Timeout-Änderungen enden beim letzten Wert',
        () async {
      final store = AppLockPreferencesStore();
      SharedPreferencesStorePlatform.instance = store;
      final firstWrite = Completer<bool>();
      final started = Completer<void>();
      store.onWrite = (_, value) {
        if (value == 60) {
          started.complete();
          return firstWrite.future;
        }
        return Future.value(true);
      };
      final service = AppLockService.testable();
      final controller = SettingsController(appLockService: service);
      final first = controller.setAppLockTimeoutMinutes(1);
      await started.future;
      final second = controller.setAppLockTimeoutMinutes(15);
      firstWrite.complete(true);
      await Future.wait([first, second]);
      expect(store.writes, [60, 900]);
      expect(controller.appLockTimeoutMinutes, 15);
      expect(service.timeoutSeconds, 900);
      expect((await store.getAll())['flutter.${AppLockService.prefKeyTimeout}'],
          900,);
      controller.dispose();
    });

    test('Ausstehende App-Lock-Speicherung benachrichtigt nicht nach dispose',
        () async {
      final store = AppLockPreferencesStore();
      SharedPreferencesStorePlatform.instance = store;
      final write = Completer<bool>();
      final started = Completer<void>();
      store.onWrite = (_, __) {
        started.complete();
        return write.future;
      };
      final controller =
          SettingsController(appLockService: AppLockService.testable());
      final pending = controller.setAppLockTimeoutMinutes(1);
      await started.future;
      controller.dispose();
      write.complete(true);
      await pending;
    });

    test('lädt Defaults korrekt inklusive F-007 Default true', () async {
      final controller = SettingsController();

      await controller.init();

      expect(controller.artikelNummerController.text, '1000');
      expect(controller.showLastSync, isTrue);

      controller.dispose();
    });

    test('lädt show_last_sync aus SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({
        showLastSyncPrefsKey: true,
      });

      final controller = SettingsController();
      await controller.init();

      expect(controller.showLastSync, isTrue);

      controller.dispose();
    });

    test('lädt show_last_sync=false aus SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({
        showLastSyncPrefsKey: false,
      });

      final controller = SettingsController();
      await controller.init();

      expect(controller.showLastSync, isFalse);

      controller.dispose();
    });

    test('erkennt URL-Änderung als ungespeicherte Änderung', () async {
      final controller = SettingsController();
      await controller.init();

      expect(controller.hasUnsavedChanges, isFalse);

      controller.pocketBaseUrlController.text = 'https://example.com';

      expect(controller.hasUnsavedChanges, isTrue);

      controller.dispose();
    });

    test('erkennt Artikelnummer-Änderung als ungespeicherte Änderung',
        () async {
      final controller = SettingsController();
      await controller.init();

      expect(controller.hasUnsavedChanges, isFalse);

      controller.artikelNummerController.text = '1234';

      expect(controller.hasUnsavedChanges, isTrue);

      controller.dispose();
    });

    test(
        'saveSettings speichert artikel_start_nummer nicht bei nicht leerer DB',
        () async {
      final controller = SettingsController();
      await controller.init();

      controller.isDatabaseEmpty = false;
      controller.artikelNummerController.text = '1234';

      final result = await controller.saveSettings();
      final prefs = await SharedPreferences.getInstance();

      expect(result, SaveSettingsResult.success);
      expect(prefs.getInt('artikel_start_nummer'), isNull);
      expect(controller.hasUnsavedChanges, isFalse);

      controller.dispose();
    });

    test('setShowLastSync aktualisiert State, Notifier und Preferences',
        () async {
      final controller = SettingsController();
      await controller.init();

      final ok = await controller.setShowLastSync(true);
      final prefs = await SharedPreferences.getInstance();

      expect(ok, isTrue);
      expect(controller.showLastSync, isTrue);
      expect(prefs.getBool(showLastSyncPrefsKey), isTrue);

      controller.dispose();
    });

    test(
        'setzt hasUnsavedChanges zurück, wenn URL auf Initialwert zurückgesetzt wird',
        () async {
      final controller = SettingsController();
      await controller.init();

      expect(controller.hasUnsavedChanges, isFalse);

      final initialUrl = controller.pocketBaseUrlController.text;

      controller.pocketBaseUrlController.text = 'https://example.com';
      expect(controller.hasUnsavedChanges, isTrue);

      controller.pocketBaseUrlController.text = initialUrl;
      expect(controller.hasUnsavedChanges, isFalse);

      controller.dispose();
    });

    test(
        'setShowLastSync aktualisiert State, Notifier und Preferences auch auf false',
        () async {
      SharedPreferences.setMockInitialValues({
        showLastSyncPrefsKey: true,
      });

      final controller = SettingsController();
      await controller.init();

      expect(controller.showLastSync, isTrue);

      final ok = await controller.setShowLastSync(false);
      final prefs = await SharedPreferences.getInstance();

      expect(ok, isTrue);
      expect(controller.showLastSync, isFalse);
      expect(prefs.getBool(showLastSyncPrefsKey), isFalse);

      controller.dispose();
    });

    test(
        'resetPocketBaseUrl setzt URL zurück und entfernt ungespeicherte Änderungen',
        () async {
      final fakeService = FakePocketBaseService(
        initialUrl: 'https://initial.example.com',
        defaultUrlAfterReset: 'https://default.example.com',
      );

      final controller = SettingsController(pocketBaseService: fakeService);
      await controller.init();

      expect(controller.pocketBaseUrlController.text,
          'https://initial.example.com',);
      expect(controller.hasUnsavedChanges, isFalse);

      controller.pocketBaseUrlController.text = 'https://changed.example.com';
      expect(controller.hasUnsavedChanges, isTrue);

      await controller.resetPocketBaseUrl();

      expect(fakeService.resetCalled, isTrue);
      expect(
        controller.pocketBaseUrlController.text,
        'https://default.example.com',
      );
      expect(controller.hasUnsavedChanges, isFalse);
      expect(controller.pbConnectionOk, isNull);

      controller.dispose();
    });

    test('saveSettings setzt URL bei Ablehnung auf Initialwert zurück',
        () async {
      final fakeService = FakePocketBaseService(
        initialUrl: 'https://initial.example.com',
        updateUrlResult: false,
      );

      final controller = SettingsController(pocketBaseService: fakeService);
      await controller.init();

      controller.pocketBaseUrlController.text = 'https://invalid.example.com';

      final result = await controller.saveSettings();

      expect(result, SaveSettingsResult.pocketBaseUrlRejected);
      expect(controller.pocketBaseUrlController.text,
          'https://initial.example.com',);
      expect(controller.pbConnectionOk, isFalse);
      expect(controller.hasUnsavedChanges, isFalse);

      controller.dispose();
    });

    test('saveSettings übernimmt gültige URL und markiert als gespeichert',
        () async {
      final fakeService = FakePocketBaseService(
        initialUrl: 'https://initial.example.com',
        updateUrlResult: true,
      );

      final controller = SettingsController(pocketBaseService: fakeService);
      await controller.init();

      controller.pocketBaseUrlController.text = 'https://new.example.com';

      final result = await controller.saveSettings();

      expect(result, SaveSettingsResult.success);
      expect(fakeService.lastUpdateUrl, 'https://new.example.com');
      expect(
          controller.pocketBaseUrlController.text, 'https://new.example.com',);
      expect(controller.hasUnsavedChanges, isFalse);

      controller.dispose();
    });

    test('saveSettings gibt error zurück, wenn updateUrl eine Exception wirft',
        () async {
      final fakeService = FakePocketBaseService(
        initialUrl: 'https://initial.example.com',
        throwOnUpdate: true,
      );

      final controller = SettingsController(pocketBaseService: fakeService);
      await controller.init();

      controller.pocketBaseUrlController.text = 'https://new.example.com';

      final result = await controller.saveSettings();

      expect(result, SaveSettingsResult.error);
      expect(
          controller.pocketBaseUrlController.text, 'https://new.example.com',);
      expect(controller.hasUnsavedChanges, isTrue);

      controller.dispose();
    });

    test('testPocketBaseConnection setzt pbConnectionOk auf true bei Erfolg',
        () async {
      final fakeService = FakePocketBaseService(
        initialUrl: 'https://initial.example.com',
        checkHealthResult: true,
      );

      final controller = SettingsController(pocketBaseService: fakeService);
      await controller.init();

      final ok = await controller.testPocketBaseConnection();

      expect(ok, isTrue);
      expect(controller.pbConnectionOk, isTrue);

      controller.dispose();
    });

    test('testPocketBaseConnection setzt pbConnectionOk auf false bei Fehler',
        () async {
      final fakeService = FakePocketBaseService(
        initialUrl: 'https://initial.example.com',
        checkHealthResult: false,
      );

      final controller = SettingsController(pocketBaseService: fakeService);
      await controller.init();

      final ok = await controller.testPocketBaseConnection();

      expect(ok, isFalse);
      expect(controller.pbConnectionOk, isFalse);

      controller.dispose();
    });
  });
}
