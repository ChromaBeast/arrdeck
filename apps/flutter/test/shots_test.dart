// Renders every screen to PNGs for visual comparison with Figma.
// Run: SHOTS_DIR=/some/dir flutter test test/shots_test.dart
import 'dart:io';

import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/screens/detail.dart';
import 'package:arrdeck/screens/discover.dart';
import 'package:arrdeck/screens/indexers.dart';
import 'package:arrdeck/screens/remote.dart';
import 'package:arrdeck/screens/releases.dart';
import 'package:arrdeck/screens/requests.dart';
import 'package:arrdeck/screens/search.dart';
import 'package:arrdeck/screens/services.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/nav.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Navigator, NavigatorState, Scrollable;

import 'harness.dart';

void main() {
  final enabled = Platform.environment['SHOTS_DIR'] != null;
  setUpAll(loadFont);

  for (final (label, size) in [('m', phone), ('d', desktop)]) {
    testWidgets('$label tabs', (tester) async {
      await pumpApp(tester, size);
      final container = ProviderScope.containerOf(appContext(tester));
      for (final (i, n) in [
        'overview',
        'queue',
        'library',
        'calendar',
        'discover',
      ].indexed) {
        container.read(tabProvider.notifier).set(i);
        await settle(tester);
        await shot(tester, '$label-$n');
      }
      await unmount(tester);
    }, skip: !enabled);

    testWidgets('$label discover title', (tester) async {
      await pumpApp(tester, size);
      final container = ProviderScope.containerOf(appContext(tester));
      container.read(tabProvider.notifier).set(4);
      final rows = await container.read(discoverProvider.future);
      openDiscoverTitle(appContext(tester), rows.rows.first.items.first);
      await settle(tester);
      await shot(tester, '$label-discover-title');
      await unmount(tester);
    }, skip: !enabled);

    testWidgets('$label queue actions', (tester) async {
      await pumpApp(tester, size);
      ProviderScope.containerOf(appContext(tester))
          .read(tabProvider.notifier)
          .set(1);
      await settle(tester);
      if (label == 'm') {
        await tester.tap(find.text('Copper Sun'));
        await settle(tester);
        await shot(tester, '$label-queue-sheet');
      } else {
        await tester.scrollUntilVisible(
          find.text('Saltmarsh'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await settle(tester);
        await shot(tester, '$label-queue-bottom');
      }
      await unmount(tester);
    }, skip: !enabled);

    testWidgets('$label pushed screens', (tester) async {
      await pumpApp(tester, size);
      final container = ProviderScope.containerOf(appContext(tester));
      final lib = await tester.runAsync(
        () => container.read(backendProvider).library(MediaKind.series),
      );
      final harbor = lib!.items.firstWhere((i) => i.title == 'Harbor Lights');
      Future<void> push(String name, void Function(dynamic ctx) go) async {
        go(appContext(tester));
        await settle(tester);
        await shot(tester, '$label-$name');
        // Back to the shell.
        final nav = isWide(appContext(tester))
            ? shellNavKey.currentState!
            : tester.state<NavigatorState>(find.byType(Navigator).first);
        nav.popUntil((r) => r.isFirst);
        await settle(tester);
      }

      await push('services', (c) => openPage(c, const ServicesPage()));
      await push('detail', (c) => openPage(c, DetailPage(item: harbor)));
      await push(
        'release',
        (c) => openRelease(
          c,
          serviceId: 'sonarr',
          targetId: 105,
          label: 'S1 E5, Breakwater',
        ),
      );
      await push(
        'remote',
        (c) => openPage(c, const RemotePage(sessionId: 's1', serviceId: 'jf')),
      );
      await push(
        'search',
        (c) => openPage(c, const SearchPage(kind: MediaKind.series)),
      );
      await push('requests', (c) => openPage(c, const RequestsPage()));
      await push('discover', (c) => openPage(c, const DiscoverPage()));
      await push('indexers', (c) => openPage(c, const IndexersPage()));
      await push(
        'indexer-search',
        (c) => openPage(c, const IndexerSearchPage()),
      );
      await unmount(tester);
    }, skip: !enabled);
  }
}
