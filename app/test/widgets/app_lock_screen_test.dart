import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lager_app/screens/app_lock_screen.dart';
import 'package:lager_app/services/app_lock_service.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthentication extends LocalAuthentication {
  Future<List<BiometricType>> Function() biometrics = () async => [];
  final List<Future<bool> Function()> results = [];
  final List<bool> biometricOnlyValues = [];
  final List<bool> backgroundValues = [];
  int get calls => biometricOnlyValues.length;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() => biometrics();

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<dynamic> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) {
    biometricOnlyValues.add(biometricOnly);
    backgroundValues.add(persistAcrossBackgrounding);
    return results.removeAt(0)();
  }
}

void main() {
  late _FakeAuthentication auth;
  late int unlocked;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLockService.resetForTesting();
    auth = _FakeAuthentication();
    unlocked = 0;
  });

  tearDown(() => AppLockService.resetForTesting());

  Future<void> showLock(WidgetTester tester, {bool biometrics = false}) async {
    await AppLockService().setBiometricsEnabled(biometrics);
    await tester.pumpWidget(
      MaterialApp(
        home: AppLockScreen(
          authentication: auth,
          onUnlocked: () => unlocked++,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tapUnlock(WidgetTester tester) async {
    await tester.tap(find.text('Mit Geräteauthentifizierung entsperren'));
    await tester.pump();
  }

  testWidgets('nur erfolgreiche Geräteauthentifizierung entsperrt; Retry',
      (tester) async {
    auth.results.addAll([() async => false, () async => true]);
    await showLock(tester);
    expect(auth.calls, 0);
    expect(find.textContaining('Betriebssystem entscheidet'), findsOneWidget);
    expect(
      find.textContaining('Biometrie lässt sich dabei nicht abschalten'),
      findsOneWidget,
    );

    await tapUnlock(tester);
    expect(unlocked, 0);
    expect(find.textContaining('nicht erfolgreich'), findsOneWidget);
    await tapUnlock(tester);
    expect(unlocked, 1);
    expect(auth.biometricOnlyValues, [false, false]);
    expect(auth.backgroundValues, [true, true]);

    await tapUnlock(tester);
    expect(auth.calls, 2);
    expect(unlocked, 1);
  });

  testWidgets('startet automatisch nur bei eingerichteter Biometrie',
      (tester) async {
    auth.biometrics = () async => [BiometricType.face];
    auth.results.add(() async => false);
    await showLock(tester, biometrics: true);
    await tester.pump();
    expect(auth.calls, 1);
    expect(auth.biometricOnlyValues, [false]);
    expect(unlocked, 0);
    expect(find.byIcon(Icons.fingerprint), findsOneWidget);
  });

  testWidgets(
      'eingerichtete Biometrie startet bei ausgeschalteter Option nicht',
      (tester) async {
    auth.biometrics = () async => [BiometricType.fingerprint];
    auth.results.add(() async => true);
    await showLock(tester);
    await tester.pump();
    expect(auth.calls, 0);
    await tapUnlock(tester);
    expect(unlocked, 1);
    expect(auth.biometricOnlyValues, [false]);
  });

  testWidgets('Geräteunterstützung ohne eingerichtete Biometrie startet nicht',
      (tester) async {
    await showLock(tester, biometrics: true);
    await tester.pump();
    expect(auth.calls, 0);
    expect(find.byIcon(Icons.fingerprint), findsNothing);
    auth.results.add(() async => true);
    await tapUnlock(tester);
    expect(unlocked, 1);
  });

  testWidgets('Fehler bei Biometrieprüfung verhindert manuellen Versuch nicht',
      (tester) async {
    auth.biometrics = () async => throw StateError('unavailable');
    auth.results.add(() async => true);
    await showLock(tester, biometrics: true);
    expect(auth.calls, 0);
    await tapUnlock(tester);
    expect(unlocked, 1);
  });

  testWidgets('kein paralleler Dialog während ein Versuch läuft',
      (tester) async {
    final pending = Completer<bool>();
    auth.results.add(() => pending.future);
    await showLock(tester);
    final onPressed =
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    await tapUnlock(tester);
    onPressed();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Mit Geräteauthentifizierung entsperren'), findsNothing);
    expect(auth.calls, 1);
    expect(unlocked, 0);
    pending.complete(false);
    await tester.pump();
    expect(find.textContaining('nicht erfolgreich'), findsOneWidget);
  });

  testWidgets('Fallback wird unter Guard gestartet und darf erfolgreich sein',
      (tester) async {
    final fallback = Completer<bool>();
    auth.results.addAll([
      () async => throw const LocalAuthException(
            code: LocalAuthExceptionCode.userRequestedFallback,
          ),
      () => fallback.future,
    ]);
    await showLock(tester);
    final onPressed =
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    await tapUnlock(tester);
    onPressed();
    expect(auth.calls, 2);
    expect(auth.biometricOnlyValues, [false, false]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(unlocked, 0);
    fallback.complete(true);
    await tester.pump();
    expect(unlocked, 1);
  });

  testWidgets('wiederholter Fallback endet und erlaubt manuellen Retry',
      (tester) async {
    Future<bool> fallback() async => throw const LocalAuthException(
          code: LocalAuthExceptionCode.userRequestedFallback,
        );
    auth.results.addAll([fallback, fallback, () async => true]);
    await showLock(tester);
    await tapUnlock(tester);
    expect(auth.calls, 2);
    expect(unlocked, 0);
    expect(find.textContaining('andere Anmeldemethode'), findsOneWidget);
    await tapUnlock(tester);
    expect(unlocked, 1);
  });

  for (final code in [
    LocalAuthExceptionCode.userCanceled,
    LocalAuthExceptionCode.noCredentialsSet,
    LocalAuthExceptionCode.temporaryLockout,
    LocalAuthExceptionCode.biometricLockout,
    LocalAuthExceptionCode.noBiometricsEnrolled,
    LocalAuthExceptionCode.noBiometricHardware,
    LocalAuthExceptionCode.unknownError,
  ]) {
    testWidgets('$code lässt Sperre geschlossen und Retry zu', (tester) async {
      auth.results.addAll([
        () async => throw LocalAuthException(code: code),
        () async => true,
      ]);
      await showLock(tester);
      await tapUnlock(tester);
      expect(unlocked, 0);
      expect(find.byIcon(Icons.warning_amber), findsOneWidget);
      await tapUnlock(tester);
      expect(unlocked, 1);
    });
  }

  testWidgets('unerwarteter Fehler lässt Sperre geschlossen und Retry zu',
      (tester) async {
    auth.results
        .addAll([() async => throw StateError('failure'), () async => true]);
    await showLock(tester);
    await tapUnlock(tester);
    expect(unlocked, 0);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    await tapUnlock(tester);
    expect(unlocked, 1);
  });

  testWidgets('Retry bleibt auf einem kleinen Display erreichbar',
      (tester) async {
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    auth.results.addAll([() async => false, () async => true]);
    await showLock(tester);
    await tester
        .ensureVisible(find.text('Mit Geräteauthentifizierung entsperren'));
    await tapUnlock(tester);
    expect(unlocked, 0);
    await tester
        .ensureVisible(find.text('Mit Geräteauthentifizierung entsperren'));
    await tapUnlock(tester);
    expect(unlocked, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('späte Biometrieprüfung startet nach manuellem Versuch nicht',
      (tester) async {
    final pending = Completer<List<BiometricType>>();
    auth.biometrics = () => pending.future;
    auth.results.add(() async => false);
    await showLock(tester, biometrics: true);
    await tapUnlock(tester);
    pending.complete([BiometricType.fingerprint]);
    await tester.pump();
    await tester.pump();
    expect(auth.calls, 1);
    expect(unlocked, 0);
  });

  testWidgets('spätes Ergebnis nach Dispose entsperrt nicht', (tester) async {
    final pending = Completer<bool>();
    auth.results.add(() => pending.future);
    await showLock(tester);
    await tapUnlock(tester);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    pending.complete(true);
    await tester.pump();
    expect(unlocked, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Fallback nach Dispose startet keinen weiteren Dialog',
      (tester) async {
    final pending = Completer<bool>();
    auth.results.add(() => pending.future);
    await showLock(tester);
    await tapUnlock(tester);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    pending.completeError(
      const LocalAuthException(
        code: LocalAuthExceptionCode.userRequestedFallback,
      ),
    );
    await tester.pump();
    expect(auth.calls, 1);
    expect(unlocked, 0);
    expect(tester.takeException(), isNull);
  });
}
