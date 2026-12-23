// Renders the Play Store phone screenshots from the demo data.
// Run: SHOTS_DIR=/some/dir flutter test test/store_shots_test.dart
// then: python3 ../../tool/store_screenshots.py /some/dir
import 'dart:io';

import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/screens/detail.dart';
import 'package:arrdeck/screens/remote.dart';
import 'package:arrdeck/screens/requests.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/nav.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// The demo data with every service connected and no failed or stalled
/// downloads, so the store shots show the app working rather than the
/// problems the demo uses to show off error handling.
bool _healthy(QueueItem i) =>
    i.status != QueueStatus.failed && i.status != QueueStatus.stalled;

class _AllConnected extends DemoBackend {
  @override
  Future<QueueResponse> queue({bool includeCompleted = false}) async {
    final q = await super.queue();
    return QueueResponse(
      items: q.items.where(_healthy).toList(),
      errors: const [],
      totalSpeedBps: q.totalSpeedBps,
    );
  }

  @override
  Future<DashboardResponse> dashboard() async {
    final d = await super.dashboard();
    return DashboardResponse(
      activeDownloads: d.activeDownloads,
      waitingDownloads: d.waitingDownloads,
      totalSpeedBps: d.totalSpeedBps,
      upcoming: d.upcoming,
      nowPlaying: d.nowPlaying,
      stats: d.stats,
      errors: const [],
    );
  }
}

const _ratio = 2.0;

void main() {
  final enabled = Platform.environment['SHOTS_DIR'] != null;
  setUpAll(loadFont);

  testWidgets('store tabs', (tester) async {
    await pumpApp(tester, phone, backend: _AllConnected());
    final container = ProviderScope.containerOf(appContext(tester));
    for (final (i, n) in ['home', 'queue', 'library', 'calendar'].indexed) {
      container.read(tabProvider.notifier).set(i);
      await settle(tester);
      await shot(tester, 'store-$n', pixelRatio: _ratio);
    }
    await unmount(tester);
  }, skip: !enabled);

  testWidgets('store pushed screens', (tester) async {
    final backend = _AllConnected();
    await pumpApp(tester, phone, backend: backend);
    final lib = await tester.runAsync(() => backend.library(MediaKind.series));
    final harbor = lib!.items.firstWhere((i) => i.title == 'Harbor Lights');
    final pages = {
      'detail': DetailPage(item: harbor),
      'remote': const RemotePage(sessionId: 's1', serviceId: 'jf'),
      'requests': const RequestsPage(),
    };
    for (final MapEntry(:key, :value) in pages.entries) {
      openPage(appContext(tester), value);
      await settle(tester);
      await shot(tester, 'store-$key', pixelRatio: _ratio);
      await unmount(tester);
      await pumpApp(tester, phone, backend: _AllConnected());
    }
    await unmount(tester);
  }, skip: !enabled);

  testWidgets('website screens', (tester) async {
    for (final (size, prefix, pages) in const [
      (Size(393, 852), 'phone', ['overview', 'queue', 'library', 'calendar']),
      (desktop, 'desktop', ['overview']),
    ]) {
      await pumpApp(tester, size, backend: _AllConnected());
      final container = ProviderScope.containerOf(appContext(tester));
      for (final (i, n) in pages.indexed) {
        container.read(tabProvider.notifier).set(i);
        await settle(tester);
        await shot(tester, 'web-$prefix-$n', pixelRatio: _ratio);
      }
      await unmount(tester);
    }
  }, skip: !enabled);
}
