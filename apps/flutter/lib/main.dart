import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:home_widget/home_widget.dart';

import 'app.dart';
import 'data/download_links.dart';
import 'data/notify.dart';
import 'data/surfaces.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await RustLib.init();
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
  runApp(ProviderScope(retry: (_, _) => null, child: const ArrDeckApp()));
}
