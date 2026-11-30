import 'package:arrdeck/data/update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compares versions numerically', () {
    expect(isNewer('v0.1.2', '0.1.1'), isTrue);
    expect(isNewer('0.1.10', '0.1.9'), isTrue);
    expect(isNewer('v0.2.0', '0.1.9+4'), isTrue);
    expect(isNewer('v0.1.1', '0.1.1'), isFalse);
    expect(isNewer('0.1.0', '0.1.1'), isFalse);
    expect(isNewer('1.0', '0.9.9'), isTrue);
  });
}
