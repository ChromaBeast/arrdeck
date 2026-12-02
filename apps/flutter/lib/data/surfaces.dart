import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:live_activities/live_activities.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api/models.dart';
import '../ui/nav.dart' show prettySub;
import 'download_links.dart';

/// Shared with the iOS widget extension (App Groups capability on both targets).
const kAppGroup = 'group.com.sheersh.arrdeck';
const _iosWidget = 'ArrDeckWidget';
const _androidWidget = 'com.sheersh.arrdeck.DownloadsWidgetProvider';
const _activityId = 'downloads';
const _liveKey = 'surfaces.live_activity';

bool get widgetsSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
bool get liveActivitiesSupported => !kIsWeb && Platform.isIOS;

String _speed(int bps) {
  if (bps <= 0) return '';
  const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
  var v = bps.toDouble();
  var u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  return '${v.toStringAsFixed(v >= 100 || u == 0 ? 0 : 1)} ${units[u]}';
}

String _eta(int? secs) {
  if (secs == null || secs <= 0) return '';
  if (secs < 60) return 'under a minute left';
  if (secs < 3600) return '${secs ~/ 60} min left';
  return '${secs ~/ 3600} h ${(secs % 3600) ~/ 60} min left';
}

/// The key/value snapshot both widgets read. Kept flat (strings and numbers)
/// because Android SharedPreferences and iOS UserDefaults are the transport.
@visibleForTesting
Map<String, Object> widgetData(
  DashboardResponse d,
  List<QueueItem> queue,
  DateTime now,
) {
  final moving = queue.where((i) => i.status != QueueStatus.completed).toList();
  final next = d.upcoming
      .where((e) => e.airDate.toInt() * 1000 >= now.millisecondsSinceEpoch)
      .firstOrNull;
  final data = <String, Object>{
    'active': d.activeDownloads,
    'waiting': d.waitingDownloads,
    'speed': _speed(d.totalSpeedBps.toInt()),
    'headline': d.activeDownloads == 0
        ? (d.waitingDownloads == 0
              ? 'Nothing downloading'
              : '${d.waitingDownloads} waiting')
        : '${d.activeDownloads} downloading',
    'next_title': next?.title ?? '',
    'next_sub': next == null ? '' : prettySub(next.kind, next.subtitle),
    'next_at': next?.airDate.toInt() ?? 0,
    'problems': d.errors.length,
    'updated': now.millisecondsSinceEpoch ~/ 1000,
  };
  for (var i = 0; i < 3; i++) {
    final q = i < moving.length ? moving[i] : null;
    data['item${i}_title'] = q?.title ?? '';
    data['item${i}_link'] = q == null
        ? ''
        : downloadLink(
            serviceId: q.serviceId,
            queueId: q.id,
            fromWidget: true,
          ).toString();
    data['item${i}_sub'] = q == null
        ? ''
        : [
            prettySub(q.mediaKind, q.subtitle),
            _eta(q.etaSeconds?.toInt()),
          ].where((s) => s.isNotEmpty).join(' · ');
    data['item${i}_progress'] = ((q?.progress ?? 0) * 100).round();
  }
  return data;
}

bool _inited = false;
final _live = LiveActivities();

Future<void> initSurfaces() async {
  if (_inited || !widgetsSupported) return;
  _inited = true;
  try {
    if (Platform.isIOS) await HomeWidget.setAppGroupId(kAppGroup);
    if (liveActivitiesSupported) {
      await _live.init(
        appGroupId: kAppGroup,
        requestAndroidNotificationPermission: false,
      );
    }
  } catch (e) {
    debugPrint('surfaces init: $e');
  }
}

/// Pushes the latest numbers to the home-screen widget and the Live Activity.
Future<void> publishSurfaces(
  DashboardResponse d,
  List<QueueItem> queue, {
  DateTime? now,
}) async {
  if (!widgetsSupported) return;
  await initSurfaces();
  now ??= DateTime.now();
  final data = widgetData(d, queue, now);
  try {
    await Future.wait([
      for (final e in data.entries) HomeWidget.saveWidgetData(e.key, e.value),
    ]);
    await HomeWidget.updateWidget(
      iOSName: _iosWidget,
      qualifiedAndroidName: _androidWidget,
    );
  } catch (e) {
    debugPrint('widget update: $e');
  }
  await _syncLiveActivity(d, queue, data);
}

/// Lock Screen / Dynamic Island progress while something is downloading (iOS 16.1+).
Future<void> _syncLiveActivity(
  DashboardResponse d,
  List<QueueItem> queue,
  Map<String, Object> data,
) async {
  if (!liveActivitiesSupported) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final allowed = prefs.getBool(_liveKey) ?? true;
    final active = queue.where((i) => i.status.isMoving).toList();
    final ids = await _live.getAllActivitiesIds();
    if (!allowed || active.isEmpty) {
      if (ids.isNotEmpty) await _live.endAllActivities();
      return;
    }
    if (!await _live.areActivitiesEnabled()) return;
    final top = active.first;
    final total = active.fold<int>(0, (s, i) => s + i.sizeBytes.toInt());
    final left = active.fold<int>(0, (s, i) => s + i.remainingBytes.toInt());
    await _live.createOrUpdateActivity(
      _activityId,
      {
        'title': active.length == 1 ? top.title : '${active.length} downloads',
        'subtitle': active.length == 1
            ? (data['item0_sub'] as String? ?? '')
            : active.take(3).map((i) => i.title).join(', '),
        'progress': total > 0 ? (1 - left / total).clamp(0.0, 1.0) : 0.0,
        'speed': data['speed'] ?? '',
        'eta': _eta(
          active
              .map((i) => i.etaSeconds?.toInt() ?? 0)
              .fold<int>(0, (a, b) => a > b ? a : b),
        ),
      },
      removeWhenAppIsKilled: false,
      iOSEnableRemoteUpdates: false,
      staleIn: const Duration(minutes: 20),
    );
  } catch (e) {
    debugPrint('live activity: $e');
  }
}

Future<bool> liveActivityAllowed() async =>
    (await SharedPreferences.getInstance()).getBool(_liveKey) ?? true;

Future<void> setLiveActivityAllowed(bool on) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_liveKey, on);
  if (!on && liveActivitiesSupported) {
    try {
      await _live.endAllActivities();
    } catch (_) {}
  }
}

extension on QueueStatus {
  bool get isMoving =>
      this == QueueStatus.downloading ||
      this == QueueStatus.checking ||
      this == QueueStatus.importing;
}
