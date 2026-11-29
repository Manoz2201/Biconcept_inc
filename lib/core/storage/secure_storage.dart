import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Windows keeps every key in one DPAPI file. Concurrent reads/writes and a
/// corrupt file make the plugin throw; this serializes access and swallows IO
/// errors so cloud prefs can still load.
class SafeSecureStorage {
  SafeSecureStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static Future<void> _queue = Future<void>.value();

  final FlutterSecureStorage _storage;

  Future<T> _enqueue<T>(Future<T> Function() job) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await job());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<String?> read(String key) {
    return _enqueue(() async {
      try {
        return await _storage.read(key: key);
      } catch (_) {
        return null;
      }
    });
  }

  Future<void> write(String key, String value) {
    return _enqueue(() async {
      try {
        await _storage.write(key: key, value: value);
      } catch (_) {}
    });
  }

  Future<void> delete(String key) {
    return _enqueue(() async {
      try {
        await _storage.delete(key: key);
      } catch (_) {}
    });
  }
}

class SecureStore {
  SecureStore({FlutterSecureStorage? storage})
      : _storage = SafeSecureStorage(storage: storage);

  static const sessionKey = 'biconcept.sessionId';

  final SafeSecureStorage _storage;

  Future<void> writeSessionId(String sessionId) {
    return _storage.write(sessionKey, sessionId);
  }

  Future<String?> readSessionId() => _storage.read(sessionKey);

  Future<void> clear() => _storage.delete(sessionKey);
}
