import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/screens/detail.dart';
import 'package:arrdeck/screens/releases.dart';
import 'package:arrdeck/screens/services.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/nav.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFont);

  testWidgets('first run shows the welcome screen', (tester) async {
    await pumpApp(tester, phone, demo: false);
    expect(find.text('Manage your media server from anywhere'), findsOneWidget);
    expect(find.text('Add a service'), findsOneWidget);
    for (final k in [
      'Sonarr',
      'Radarr',
      'Lidarr',
      'qBittorrent',
      'SABnzbd',
      'Jellyfin',
    ]) {
      expect(find.text(k), findsOneWidget);
    }
    await unmount(tester);
  });

  testWidgets('phone shows a tab bar, wide shows a sidebar', (tester) async {
    await pumpApp(tester, phone);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('Services'), findsNothing);
    await unmount(tester);

    await pumpApp(tester, desktop);
    expect(find.text('Services'), findsOneWidget);
    expect(find.text('1 problem'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets(
    'overview lists the problem, downloads, now playing and upcoming',
    (tester) async {
      await pumpApp(tester, phone);
      expect(find.text('SABnzbd is not connected'), findsOneWidget);
      expect(find.text('Downloads'), findsOneWidget);
      expect(find.text('The Long Static'), findsWidgets);
      expect(find.text('S2 E5, Dead Air'), findsOneWidget);
      expect(find.text('Now playing'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets('queue filters between all, active and problems', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(1);
    await settle(tester);
    expect(find.text('6 downloads, 18.4 MB/s'), findsOneWidget);
    expect(find.text('Nightjar'), findsOneWidget);

    await tester.tap(find.textContaining('Problems'));
    await settle(tester);
    expect(find.text('Copper Sun'), findsOneWidget);
    expect(find.text('Nightjar'), findsNothing);
    expect(find.textContaining('Import failed'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('desktop queue is a table', (tester) async {
    await pumpApp(tester, desktop);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(1);
    await settle(tester);
    for (final h in ['Name', 'Progress', 'Size', 'Speed', 'Time left']) {
      expect(find.text(h), findsOneWidget);
    }
    expect(find.text('Pause all'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('calendar groups entries by day', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(3);
    await settle(tester);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Harbor Lights'), findsWidgets);
    expect(find.text('On disk'), findsWidgets);
    await unmount(tester);
  });

  testWidgets('library shows a poster grid with progress', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(2);
    await settle(tester);
    expect(find.text('Copper Sun'), findsOneWidget);
    expect(find.text('24 of 30'), findsOneWidget);
    expect(find.text('Complete'), findsWidgets);
    await tester.tap(find.textContaining('Movies'));
    await settle(tester);
    expect(find.text('Nightjar'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('connect form tests then saves', (tester) async {
    await pumpApp(tester, phone, demo: false);
    await tester.tap(find.text('Add a service'));
    await settle(tester);
    expect(find.text('Add Sonarr'), findsOneWidget);
    expect(find.text('Test connection'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField).at(0),
      'http://192.168.1.10:8989',
    );
    await tester.enterText(find.byType(TextField).at(1), 'abc123');
    await tester.pump();
    await tester.tap(find.text('Test connection'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Connected to Sonarr 4.0.11, 58 series'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Test again'), findsOneWidget);

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Manage your media server from anywhere'), findsNothing);
    await unmount(tester);
  });

  testWidgets('services list shows each status', (tester) async {
    await pumpApp(tester, phone);
    openPage(appContext(tester), const ServicesPage());
    await settle(tester);
    expect(find.text('Connected, version 4.0.11'), findsOneWidget);
    expect(find.text('Wrong API key. Open to fix it.'), findsOneWidget);
    expect(find.text('Add a service'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('title detail: play for on-disk, find for missing', (
    tester,
  ) async {
    await pumpApp(tester, phone);
    final container = ProviderScope.containerOf(appContext(tester));
    final lib = await tester.runAsync(
      () => container.read(backendProvider).library(MediaKind.series),
    );
    openPage(
      appContext(tester),
      DetailPage(
        item: lib!.items.firstWhere((i) => i.title == 'Harbor Lights'),
      ),
    );
    await settle(tester);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNWidgets(4));
    expect(find.text('Find'), findsOneWidget);
    expect(find.text('Importing'), findsOneWidget);
    expect(find.textContaining('Season 2'), findsOneWidget);
    expect(find.textContaining('Season 1'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('choosing a release filters by quality and grabs', (
    tester,
  ) async {
    await pumpApp(tester, phone);
    openRelease(
      appContext(tester),
      serviceId: 'sonarr',
      targetId: 105,
      label: 'S1 E5, Breakwater',
    );
    await settle(tester);
    expect(find.text('Choose a release'), findsOneWidget);
    expect(find.text('Grab'), findsNWidgets(6));
    await tester.tap(find.textContaining('2160p').first);
    await settle(tester);
    expect(find.text('Grab'), findsNWidgets(2));
    await tester.tap(find.text('Grab').first);
    await settle(tester);
    expect(find.text('Sent to qBittorrent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });
}
