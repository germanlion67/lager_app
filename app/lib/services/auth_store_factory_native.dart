// lib/services/auth_store_factory_native.dart
//
// F-012.6: AsyncAuthStore für Mobile/Desktop.

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _storageKey = 'pb_auth';

Future<AsyncAuthStore> buildAuthStore() async {
  final prefs = await SharedPreferences.getInstance();
  final mobile = defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  if (mobile) {
    const storage = FlutterSecureStorage();
    var stored = await storage.read(key: _storageKey);
    final legacy = prefs.getString(_storageKey);
    if (stored == null && legacy != null) {
      await storage.write(key: _storageKey, value: legacy);
      stored = legacy;
    }
    if (legacy != null) {
      await prefs.remove(_storageKey);
    }

    return AsyncAuthStore(
      save: (data) => storage.write(key: _storageKey, value: data),
      clear: () => storage.delete(key: _storageKey),
      initial: stored,
    );
  }

  return AsyncAuthStore(
    save: (data) async {
      await prefs.setString(_storageKey, data);
    },
    clear: () async {
      await prefs.remove(_storageKey);
    },
    initial: prefs.getString(_storageKey),
  );
}