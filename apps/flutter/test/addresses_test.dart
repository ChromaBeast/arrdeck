import 'package:arrdeck/data/kinds.dart';
import 'package:arrdeck/data/store.dart';
import 'package:arrdeck/screens/services.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('splitAddresses', () {
    test('home only keeps a single address', () {
      expect(splitAddresses(' http://nas:8989 ', ''), ('http://nas:8989', null));
    });
    test('home and remote are stored separately', () {
      expect(
        splitAddresses('http://nas:8989', 'http://box.ts.net:8989'),
        ('http://nas:8989', 'http://box.ts.net:8989'),
      );
    });
    test('remote only becomes the one address', () {
      expect(splitAddresses('', 'http://box.ts.net:8989'), (
        'http://box.ts.net:8989',
        null,
      ));
    });
    test('a remote equal to home is dropped', () {
      expect(splitAddresses('http://a', 'http://a'), ('http://a', null));
    });
  });

  test('isValidServerAddress', () {
    expect(isValidServerAddress('http://192.168.1.10:8989'), isTrue);
    expect(isValidServerAddress('https://h.example/sonarr'), isTrue);
    expect(isValidServerAddress('ftp://nas'), isFalse);
    expect(isValidServerAddress('nas:8989'), isFalse);
    expect(isValidServerAddress('http://u:p@nas'), isFalse);
  });

  test('tailscale names are not flagged as public http', () {
    expect(isLocalHost('box.tailnet.ts.net'), isTrue);
    expect(isLocalHost('100.101.102.103'), isTrue);
    expect(isLocalHost('media.example.com'), isFalse);
  });

  test('address labels', () {
    expect(AddressKind.home.label, 'home');
    expect(AddressKind.remote.label, 'remote');
  });

  group('stored config', () {
    test('a config saved before remote addresses loads with no remote', () {
      final c = serviceFromJson({
        'id': 'a',
        'kind': 'sonarr',
        'name': 'Sonarr',
        'baseUrl': 'http://nas:8989',
        'apiKey': 'k',
      });
      expect(c.baseUrl, 'http://nas:8989');
      expect(c.remoteUrl, isNull);
    });
    test('home and remote round-trip', () {
      const c = ServiceConfig(
        id: 'a',
        kind: ServiceKind.sonarr,
        name: 'Sonarr',
        baseUrl: 'http://nas:8989',
        remoteUrl: 'http://box.ts.net:8989',
      );
      expect(serviceFromJson(serviceToJson(c)), c);
    });
  });
}
