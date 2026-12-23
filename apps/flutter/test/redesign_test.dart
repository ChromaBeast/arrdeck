import 'package:arrdeck/app.dart';
import 'package:arrdeck/data/backend.dart';
import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/data/store.dart';
import 'package:arrdeck/screens/onboarding.dart';
import 'package:arrdeck/ui/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

class _NotYet extends Onboarded {
  @override
  bool build() => false;
}

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  bool splash = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        onboardedProvider.overrideWith(_NotYet.new),
        backendProvider.overrideWithValue(DemoBackend() as Backend),
        storeProvider.overrideWithValue(MemoryServiceStore()),
      ],
      child: RepaintBoundary(child: ArrDeckApp(splash: splash)),
    ),
  );
}

void main() {
  setUpAll(loadFont);

  for (final (name, size, scale) in [
    ('phone', phone, 1.0),
    ('small phone, large text', const Size(320, 568), 1.6),
    ('landscape', const Size(844, 390), 1.0),
    ('desktop', desktop, 1.0),
  ]) {
    testWidgets('onboarding reaches the connect screen: $name', (tester) async {
      await _pump(tester, size, textScale: scale);
      await settle(tester);
      expect(find.text('All your servers,\none remote'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'));
        await settle(tester);
      }
      expect(find.text('Know when it’s ready'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(find.text('Connect your first server'), findsOneWidget);
      await unmount(tester);
    });
  }

  testWidgets('the splash plays once and gets out of the way', (tester) async {
    await _pump(tester, phone, splash: true);
    await tester.pump();
    expect(find.byType(AnimatedSplash), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(AnimatedSplash), findsNothing);
    await unmount(tester);
  });

  testWidgets('loaders hold still when motion is reduced', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(children: [BrandLoader(), SkeletonList(count: 2)]),
        ),
      ),
    );
    // Settles only if nothing keeps scheduling frames.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
