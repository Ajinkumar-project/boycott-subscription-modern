import 'package:boycott_subscription/core/storage/auth_session_storage.dart';
import 'package:boycott_subscription/core/storage/offline_media_storage.dart';
import 'package:boycott_subscription/core/storage/preferences_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePreferencesStorage implements PreferencesStorage {
  final Map<String, Object?> _data = {};

  @override
  bool readBool(String key, {bool defaultValue = false}) {
    final value = _data[key];
    return value is bool ? value : defaultValue;
  }

  @override
  Future<void> writeBool(String key, bool value) async => _data[key] = value;

  @override
  int readInt(String key, {int defaultValue = 0}) {
    final value = _data[key];
    return value is int ? value : defaultValue;
  }

  @override
  Future<void> writeInt(String key, int value) async => _data[key] = value;

  @override
  String? readString(String key) {
    final value = _data[key];
    return value is String ? value : null;
  }

  @override
  Future<void> writeString(String key, String value) async =>
      _data[key] = value;

  @override
  Future<void> remove(String key) async => _data.remove(key);

  @override
  Future<void> clear() async => _data.clear();
}

void main() {
  group('InMemoryAccessTokenStore', () {
    test('stores, trims, and clears access tokens strictly in memory', () {
      final store = InMemoryAccessTokenStore();

      expect(store.readAccessToken(), isNull);

      store.writeAccessToken('  jwt-access-token  ');
      expect(store.readAccessToken(), 'jwt-access-token');

      store.writeAccessToken('   ');
      expect(store.readAccessToken(), isNull);

      store.writeAccessToken('token-2');
      store.clear();
      expect(store.readAccessToken(), isNull);
    });
  });

  group('PreferencesStorage contract', () {
    test('reads and writes non-sensitive typed values cleanly', () async {
      final prefs = _FakePreferencesStorage();

      expect(prefs.readBool('darkMode'), isFalse);
      await prefs.writeBool('darkMode', true);
      expect(prefs.readBool('darkMode'), isTrue);

      await prefs.writeInt('color1', 0xFFFF4081);
      expect(prefs.readInt('color1'), 0xFFFF4081);

      await prefs.writeString('quality', '320');
      expect(prefs.readString('quality'), '320');

      await prefs.remove('quality');
      expect(prefs.readString('quality'), isNull);

      await prefs.clear();
      expect(prefs.readBool('darkMode'), isFalse);
    });
  });

  group('OfflineTrackRecord model', () {
    test('constructs capability-neutral offline descriptor', () {
      const record = OfflineTrackRecord(
        providerId: 'dRAtNrGk',
        title: 'Halla Bol',
        audioLocation: '/offline_media/audio/dRAtNrGk.m4a',
        lyricsLocation: '/offline_media/lyrics/dRAtNrGk.lrc',
        lyricsFormat: OfflineLyricsFormat.lrc,
        quality: '320',
        fileSizeBytes: 7420912,
      );

      expect(record.providerId, 'dRAtNrGk');
      expect(record.lyricsFormat, OfflineLyricsFormat.lrc);
      expect(record.fileSizeBytes, 7420912);
    });
  });
}
