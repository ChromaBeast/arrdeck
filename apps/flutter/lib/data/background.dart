import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../src/rust/frb_generated.dart';
import 'backend.dart';
import 'notify.dart';
import 'store.dart';
import 'surfaces.dart';

/// Also the BGTaskScheduler identifier (Info.plist and AppDelegate.swift).
const kRefreshTask = 'com.sheersh.arrdeck.refresh';

/// One refresh pass: post notifications for new activity, then update the
/// home-screen widget and Live Activity. Every step is best-effort.
Future<void> refreshInBackground(Backend backend) async {
  try {
    // Home first, remote if home is out of reach, so a network change is picked up.
    await backend.resolveAddresses();
  } catch (_) {
    debugPrint('Could not choose between home and remote addresses.');
  }
  try {
    await checkActivity(backend, await SharedPreferences.getInstance());
  } catch (_) {
    debugPrint('Could not refresh download activity.');
  }
  if (!widgetsSupported) return;
  try {
    final (d, q) = await (backend.dashboard(), backend.queue()).wait;
    await publishSurfaces(d, q.items);
  } catch (_) {
    debugPrint('Could not refresh the downloads widget.');
  }
}

/// Runs in a separate isolate started by WorkManager (Android) or BGTaskScheduler (iOS).
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await RustLib.init();
    } catch (_) {
      // Already loaded in this isolate.
    }
    try {
      final services = await SecureServiceStore().load();
      if (services.isEmpty) return true;
      final backend = RustBackend();
      await backend.setServices(services);
      await refreshInBackground(backend);
      return true;
    } catch (_) {
      debugPrint('Could not reopen saved services for background refresh.');
      return false;
    }
  });
}

/// Schedules the periodic background refresh (about every 15 minutes; the OS decides).
Future<void> scheduleBackgroundRefresh() async {
  if (!backgroundChecksSupported) return;
  try {
    await Workmanager().initialize(backgroundDispatcher);
    await Workmanager().registerPeriodicTask(
      kRefreshTask,
      kRefreshTask,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (e) {
    debugPrint('background refresh: $e');
  }
}

/// True under `flutter test`, where platform plugins aren't available.
bool get isFlutterTest =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
