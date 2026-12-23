import 'package:arrdeck/data/update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('picks this platform’s file and its checksum', () {
    final release = {
      'tag_name': 'v0.7.0',
      'assets': [
        {'name': 'ArrDeck-arm64-v8a.apk', 'browser_download_url': 'a'},
        {
          'name': 'ArrDeck-macos-unsigned.dmg',
          'browser_download_url': 'm',
          'digest': 'sha256:abc',
        },
      ],
    };
    final mac = parseRelease(
      release,
      current: '0.6.0',
      asset: 'macos-unsigned.dmg',
    )!;
    expect((mac.url, mac.sha256, mac.version), ('m', 'abc', '0.7.0'));
    expect(
      parseRelease(
        release,
        current: '0.6.0',
        asset: 'windows-x64-unsigned.zip',
      ),
      isNull,
    );
    expect(
      parseRelease(release, current: '0.7.0', asset: 'macos-unsigned.dmg'),
      isNull,
    );
  });

  test('compares versions numerically', () {
    expect(isNewer('v0.1.2', '0.1.1'), isTrue);
    expect(isNewer('0.1.10', '0.1.9'), isTrue);
    expect(isNewer('v0.2.0', '0.1.9+4'), isTrue);
    expect(isNewer('v0.1.1', '0.1.1'), isFalse);
    expect(isNewer('0.1.0', '0.1.1'), isFalse);
    expect(isNewer('1.0', '0.9.9'), isTrue);
  });
}
