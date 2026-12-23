import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:home_widget/home_widget.dart';

import 'app.dart';
import 'app_errors.dart';
import 'data/content_rating.dart';
import 'data/download_links.dart';
import 'data/notify.dart';
import 'data/surfaces.dart';
import 'screens/onboarding.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installErrorFallback();
  try {
    MediaKit.ensureInitialized();
    await RustLib.init();
  } catch (e, st) {
    // Without the native core nothing works; say so instead of a blank screen.
    FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st));
    runApp(const StartupErrorApp());
    return;
  }
  await MaxRating.preload();
  await Onboarded.preload();
  // Best-effort: a failure here must never keep the app from starting.
  initNotifications(handleLaunch: true).catchError((_) {});
  if (widgetsSupported) {
    HomeWidget.widgetClicked.listen(
      receiveDownloadLink,
      onError: (Object _) {},
    );
    HomeWidget.initiallyLaunchedFromHomeWidget()
        .then(receiveDownloadLink)
        .catchError((_) {});
  }
  initSurfaces().catchError((_) {});
  runApp(
    ProviderScope(retry: (_, _) => null, child: const ArrDeckApp(splash: true)),
  );
}
