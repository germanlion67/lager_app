import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lager_app/widgets/app_lock_gate.dart';
import 'package:local_auth/local_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const authChannel = MethodChannel('plugins.flutter.io/local_auth');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(authChannel, (call) async {
      if (call.method == 'getAvailableBiometrics') return <String>[];
      if (call.method == 'authenticate') return true;
      return false;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(authChannel, null);
  });

  testWidgets('Sperre blockiert Eingaben und erhält die offene Route',
      (tester) async {
    var actionInvoked = false;
    await tester.pumpWidget(
      MaterialApp(home: _GateHarness(onAction: () => actionInvoked = true)),
    );

    await tester.tap(find.text('Route öffnen'));
    await tester.pumpAndSettle();
    expect(find.text('Sensible Routendaten'), findsOneWidget);
    final actionCenter = tester.getCenter(find.text('Route-Aktion'));

    await tester.tap(find.text('Jetzt sperren'));
    await tester.pumpAndSettle();

    await tester.tapAt(actionCenter);
    await tester.pumpAndSettle();
    expect(actionInvoked, isFalse);

    await tester.tap(find.text('Mit Geräteauthentifizierung entsperren'));
    await tester.pumpAndSettle();
    expect(find.text('Sensible Routendaten'), findsOneWidget);
    expect(find.text('Route-Aktion'), findsOneWidget);
    expect(find.text('App gesperrt'), findsNothing);
  });

  testWidgets('MaterialApp-Navigator erhält geöffnete Route und Dialog',
      (tester) async {
    var locked = false;
    late StateSetter updateGate;
    var dialogActions = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          updateGate = setState;
          return MaterialApp(
            builder: (context, child) => AppLockGate(
              locked: locked,
              onUnlocked: () => updateGate(() => locked = false),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => Navigator.of(context).pushNamed('/details'),
                  child: const Text('Details öffnen'),
                ),
              ),
            ),
            routes: {
              '/details': (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('Offener privater Dialog'),
                            actions: [
                              TextButton(
                                onPressed: () => dialogActions++,
                                child: const Text('Dialog-Aktion'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('Dialog schließen'),
                              ),
                            ],
                          ),
                        ),
                        child: const Text('Dialog öffnen'),
                      ),
                    ),
                  ),
            },
          );
        },
      ),
    );

    await tester.tap(find.text('Details öffnen'));
    await tester.pumpAndSettle();
    final detailsRoute = ModalRoute.of(tester.element(find.text('Dialog öffnen')));
    expect(detailsRoute, isNotNull);
    await tester.tap(find.text('Dialog öffnen'));
    await tester.pumpAndSettle();
    final dialogRoute = ModalRoute.of(
      tester.element(find.text('Offener privater Dialog')),
    );
    expect(dialogRoute, isNotNull);
    final actionCenter = tester.getCenter(find.text('Dialog-Aktion'));
    await tester.tap(find.text('Dialog-Aktion'));
    expect(dialogActions, 1);

    updateGate(() => locked = true);
    await tester.pumpAndSettle();
    expect(find.text('App gesperrt'), findsOneWidget);
    await tester.tapAt(actionCenter);
    await tester.pumpAndSettle();
    expect(dialogActions, 1);

    await tester.tap(find.text('Mit Geräteauthentifizierung entsperren'));
    await tester.pumpAndSettle();
    expect(find.text('App gesperrt'), findsNothing);
    expect(find.text('Offener privater Dialog'), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.text('Offener privater Dialog'))),
      same(dialogRoute),
    );
    await tester.tap(find.text('Dialog-Aktion'));
    expect(dialogActions, 2);
    await tester.tap(find.text('Dialog schließen'));
    await tester.pumpAndSettle();
    expect(find.text('Dialog öffnen'), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.text('Dialog öffnen'))),
      same(detailsRoute),);
  });

  testWidgets('Sperre entfernt private Semantik und blockiert Tastaturfokus',
      (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    var locked = false;
    late StateSetter updateGate;
    var keyDowns = 0;
    var actions = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          updateGate = setState;
          return MaterialApp(
            builder: (context, child) => AppLockGate(
              locked: locked,
              onUnlocked: () => updateGate(() => locked = false),
              child: child!,
            ),
            home: Scaffold(
              body: Focus(
                focusNode: focusNode,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent) keyDowns++;
                  return KeyEventResult.handled;
                },
                child: Center(
                  child: ElevatedButton(
                    onPressed: () => actions++,
                    child: const Text('Private Aktion'),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    final beforeLock = tester.semantics.simulatedAccessibilityTraversal().toList();
    final privateActions = beforeLock
      .where((node) => node.getSemanticsData().hasAction(SemanticsAction.tap))
      .map((node) => node.id)
      .toSet();
    expect(privateActions, isNotEmpty);
    expect(beforeLock.any((node) =>
      node.getSemanticsData().label == 'Private Aktion' &&
      node.getSemanticsData().hasAction(SemanticsAction.tap),), isTrue,);
    focusNode.requestFocus();
    await tester.pump();
    expect(focusNode.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(keyDowns, 1);

    updateGate(() => locked = true);
    await tester.pumpAndSettle();
    expect(find.text('Private Aktion'), findsOneWidget);
    final duringLock = tester.semantics.simulatedAccessibilityTraversal().toList();
    expect(duringLock.any((node) => privateActions.contains(node.id)), isFalse);
    expect(duringLock.any((node) =>
      node.getSemanticsData().label.contains('Private Aktion'),), isFalse,);
    expect(duringLock.any((node) =>
      node.getSemanticsData().label.contains('Mit Geräteauthentifizierung entsperren') &&
      node.getSemanticsData().hasAction(SemanticsAction.tap),), isTrue,);
    expect(focusNode.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump();
    expect(keyDowns, 1);
    expect(actions, 0);

    await tester.tap(find.text('Mit Geräteauthentifizierung entsperren'));
    await tester.pumpAndSettle();
    expect(tester.semantics.simulatedAccessibilityTraversal().any((node) =>
      node.getSemanticsData().label == 'Private Aktion' &&
      node.getSemanticsData().hasAction(SemanticsAction.tap),), isTrue,);
    focusNode.requestFocus();
    await tester.pump();
    expect(focusNode.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(keyDowns, 2);
    await tester.tap(find.text('Private Aktion'));
    expect(actions, 1);
  });

  testWidgets('PocketBase-Wiederherstellung entsperrt nur nach Erfolg',
      (tester) async {
    var receivedPassword = '';
    var locked = true;
    late StateSetter updateGate;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          updateGate = setState;
          return MaterialApp(
            home: const Scaffold(body: Text('Privater Inhalt')),
            builder: (context, child) => AppLockGate(
              locked: locked,
              onUnlocked: () => updateGate(() => locked = false),
              onRecover: (password) async {
                receivedPassword = password;
                return true;
              },
              child: child!,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mit PocketBase-Konto entsperren').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test-password');
    await tester.tap(find.text('Prüfen'));
    await tester.pumpAndSettle();

    expect(receivedPassword, 'test-password');
    expect(locked, isFalse);
    expect(find.text('Privater Inhalt'), findsOneWidget);
  });

  testWidgets('Neuer Sperrzyklus verwirft ein ausstehendes Recovery-Ergebnis',
      (tester) async {
    final result = Completer<bool>();
    var locked = true;
    var generation = 0;
    late StateSetter updateGate;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          updateGate = setState;
          final currentGeneration = generation;
          return MaterialApp(
            home: const Scaffold(body: Text('Privater Inhalt')),
            builder: (context, child) => AppLockGate(
              locked: locked,
              lockGeneration: currentGeneration,
              onUnlocked: () {
                if (currentGeneration == generation) {
                  updateGate(() => locked = false);
                }
              },
              onRecover: (_) => result.future,
              child: child!,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mit PocketBase-Konto entsperren').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test-password');
    await tester.tap(find.text('Prüfen'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    updateGate(() => generation++);
    await tester.pumpAndSettle();
    result.complete(true);
    await tester.pumpAndSettle();

    expect(locked, isTrue);
    expect(find.text('App gesperrt'), findsOneWidget);
  });
}

class _GateHarness extends StatefulWidget {
  const _GateHarness({required this.onAction});

  final VoidCallback onAction;

  @override
  State<_GateHarness> createState() => _GateHarnessState();
}

class _GateHarnessState extends State<_GateHarness> {
  bool _locked = false;

  @override
  Widget build(BuildContext context) {
    return AppLockGate(
      locked: _locked,
      onUnlocked: () => setState(() => _locked = false),
      authentication: LocalAuthentication(),
      child: Navigator(
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (settings.name == '/')
                    ElevatedButton(
                      onPressed: () => Navigator.of(context).pushNamed('/open'),
                      child: const Text('Route öffnen'),
                    )
                  else ...[
                    const Text('Sensible Routendaten'),
                    ElevatedButton(
                      onPressed: widget.onAction,
                      child: const Text('Route-Aktion'),
                    ),
                  ],
                  ElevatedButton(
                    onPressed: () => setState(() => _locked = true),
                    child: const Text('Jetzt sperren'),
                  ),
                ],
              ),
            ),
          ),
          settings: settings,
        ),
      ),
    );
  }
}
