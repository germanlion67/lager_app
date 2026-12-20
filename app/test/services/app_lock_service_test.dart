// test/services/app_lock_service_test.dart

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:lager_app/services/app_lock_service.dart';

import '../helpers/app_lock_preferences_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppLockService', () {
    tearDown(() {
      AppLockService.resetForTesting();
      SharedPreferences.setMockInitialValues({});
    });

    group('init()', () {
      test('lädt Defaultwerte wenn keine Preferences gesetzt sind', () async {
        SharedPreferences.setMockInitialValues({});

        final service = AppLockService.testable();

        await service.init();

        expect(service.isEnabled, isFalse);
        expect(
          service.timeoutSeconds,
          AppLockService.defaultTimeoutSeconds,
        );
        expect(service.isBiometricsEnabled, isFalse);
      });

      test('lädt persistierte Werte korrekt', () async {
        SharedPreferences.setMockInitialValues({
          AppLockService.prefKeyEnabled: true,
          AppLockService.prefKeyTimeout: 120,
          AppLockService.prefKeyBiometrics: false,
        });

        final service = AppLockService.testable();

        await service.init();

        expect(service.isEnabled, isTrue);
        expect(service.timeoutSeconds, 120);
        expect(service.isBiometricsEnabled, isFalse);
      });

      test('ist idempotent und lädt nur einmal', () async {
        SharedPreferences.setMockInitialValues({
          AppLockService.prefKeyEnabled: true,
          AppLockService.prefKeyTimeout: 180,
          AppLockService.prefKeyBiometrics: false,
        });

        final service = AppLockService.testable();

        await service.init();

        expect(service.isEnabled, isTrue);
        expect(service.timeoutSeconds, 180);
        expect(service.isBiometricsEnabled, isFalse);

        SharedPreferences.setMockInitialValues({
          AppLockService.prefKeyEnabled: false,
          AppLockService.prefKeyTimeout: 999,
          AppLockService.prefKeyBiometrics: true,
        });

        await service.init();

        expect(service.isEnabled, isTrue);
        expect(service.timeoutSeconds, 180);
        expect(service.isBiometricsEnabled, isFalse);
      });
    });

    group('Persistenz', () {
      for (final throws in [false, true]) {
        test('fehlgeschlagener Schreibaufruf ($throws) bewahrt Servicezustand',
            () async {
          SharedPreferences.setMockInitialValues({});
          final store = AppLockPreferencesStore();
          SharedPreferencesStorePlatform.instance = store;
          final service = AppLockService.testable();
          await service.init();
          store.onWrite = (_, __) async {
            if (throws) throw StateError('Backendfehler');
            return false;
          };

          await expectLater(service.setEnabled(true), throwsStateError);
          await expectLater(
              service.setBiometricsEnabled(true), throwsStateError,);
          await expectLater(service.setTimeoutSeconds(60), throwsStateError);
          expect(service.isEnabled, isFalse);
          expect(service.isBiometricsEnabled, isFalse);
          expect(service.timeoutSeconds, 300);
          expect(await store.getAll(), isEmpty);
        });
      }

      test('Timeout-Schreibvorgänge warten auch nach Fehler aufeinander',
          () async {
        SharedPreferences.setMockInitialValues({});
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
        final first = service.setTimeoutSeconds(60);
        final failure = expectLater(first, throwsStateError);
        await started.future;
        final second = service.setTimeoutSeconds(900);
        await Future<void>.delayed(Duration.zero);
        expect(store.writes, [60]);
        firstWrite.complete(false);
        await failure;
        await second;
        expect(store.writes, [60, 900]);
        expect(service.timeoutSeconds, 900);
        expect(
            (await store.getAll())['flutter.${AppLockService.prefKeyTimeout}'],
          900,);
      });

      test('setEnabled(true) aktualisiert State und speichert Wert', () async {
        SharedPreferences.setMockInitialValues({});

        final service = AppLockService.testable();

        await service.setEnabled(true);

        expect(service.isEnabled, isTrue);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(AppLockService.prefKeyEnabled), isTrue);
      });

      test('setEnabled(false) aktualisiert State und speichert Wert', () async {
        SharedPreferences.setMockInitialValues({
          AppLockService.prefKeyEnabled: true,
        });

        final service = AppLockService.testable();

        await service.setEnabled(false);

        expect(service.isEnabled, isFalse);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(AppLockService.prefKeyEnabled), isFalse);
      });

      test(
        'setTimeoutSeconds() aktualisiert State und speichert Wert',
        () async {
          SharedPreferences.setMockInitialValues({});

          final service = AppLockService.testable();

          await service.setTimeoutSeconds(42);

          expect(service.timeoutSeconds, 42);

          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getInt(AppLockService.prefKeyTimeout), 42);
        },
      );

      test('fehlgeschlagene Speicherung ändert den Servicezustand nicht',
          () async {
        var failWrites = false;
        final service = AppLockService.testable(
          prefsProvider: () async {
            if (failWrites) throw StateError('simulierter Speicherfehler');
            return SharedPreferences.getInstance();
          },
        );
        await service.init();
        failWrites = true;

        await expectLater(service.setEnabled(true), throwsStateError);

        expect(service.isEnabled, isFalse);
      });

      test('fehlgeschlagene Timeout-Speicherung behält Timeout unverändert',
          () async {
        var failWrites = false;
        final service = AppLockService.testable(
          prefsProvider: () async {
            if (failWrites) throw StateError('simulierter Speicherfehler');
            return SharedPreferences.getInstance();
          },
        );
        await service.init();
        final previousTimeout = service.timeoutSeconds;
        failWrites = true;

        await expectLater(service.setTimeoutSeconds(60), throwsStateError);

        expect(service.timeoutSeconds, previousTimeout);
      });

      test(
        'setTimeoutSeconds(0) unterstützt sofortiges Sperren',
        () async {
          SharedPreferences.setMockInitialValues({});

          final service = AppLockService.testable();

          await service.setEnabled(true);
          await service.setTimeoutSeconds(0);
          service.onAppPaused();

          expect(service.timeoutSeconds, 0);
          expect(service.onAppResumed(), isTrue);

          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getInt(AppLockService.prefKeyTimeout), 0);
        },
      );

      test(
        'setBiometricsEnabled() aktualisiert State und speichert Wert',
        () async {
          SharedPreferences.setMockInitialValues({});

          final service = AppLockService.testable();

          await service.setBiometricsEnabled(false);

          expect(service.isBiometricsEnabled, isFalse);

          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getBool(AppLockService.prefKeyBiometrics), isFalse);
        },
      );
    });

    group('Lifecycle / Timeout', () {
      test('onAppResumed gibt false zurück wenn App-Lock deaktiviert ist',
          () async {
        DateTime current = DateTime(2026, 4, 23, 12, 0, 0);

        final service = AppLockService.testable(
          nowProvider: () => current,
        );

        service.onAppPaused();
        current = current.add(const Duration(minutes: 10));

        final shouldLock = service.onAppResumed();

        expect(shouldLock, isFalse);
      });

      test('onAppResumed gibt false zurück wenn nie pausiert wurde', () async {
        final service = AppLockService.testable();

        await service.setEnabled(true);

        final shouldLock = service.onAppResumed();

        expect(shouldLock, isFalse);
      });

      test(
          'onAppResumed gibt false zurück wenn Timeout noch nicht erreicht ist',
          () async {
        DateTime current = DateTime(2026, 4, 23, 12, 0, 0);

        final service = AppLockService.testable(
          nowProvider: () => current,
        );

        await service.setEnabled(true);
        await service.setTimeoutSeconds(300);

        service.onAppPaused();
        current = current.add(const Duration(seconds: 299));

        final shouldLock = service.onAppResumed();

        expect(shouldLock, isFalse);
      });

      test('onAppResumed gibt true zurück wenn Timeout exakt erreicht ist',
          () async {
        DateTime current = DateTime(2026, 4, 23, 12, 0, 0);

        final service = AppLockService.testable(
          nowProvider: () => current,
        );

        await service.setEnabled(true);
        await service.setTimeoutSeconds(300);

        service.onAppPaused();
        current = current.add(const Duration(seconds: 300));

        final shouldLock = service.onAppResumed();

        expect(shouldLock, isTrue);
      });

      test('onAppResumed gibt true zurück wenn Timeout überschritten ist',
          () async {
        DateTime current = DateTime(2026, 4, 23, 12, 0, 0);

        final service = AppLockService.testable(
          nowProvider: () => current,
        );

        await service.setEnabled(true);
        await service.setTimeoutSeconds(300);

        service.onAppPaused();
        current = current.add(const Duration(minutes: 6));

        final shouldLock = service.onAppResumed();

        expect(shouldLock, isTrue);
      });

      test(
        'onAppResumed konsumiert pausedAt, zweiter Resume liefert false',
        () async {
          DateTime current = DateTime(2026, 4, 23, 12, 0, 0);

          final service = AppLockService.testable(
            nowProvider: () => current,
          );

          await service.setEnabled(true);
          await service.setTimeoutSeconds(60);

          service.onAppPaused();
          current = current.add(const Duration(minutes: 2));

          final firstResume = service.onAppResumed();
          final secondResume = service.onAppResumed();

          expect(firstResume, isTrue);
          expect(secondResume, isFalse);
        },
      );
    });
  });
}
