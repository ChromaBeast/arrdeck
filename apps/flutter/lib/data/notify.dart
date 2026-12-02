import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api/models.dart';
import '../ui/nav.dart' show prettySub;
import 'backend.dart';
import 'download_links.dart';

/// Which events become notifications. Stored in SharedPreferences so the
/// background task can read them too.
@immutable
class NotifyPrefs {
  const NotifyPrefs({
    this.enabled = false,
    this.grabbed = true,
    this.imported = true,
    this.failed = true,
  });
  final bool enabled, grabbed, imported, failed;

  bool wants(ActivityKind k) =>
      enabled &&
      switch (k) {
        ActivityKind.grabbed => grabbed,
        ActivityKind.imported => imported,
        ActivityKind.failed => failed,
      };

  NotifyPrefs copyWith({
    bool? enabled,
    bool? grabbed,
    bool? imported,
    bool? failed,
  }) => NotifyPrefs(
    enabled: enabled ?? this.enabled,
    grabbed: grabbed ?? this.grabbed,
    imported: imported ?? this.imported,
    failed: failed ?? this.failed,
  );

  static NotifyPrefs read(SharedPreferences p) => NotifyPrefs(
    enabled: p.getBool('notify.enabled') ?? false,
    grabbed: p.getBool('notify.grabbed') ?? true,
    imported: p.getBool('notify.imported') ?? true,
    failed: p.getBool('notify.failed') ?? true,
  );

  Future<void> write(SharedPreferences p) async {
    await p.setBool('notify.enabled', enabled);
    await p.setBool('notify.grabbed', grabbed);
    await p.setBool('notify.imported', imported);
    await p.setBool('notify.failed', failed);
  }
}

/// One notification to post.
@immutable
class Note {
  const Note(this.id, this.title, this.body, {this.link});
  final int id;
  final String title, body;
  final Uri? link;
}

/// Turns activity into notifications: one per event, collapsed into a single
/// summary when more than [maxEach] arrive at once.
List<Note> notesFor(
  List<ActivityEvent> events,
  NotifyPrefs prefs, {
  int maxEach = 4,
}) {
  final wanted = events.where((e) => prefs.wants(e.kind)).toList();
  if (wanted.length > maxEach) {
    final n = wanted.length;
    final grabs = wanted.where((e) => e.kind == ActivityKind.grabbed).length;
    final imports = wanted.where((e) => e.kind == ActivityKind.imported).length;
    final fails = wanted.where((e) => e.kind == ActivityKind.failed).length;
    final parts = [
      if (imports > 0) '$imports downloaded',
      if (grabs > 0) '$grabs grabbed',
      if (fails > 0) '$fails failed',
    ];
    return [
      Note(
        _summaryId,
        '$n new download events',
        parts.join(', '),
        link: downloadLink(),
      ),
    ];
  }
  return [
    for (final e in wanted)
      Note(
        e.id.hashCode & 0x7fffffff,
        switch (e.kind) {
          ActivityKind.grabbed => 'Grabbed ${e.title}',
          ActivityKind.imported => 'Downloaded ${e.title}',
          ActivityKind.failed => 'Download failed: ${e.title}',
        },
        [
          prettySub(e.mediaKind, e.subtitle),
          ?e.quality,
        ].where((s) => s.isNotEmpty).join(', '),
        link: downloadLink(
          serviceId: e.serviceId,
          title: e.title,
          kind: e.mediaKind.name,
        ),
      ),
  ];
}

const _summaryId = 1;
const _sinceKey = 'notify.since';
const _seenKey = 'notify.seen';

/// History is read from one second before the cursor so events stamped in the
/// same second as the last one (say, on another server) aren't lost; [_seenKey]
/// drops the ones already posted.
const _overlap = Duration(seconds: 1);

