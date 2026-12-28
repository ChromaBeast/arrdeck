import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../src/rust/api/models.dart';

/// Persists service configs. API keys and passwords live in the platform keychain.
abstract class ServiceStore {
  Future<List<ServiceConfig>> load();
  Future<void> save(List<ServiceConfig> services);

  /// Forgets every saved service, including its credentials.
  Future<void> clear();
}

/// The saved list was read but couldn't be understood, so retrying won't help.
class StoredServicesUnreadable implements Exception {
  const StoredServicesUnreadable();
}

class SecureServiceStore implements ServiceStore {
  static const _key = 'services.v1';
  static const _migratedKey = 'services.v1.first_unlock';

  // Unsigned macOS debug builds have no keychain access group, so use the file-based keychain.
  // On iOS the background refresh (notifications, widgets) runs while the phone may be
  // locked, so items stay readable after the first unlock.
  final _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  @override
  Future<List<ServiceConfig>> load() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return [];
    final List<ServiceConfig> list;
    try {
      list = [
        for (final j in jsonDecode(raw) as List)
          _fromJson(j as Map<String, dynamic>),
      ];
    } catch (_) {
      throw const StoredServicesUnreadable();
    }
    // Items saved by older builds used "when unlocked"; rewrite once to move them over.
    try {
      if (await _storage.read(key: _migratedKey) == null) {
        await save(list);
        await _storage.write(key: _migratedKey, value: '1');
      }
    } catch (_) {}
    return list;
  }

  @override
  Future<void> save(List<ServiceConfig> services) => _storage.write(
    key: _key,
    value: jsonEncode([for (final s in services) _toJson(s)]),
  );

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class MemoryServiceStore implements ServiceStore {
  List<ServiceConfig> items = [];
  @override
  Future<List<ServiceConfig>> load() async => items;
  @override
  Future<void> save(List<ServiceConfig> services) async => items = services;
  @override
  Future<void> clear() async => items = [];
}

@visibleForTesting
Map<String, dynamic> serviceToJson(ServiceConfig s) => _toJson(s);

@visibleForTesting
ServiceConfig serviceFromJson(Map<String, dynamic> j) => _fromJson(j);

Map<String, dynamic> _toJson(ServiceConfig s) => {
  'id': s.id,
  'kind': s.kind.name,
  'name': s.name,
  'baseUrl': s.baseUrl,
  'remoteUrl': s.remoteUrl,
  'apiKey': s.apiKey,
  'username': s.username,
  'password': s.password,
};

ServiceConfig _fromJson(Map<String, dynamic> j) => ServiceConfig(
  id: j['id'] as String,
  kind: ServiceKind.values.byName(j['kind'] as String),
  name: j['name'] as String,
  baseUrl: j['baseUrl'] as String,
  // Absent in configs saved before home/remote addresses existed.
  remoteUrl: j['remoteUrl'] as String?,
  apiKey: j['apiKey'] as String?,
  username: j['username'] as String?,
  password: j['password'] as String?,
);
