import 'package:hive/hive.dart';

/// Boundary for persistent, non-sensitive application preferences
/// (e.g. theme mode, accent color, playback quality, UI layout density).
///
/// Never use this boundary for JWTs, refresh tokens, passwords, or secrets.
abstract interface class PreferencesStorage {
  bool readBool(String key, {bool defaultValue = false});
  Future<void> writeBool(String key, bool value);

  int readInt(String key, {int defaultValue = 0});
  Future<void> writeInt(String key, int value);

  String? readString(String key);
  Future<void> writeString(String key, String value);

  Future<void> remove(String key);
  Future<void> clear();
}

/// Adapter backed by the existing non-sensitive Hive preferences box (`settings`).
class HivePreferencesStorage implements PreferencesStorage {
  HivePreferencesStorage(this._box);

  final Box<dynamic> _box;

  @override
  bool readBool(String key, {bool defaultValue = false}) {
    final value = _box.get(key, defaultValue: defaultValue);
    return value is bool ? value : defaultValue;
  }

  @override
  Future<void> writeBool(String key, bool value) => _box.put(key, value);

  @override
  int readInt(String key, {int defaultValue = 0}) {
    final value = _box.get(key, defaultValue: defaultValue);
    return value is int ? value : defaultValue;
  }

  @override
  Future<void> writeInt(String key, int value) => _box.put(key, value);

  @override
  String? readString(String key) {
    final value = _box.get(key);
    return value is String ? value : null;
  }

  @override
  Future<void> writeString(String key, String value) => _box.put(key, value);

  @override
  Future<void> remove(String key) => _box.delete(key);

  @override
  Future<void> clear() async {
    await _box.clear();
  }
}
