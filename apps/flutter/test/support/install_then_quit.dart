// Stands in for the app: start the installer, then quit straight away.
import 'dart:io';

import '../../lib/data/update_desktop.dart';

Future<void> main(List<String> args) async {
  await startInstaller(
    File(args[0]),
    target: args[1],
    relaunch: false,
    mac: Platform.isMacOS,
  );
  exit(0);
}
