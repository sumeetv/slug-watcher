import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class SecretStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureSecretStorage implements SecretStorage {
  SecureSecretStorage({
    FlutterSecureStorage? storage,
  }) : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            );

  static const String _webFallbackPrefix = 'insecure_web_fallback_';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      final String? value = await _storage.read(key: key);
      if (value != null) {
        return value;
      }
      if (kIsWeb) {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        return prefs.getString('$_webFallbackPrefix$key');
      }
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      if (kIsWeb) {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        return prefs.getString('$_webFallbackPrefix$key');
      }
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
      if (kIsWeb) {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.remove('$_webFallbackPrefix$key');
      }
    } catch (_) {
      if (kIsWeb) {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_webFallbackPrefix$key', value);
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // Ignore secure storage deletion failures on cleanup.
    }
    if (kIsWeb) {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_webFallbackPrefix$key');
    }
  }
}

class InMemorySecretStorage implements SecretStorage {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
