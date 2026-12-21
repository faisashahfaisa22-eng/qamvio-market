import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_config.dart';

/// Stores Supabase sessions in encrypted platform storage.
///
/// The previous SharedPreferences session is migrated on first launch.
class SecureAuthStorage extends LocalStorage {
  SecureAuthStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  late final SharedPreferencesLocalStorage _legacyStorage =
      SharedPreferencesLocalStorage(
    persistSessionKey: AppConfig.supabaseSessionStorageKey,
  );

  @override
  Future<void> initialize() async {
    await _legacyStorage.initialize();
    final key = AppConfig.supabaseSessionStorageKey;

    if (await _storage.containsKey(key: key)) {
      await _legacyStorage.removePersistedSession();
      return;
    }

    final previousSession = await _legacyStorage.accessToken();
    if (previousSession != null) {
      await _storage.write(key: key, value: previousSession);
      await _legacyStorage.removePersistedSession();
    }
  }

  @override
  Future<String?> accessToken() =>
      _storage.read(key: AppConfig.supabaseSessionStorageKey);

  @override
  Future<bool> hasAccessToken() =>
      _storage.containsKey(key: AppConfig.supabaseSessionStorageKey);

  @override
  Future<void> persistSession(String persistSessionString) async {
    await _storage.write(
      key: AppConfig.supabaseSessionStorageKey,
      value: persistSessionString,
    );
    await _legacyStorage.removePersistedSession();
  }

  @override
  Future<void> removePersistedSession() async {
    await _storage.delete(key: AppConfig.supabaseSessionStorageKey);
    await _legacyStorage.removePersistedSession();
  }
}