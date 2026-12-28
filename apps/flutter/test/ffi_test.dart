// End-to-end check of the Dart -> Rust bridge against a fake Sonarr.
// Needs the native library: `cargo build -p rust_lib_arrdeck` from the repo root.
import 'dart:convert';
import 'dart:io';

import 'package:arrdeck/src/rust/api/arr.dart' as api;
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/src/rust/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lib = File('../../target/debug/librust_lib_arrdeck.dylib');
  final libSo = File('../../target/debug/librust_lib_arrdeck.so');
  final found = lib.existsSync() ? lib : (libSo.existsSync() ? libSo : null);

  test('test_connection and library cross the bridge', () async {
    await RustLib.init(externalLibrary: ExternalLibrary.open(found!.path));
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) {
      final body = switch (req.uri.path) {
        '/api/v3/system/status' => {'version': '4.0.11'},
        '/api/v3/series' => [
          {
            'id': 1,
            'title': 'Severance',
            'sortTitle': 'severance',
            'statistics': {
              'episodeFileCount': 15,
              'episodeCount': 19,
              'sizeOnDisk': 5000000000,
            },
          },
        ],
        _ => <String, dynamic>{},
      };
      req.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body))
        ..close();
    });

    final cfg = ServiceConfig(
      id: 'sonarr',
      kind: ServiceKind.sonarr,
      name: 'Sonarr',
      baseUrl: 'http://127.0.0.1:${server.port}',
      apiKey: 'k',
    );
    final info = await api.testConnection(config: cfg);
    expect(info.version, '4.0.11');
    expect(info.address, AddressKind.home);
    expect(info.summary, '1 series');

    await api.setServices(services: [cfg]);
    final resolved = await api.resolveAddresses();
    expect(resolved.single.serviceId, 'sonarr');
    expect(resolved.single.kind, AddressKind.home);
    final lib = await api.library_(kind: MediaKind.series);
    expect(lib.items.single.title, 'Severance');
    expect(lib.items.single.sizeOnDisk, BigInt.from(5000000000));

    await expectLater(
      api.testConnection(
        config: ServiceConfig(
          id: 'x',
          kind: ServiceKind.sonarr,
          name: 'Sonarr',
          baseUrl: 'http://127.0.0.1:9',
          apiKey: 'k',
        ),
      ),
      throwsA(
        isA<api.ApiError>().having(
          (e) => e.message,
          'message',
          contains('Couldn\'t reach Sonarr'),
        ),
      ),
    );
  }, skip: found == null ? 'native library not built' : false);
}
