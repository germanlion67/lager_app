import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lager_app/screens/settings_controller.dart';
import 'package:lager_app/screens/settings_providers.dart';
import 'package:lager_app/screens/settings_screen.dart';
import 'package:lager_app/services/pocketbase_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestSettingsController extends SettingsController {
  @override
  Future<void> init() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String? copiedText;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PocketBaseService.dispose();
    copiedText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/local_auth'),
      (call) async => call.method == 'getAvailableBiometrics' ? <String>[] : false,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/local_auth'),
      null,
    );
    PocketBaseService.dispose();
  });

  for (final embedded in [false, true]) {
    testWidgets('zeigt und kopiert die Laufzeitversion (embedded: $embedded)',
        (tester) async {
      tester.view.physicalSize = const Size(440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      PackageInfo.setMockInitialValues(
        appName: 'Test',
        packageName: 'test.app',
        version: '73.24.5',
        buildNumber: '321',
        buildSignature: '',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              (ref) => _TestSettingsController(),
            ),
          ],
          child: MaterialApp(
            home: embedded
                ? const Scaffold(body: SettingsScreen(embedded: true))
                : const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final copyButton = find.byTooltip('App-Informationen kopieren');
      await tester.ensureVisible(copyButton);
      await tester.pumpAndSettle();

      expect(find.text('73.24.5+321'), findsOneWidget);

      await tester.tap(copyButton);
      await tester.pump();
      expect(copiedText, contains('Version:        73.24.5+321\n'));
    });
  }
}