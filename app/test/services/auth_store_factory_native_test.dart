import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lager_app/services/auth_store_factory_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'exp': 4102444800})))
      .replaceAll('=', '');
  final token = 'header.$payload.signature';
  final record = RecordModel.fromJson({
    'id': 'user-001',
    'email': 'test@example.com',
  });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('speichert, restauriert und löscht die mobile Sitzung', () async {
    final store = await buildAuthStore();
    store.save(token, record);
    await Future<void>.delayed(Duration.zero);

    final restored = await buildAuthStore();
    expect(restored.token, token);
    expect(restored.isValid, isTrue);
    expect(restored.record?.id, 'user-001');
    expect((await SharedPreferences.getInstance()).getString('pb_auth'), isNull);

    restored.clear();
    await Future<void>.delayed(Duration.zero);
    expect(await storage.read(key: 'pb_auth'), isNull);
    expect((await buildAuthStore()).token, isEmpty);
  });

  test('migriert eine bestehende Sitzung aus SharedPreferences', () async {
    final oldStore = await buildAuthStore();
    oldStore.save(token, record);
    await Future<void>.delayed(Duration.zero);
    final legacy = await storage.read(key: 'pb_auth');
    await storage.delete(key: 'pb_auth');
    SharedPreferences.setMockInitialValues({'pb_auth': legacy!});

    final restored = await buildAuthStore();
    expect(restored.token, token);
    expect(await storage.read(key: 'pb_auth'), isNotNull);
    expect((await SharedPreferences.getInstance()).getString('pb_auth'), isNull);
  });

  test('überschreibt keine sichere Sitzung mit veralteten Preferences', () async {
    await storage.write(key: 'pb_auth', value: '{"token":"secure"}');
    SharedPreferences.setMockInitialValues({'pb_auth': '{"token":"old"}'});

    final restored = await buildAuthStore();
    expect(restored.token, 'secure');
    expect((await SharedPreferences.getInstance()).getString('pb_auth'), isNull);
  });
}

