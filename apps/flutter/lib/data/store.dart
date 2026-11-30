import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../src/rust/api/models.dart';

/// Persists service configs. API keys and passwords live in the platform keychain.
abstract class ServiceStore {
  Future<List<ServiceConfig>> load();
  Future<void> save(List<ServiceConfig> services);
}

class SecureServiceStore implements ServiceStore {
  static const _key = 'services.v1';
  // Unsigned macOS debug builds have no keychain access group, so use the file-based keychain.
  final _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  @override
  Future<List<ServiceConfig>> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return [];
      return [
        for (final j in jsonDecode(raw) as List)
          _fromJson(j as Map<String, dynamic>),
      ];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<ServiceConfig> services) => _storage.write(
    key: _key,
    value: jsonEncode([for (final s in services) _toJson(s)]),
  );
}

class MemoryServiceStore implements ServiceStore {
  List<ServiceConfig> items = [];
  @override
  Future<List<ServiceConfig>> load() async => items;
  @override
  Future<void> save(List<ServiceConfig> services) async => items = services;
}

Map<String, dynamic> _toJson(ServiceConfig s) => {
  'id': s.id,
  'kind': s.kind.name,
  'name': s.name,
  'baseUrl': s.baseUrl,
  'apiKey': s.apiKey,
  'username': s.username,
  'password': s.password,
};

ServiceConfig _fromJson(Map<String, dynamic> j) => ServiceConfig(
  id: j['id'] as String,
  kind: ServiceKind.values.byName(j['kind'] as String),
  name: j['name'] as String,
  baseUrl: j['baseUrl'] as String,
  apiKey: j['apiKey'] as String?,
  username: j['username'] as String?,
  password: j['password'] as String?,
);
