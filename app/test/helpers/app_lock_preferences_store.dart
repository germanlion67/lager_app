// Die Platform-Interface-Abhängigkeit wird transitiv durch shared_preferences bereitgestellt.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class AppLockPreferencesStore extends InMemorySharedPreferencesStore {
  AppLockPreferencesStore() : super.empty();

  Future<bool> Function(String key, Object value)? onWrite;
  final List<Object> writes = [];

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    writes.add(value);
    final success = await (onWrite?.call(key, value) ?? Future.value(true));
    if (!success) return false;
    return super.setValue(valueType, key, value);
  }
}