/// Posts notifications for activity since the last check. Safe to call from the
/// app and from the background task. Returns how many were posted.
Future<int> checkActivity(
  Backend backend,
  SharedPreferences prefs, {
  DateTime? now,
  Future<void> Function(Note)? post,
}) async {
  final settings = NotifyPrefs.read(prefs);
  if (!settings.enabled) return 0;
  now ??= DateTime.now();
  final since = prefs.getInt(_sinceKey);
  if (since == null) {
    // First run: start from now instead of replaying old history.
    await prefs.setInt(_sinceKey, now.millisecondsSinceEpoch ~/ 1000);
    return 0;
  }
  final from = DateTime.fromMillisecondsSinceEpoch(
    since * 1000,
  ).subtract(_overlap);
  final res = await backend.activity(from);
  final seen = (prefs.getStringList(_seenKey) ?? const []).toSet();
  final fresh = res.events
      .where((e) => e.at >= since && !seen.contains(e.id))
      .toList();
  if (fresh.isEmpty) return 0;

  final notes = notesFor(fresh, settings);
  final send = post ?? showNote;
  for (final n in notes) {
    await send(n);
  }

  final latest = fresh.map((e) => e.at).reduce((a, b) => a > b ? a : b);
  final keep = [...seen, ...fresh.map((e) => e.id)];
  await prefs.setStringList(
    _seenKey,
    keep.sublist(keep.length > 300 ? keep.length - 300 : 0),
  );
  if (latest > since) await prefs.setInt(_sinceKey, latest);
  return notes.length;
}

/// Starts history from now, so turning notifications on doesn't replay old events.
Future<void> resetActivityCursor(SharedPreferences prefs) async {
  await prefs.setInt(_sinceKey, DateTime.now().millisecondsSinceEpoch ~/ 1000);
  await prefs.remove(_seenKey);
}

final FlutterLocalNotificationsPlugin _plugin =
    FlutterLocalNotificationsPlugin();
bool _ready = false;

bool get notificationsSupported =>
    !kIsWeb &&
    (Platform.isAndroid ||
        Platform.isIOS ||
        Platform.isMacOS ||
        Platform.isWindows ||
        Platform.isLinux);

/// Background checks run on phones only; desktops check while the app is open.
bool get backgroundChecksSupported =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

void _openNotification(NotificationResponse? response) {
  final payload = response?.payload;
  if (payload != null) receiveDownloadLink(Uri.tryParse(payload));
}

Future<void> initNotifications({bool handleLaunch = false}) async {
  if (_ready || !notificationsSupported) return;
  const darwin = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );
  await _plugin.initialize(
    onDidReceiveNotificationResponse: _openNotification,
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: darwin,
      macOS: darwin,
      linux: LinuxInitializationSettings(defaultActionName: 'Open ArrDeck'),
      windows: WindowsInitializationSettings(
        appName: 'ArrDeck',
        appUserModelId: 'ChromaBeast.ArrDeck',
        guid: '6f1c8a52-3d4e-4b9a-9f5e-2a7c1d0e8b44',
      ),
    ),
  );
  _ready = true;
  if (handleLaunch) {
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _openNotification(launch?.notificationResponse);
    }
  }
}

/// Asks the OS for permission. Returns false if the user said no.
Future<bool> requestNotificationPermission() async {
  await initNotifications();
  if (Platform.isAndroid) {
    return await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        true;
  }
  if (Platform.isIOS) {
    return await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, sound: true) ??
        false;
  }
  if (Platform.isMacOS) {
    return await _plugin
            .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, sound: true) ??
        false;
  }
  return true;
}

Future<void> showNote(Note n) async {
  await initNotifications();
  await _plugin.show(
    id: n.id,
    title: n.title,
    body: n.body.isEmpty ? null : n.body,
    payload: n.link?.toString(),
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'downloads',
        'Downloads',
        channelDescription: 'Grabs, finished downloads and failures',
        importance: Importance.defaultImportance,
      ),
      iOS: DarwinNotificationDetails(),
      macOS: DarwinNotificationDetails(),
    ),
  );
}

class NotifyPrefsNotifier extends AsyncNotifier<NotifyPrefs> {
  @override
  Future<NotifyPrefs> build() async =>
      NotifyPrefs.read(await SharedPreferences.getInstance());

  /// Saves [next]. Turning notifications on asks for permission first and
  /// returns false (leaving them off) if the user declines.
  Future<bool> set(NotifyPrefs next) async {
    final prefs = await SharedPreferences.getInstance();
    final was = state.value ?? const NotifyPrefs();
    if (next.enabled && !was.enabled) {
      if (!await requestNotificationPermission()) return false;
      await resetActivityCursor(prefs);
    }
    await next.write(prefs);
    state = AsyncData(next);
    return true;
  }
}

final notifyPrefsProvider =
    AsyncNotifierProvider<NotifyPrefsNotifier, NotifyPrefs>(
      NotifyPrefsNotifier.new,
    );
