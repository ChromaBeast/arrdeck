import 'dart:io';

import 'package:arrdeck/app.dart';
import 'package:arrdeck/data/backend.dart';
import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/data/store.dart';
import 'package:arrdeck/screens/shell.dart';
import 'package:arrdeck/theme.dart';
import 'package:flutter/rendering.dart';

import 'dart:ui' show ImageByteFormat;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

final _shotKey = GlobalKey();

class DemoOn extends DemoMode {
  @override
  bool build() => true;
}

Future<void> loadFont() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final bytes = File('assets/fonts/SchibstedGrotesk.ttf').readAsBytesSync();
  final loader = FontLoader(kFont)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
  await _loadIcons();
}

/// Loads Material Icons from the Flutter SDK so screenshots show real icons
/// instead of empty boxes. Tests still pass without it.
Future<void> _loadIcons() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final file = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (!file.existsSync()) return;
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  await loader.load();
}

const phone = Size(390, 844);
const desktop = Size(1280, 800);

/// Pumps the demo app at [size]; returns once the first data has arrived.
Future<void> pumpApp(
  WidgetTester tester,
  Size size, {
  bool demo = true,
  ServiceStore? store,
  Backend? backend,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        if (demo) demoProvider.overrideWith(DemoOn.new),
        backendProvider.overrideWithValue(backend ?? DemoBackend()),
        storeProvider.overrideWithValue(store ?? MemoryServiceStore()),
      ],
      child: RepaintBoundary(key: _shotKey, child: const ArrDeckApp()),
    ),
  );
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

BuildContext appContext(WidgetTester tester) =>
    tester.element(find.byType(Shell, skipOffstage: false));

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// Saves the current frame as a PNG under $SHOTS_DIR.
Future<void> shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS_DIR'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}
