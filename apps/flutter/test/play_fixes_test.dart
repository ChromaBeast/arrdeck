import 'package:arrdeck/screens/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFont);

  testWidgets('demo data can be left again from the banner', (tester) async {
    await pumpApp(tester, phone, demo: false);
    await tester.tap(find.text('Explore with demo data'));
    await settle(tester);
    expect(find.text('You’re exploring demo data'), findsOneWidget);

    await tester.tap(find.text('Connect my server'));
    await settle(tester);
    expect(find.text('Manage your media server from anywhere'), findsOneWidget);
    expect(find.text('You’re exploring demo data'), findsNothing);
    await unmount(tester);
  });

  testWidgets('demo builds for screenshots show no demo banner', (
    tester,
  ) async {
    await pumpApp(tester, phone);
    expect(find.text('You’re exploring demo data'), findsNothing);
    await unmount(tester);
  });

  test('home network addresses are recognised', () {
    for (final h in [
      'localhost',
      'nas',
      '192.168.1.10',
      '10.0.0.5',
      '172.20.1.1',
      '100.101.102.103',
      'media.local',
      'fd12::1',
    ]) {
      expect(isLocalHost(h), isTrue, reason: h);
    }
    for (final h in ['media.example.com', '8.8.8.8', '172.40.1.1']) {
      expect(isLocalHost(h), isFalse, reason: h);
    }
  });
}
