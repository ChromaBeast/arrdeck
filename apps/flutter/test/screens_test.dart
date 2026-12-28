import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/data/store.dart';
import 'package:arrdeck/screens/detail.dart';
import 'package:arrdeck/screens/discover.dart';
import 'package:arrdeck/screens/indexers.dart';
import 'package:arrdeck/screens/releases.dart';
import 'package:arrdeck/screens/requests.dart';
import 'package:arrdeck/screens/services.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/nav.dart';
import 'package:arrdeck/ui/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

class _UnavailableStore extends MemoryServiceStore {
  var available = false;

  @override
  Future<List<ServiceConfig>> load() async {
    if (!available) throw StateError('Secure storage locked');
    return super.load();
  }
}

class _DamagedStore extends MemoryServiceStore {
  @override
  Future<List<ServiceConfig>> load() async =>
      items.isEmpty ? items : throw const StoredServicesUnreadable();
}

class _StrictBackend extends DemoBackend {
  @override
  Future<void> setServices(List<ServiceConfig> s) async {
    if (s.isNotEmpty) throw StateError('invalid server address');
  }
}

const _sonarr = ServiceConfig(
  id: 'sonarr',
  kind: ServiceKind.sonarr,
  name: 'Sonarr',
  baseUrl: 'https://media.example/sonarr',
);

Future<void> scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await settle(tester);
}

void main() {
  setUpAll(loadFont);

  testWidgets('first run shows the welcome screen', (tester) async {
    await pumpApp(tester, phone, demo: false);
    expect(find.text('Connect your first server'), findsOneWidget);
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

  testWidgets('saved services stay unavailable until storage can be read', (
    tester,
  ) async {
    final store = _UnavailableStore()
      ..items = const [
        ServiceConfig(
          id: 'sonarr',
          kind: ServiceKind.sonarr,
          name: 'Sonarr',
          baseUrl: 'https://media.example/sonarr',
        ),
      ];
    await pumpApp(tester, phone, demo: false, store: store);
    expect(find.text('Couldn’t open saved services'), findsOneWidget);
    expect(find.text('Add a service'), findsNothing);

    store.available = true;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Browse Sonarr library'), findsOneWidget);
    expect(store.items.single.id, 'sonarr');
    await unmount(tester);
  });

  testWidgets('damaged saved services can be removed to start over', (
    tester,
  ) async {
    final store = _DamagedStore()..items = const [_sonarr];
    await pumpApp(tester, phone, demo: false, store: store);
    expect(find.text('Saved services can’t be read'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await tester.tap(find.text('Remove saved services'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(store.items, isNotEmpty);

    await tester.tap(find.text('Remove saved services'));
    await settle(tester);
    await tester.tap(find.text('Remove services'));
    await settle(tester);
    expect(store.items, isEmpty);
    expect(find.text('Add a service'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a saved service the backend rejects does not lock the app', (
    tester,
  ) async {
    final store = MemoryServiceStore()..items = const [_sonarr];
    await pumpApp(
      tester,
      phone,
      demo: false,
      store: store,
      backend: _StrictBackend(),
    );
    expect(find.text('Couldn’t open saved services'), findsNothing);
    expect(find.text('Saved services can’t be read'), findsNothing);
    expect(store.items.single.id, 'sonarr');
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
      expect(find.text('Downloading'), findsWidgets);
      expect(find.text('Copper Sun'), findsWidgets);
      expect(find.text('S3 E1, Kiln'), findsOneWidget);
      await scrollTo(tester, find.text('Now playing'));
      expect(find.text('Now playing'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Upcoming'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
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
    expect(find.text('8 downloads, 18.4 MB/s'), findsOneWidget);
    expect(find.text('Nightjar'), findsOneWidget);
    // Problems come first, with the reason in plain words.
    expect(
      tester.getTopLeft(find.text('Copper Sun')).dy,
      lessThan(tester.getTopLeft(find.text('The Long Static')).dy),
    );
    expect(
      find.text('Stalled at 12%, no peers are sending data'),
      findsOneWidget,
    );

    await tester.tap(find.textContaining('Problems'));
    await settle(tester);
    expect(find.text('Copper Sun'), findsOneWidget);
    expect(find.text('Nightjar'), findsNothing);
    expect(find.textContaining('Import failed'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('tapping a phone queue row opens its actions', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(1);
    await settle(tester);
    await tester.tap(find.text('Copper Sun'));
    await settle(tester);
    expect(find.text('Retry import'), findsOneWidget);
    expect(find.text('Go to series'), findsOneWidget);
    expect(find.text('Remove download'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);

    await tester.tap(find.text('Retry import'));
    await settle(tester);
    expect(find.text('Asked to import Copper Sun again'), findsOneWidget);
    expect(find.textContaining('Problems'), findsOneWidget);
    expect(find.textContaining('Import failed'), findsNothing);
    await unmount(tester);
  });

  testWidgets('pause and resume from the sheet', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(1);
    await settle(tester);
    await tester.tap(find.text('The Long Static'));
    await settle(tester);
    await tester.tap(find.text('Pause'));
    await settle(tester);
    expect(find.text('Paused The Long Static'), findsOneWidget);

    await scrollTo(tester, find.text('Paused at 72%'));
    await tester.tap(find.text('The Long Static'));
    await settle(tester);
    await tester.tap(find.text('Resume'));
    await settle(tester);
    expect(find.text('Resumed The Long Static'), findsOneWidget);
    expect(find.text('Paused at 72%'), findsNothing);
    await unmount(tester);
  });

  testWidgets('removing asks first and names what is lost', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(1);
    await settle(tester);
    await scrollTo(tester, find.text('Nightjar'));
    await tester.tap(find.text('Nightjar'));
    await settle(tester);
    await tester.tap(find.text('Remove download'));
    await settle(tester);
    expect(find.text('Remove Nightjar?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.text('Nightjar'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('overview downloads link through to the queue', (tester) async {
    await pumpApp(tester, phone);
    expect(find.text('See all 8 downloads'), findsOneWidget);
    expect(find.text('1 needs attention'), findsOneWidget);
    await tester.ensureVisible(find.text('See all 8 downloads'));
    await settle(tester);
    await tester.tap(find.text('See all 8 downloads'));
    await settle(tester);
    expect(find.text('8 downloads, 18.4 MB/s'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('overview opens the exact download that needs attention', (
    tester,
  ) async {
    await pumpApp(tester, phone);
    final item = find.text('S3 E1, Kiln');
    await tester.ensureVisible(item);
    await settle(tester);
    await tester.tap(item);
    await settle(tester);
    expect(find.text('Retry import'), findsOneWidget);
    expect(find.text('Remove download'), findsOneWidget);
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
    expect(find.byTooltip('Retry import'), findsOneWidget);
    expect(find.byTooltip('Remove download'), findsNWidgets(8));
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
    expect(find.text('24/30'), findsOneWidget);
    expect(find.text('Complete'), findsWidgets);
    await tester.tap(find.textContaining('Movies'));
    await settle(tester);
    expect(find.text('Nightjar'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('connect form saves home and remote addresses', (tester) async {
    await pumpApp(tester, phone, demo: false);
    await tester.tap(find.text('Add a service'));
    await settle(tester);
    expect(find.text('Home address (LAN)'), findsOneWidget);
    expect(find.textContaining('Remote address'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField).at(0),
      'http://192.168.1.10:8989',
    );
    await tester.enterText(
      find.byType(TextField).at(1),
      'http://box.tailnet.ts.net:8989',
    );
    await tester.enterText(find.byType(TextField).at(2), 'abc123');
    await tester.pump();
    await tester.tap(find.text('Test connection'));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Connected to Sonarr 4.0.11, 58 series via the home address'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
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
    await tester.enterText(find.byType(TextField).at(2), 'abc123');
    await tester.pump();
    await tester.tap(find.text('Test connection'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Connected to Sonarr 4.0.11, 58 series'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Test again'), findsOneWidget);

    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Connect your first server'), findsNothing);
    await unmount(tester);
  });

  testWidgets(
    'a first connection needs a valid address and accepted credentials',
    (tester) async {
      await pumpApp(tester, phone, demo: false);
      await tester.tap(find.text('Add a service'));
      await settle(tester);
      await tester.enterText(
        find.byType(TextField).at(0),
        'media.example/sonarr',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Test connection'));
      await tester.tap(find.text('Test connection'));
      await settle(tester);
      expect(
        find.textContaining('Enter a home or remote address starting with http:// or https://'),
        findsOneWidget,
      );
      expect(find.text('Save anyway'), findsNothing);

      await tester.enterText(
        find.byType(TextField).at(0),
        'https://media.example/sonarr',
      );
      await tester.enterText(find.byType(TextField).at(2), 'bad-key');
      await tester.pump();
      await tester.ensureVisible(find.text('Test connection'));
      await tester.tap(find.text('Test connection'));
      await settle(tester);
      expect(
        find.textContaining('Check the API key or sign-in details'),
        findsOneWidget,
      );
      expect(find.text('Save'), findsNothing);
      await unmount(tester);
    },
  );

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
    expect(find.byTooltip('Find'), findsOneWidget);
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

  testWidgets('overview shows pending requests and indexer health', (
    tester,
  ) async {
    await pumpApp(tester, phone);
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Quiet Orbit (2024)'),
      300,
      scrollable: scroll,
    );
    expect(find.text('Requests'), findsOneWidget);
    expect(find.text('Paper Lanterns (2023)'), findsOneWidget);
    expect(find.text('Approve'), findsNWidgets(2));
    await tester.scrollUntilVisible(
      find.text('5 of 6 indexers enabled'),
      300,
      scrollable: scroll,
    );
    expect(find.text('1 indexer paused after failures'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('requests: approve, then filter to all', (tester) async {
    await pumpApp(tester, phone);
    openPage(appContext(tester), const RequestsPage());
    await settle(tester);
    expect(find.text('2 requests waiting for approval'), findsOneWidget);
    expect(find.text('The Long Field (2022)'), findsNothing);
    await tester.tap(find.text('Approve').first);
    await settle(tester);
    expect(find.text('Approved Quiet Orbit'), findsOneWidget);
    expect(find.text('1 request waiting for approval'), findsOneWidget);
    await tester.tap(find.text('All  4', findRichText: true));
    await settle(tester);
    expect(find.text('The Long Field (2022)'), findsOneWidget);
    expect(find.text('Approved, downloading'), findsWidgets);
    expect(find.text('Available'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('discover: request a title', (tester) async {
    await pumpApp(tester, phone);
    openPage(appContext(tester), const DiscoverPage());
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'night');
    await settle(tester);
    expect(find.text('Night Ferry (2024)'), findsOneWidget);
    expect(find.text('Already available'), findsOneWidget);
    expect(find.text('Already requested'), findsOneWidget);
    expect(find.text('Request'), findsOneWidget);
    await tester.tap(find.text('Request'));
    await settle(tester);
    expect(find.text('Requested Night Ferry'), findsOneWidget);
    expect(find.text('Request'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('indexers: toggle one and test all', (tester) async {
    await pumpApp(tester, phone);
    openPage(appContext(tester), const IndexersPage());
    await settle(tester);
    expect(find.text('5 of 6 enabled, 1 failing'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.textContaining('Paused after failures'), findsOneWidget);
    await tester.tap(find.byType(Switch2).first);
    await settle(tester);
    expect(find.text('4 of 6 enabled, 1 failing'), findsOneWidget);
    await tester.tap(find.text('Test all'));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.text('1 indexer failed the test'), findsOneWidget);
    expect(find.text('Unable to connect to indexer'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('indexer search grabs a release', (tester) async {
    await pumpApp(tester, phone);
    openPage(appContext(tester), const IndexerSearchPage());
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'quiet orbit');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(find.text('Quiet.Orbit.S01E06.1080p.WEB.H264-NTb'), findsOneWidget);
    expect(find.text('Grab'), findsNWidgets(3));
    await tester.tap(find.text('Usenet  1', findRichText: true));
    await settle(tester);
    expect(find.text('Grab'), findsOneWidget);
    await tester.tap(find.text('Grab'));
    await settle(tester);
    expect(find.text('Sent to your download client'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('the + button opens search with a type switch', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(2);
    await settle(tester);
    await tester.tap(find.byKey(const Key('add-title')));
    await settle(tester);
    expect(find.text('TV'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'harbor');
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.text('Harbor Town'), findsOneWidget);
    await tester.tap(find.text('Music'));
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.text('Harbor & Hush'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'tidewater');
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.text('In library'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('search uses the selected instance of a server', (tester) async {
    final store = MemoryServiceStore()
      ..items = const [
        ServiceConfig(
          id: 'sonarr',
          kind: ServiceKind.sonarr,
          name: 'Home Sonarr',
          baseUrl: 'https://media.example/sonarr',
        ),
        ServiceConfig(
          id: 'sonarr-other',
          kind: ServiceKind.sonarr,
          name: 'Other Sonarr',
          baseUrl: 'https://media.example/other-sonarr',
        ),
      ];
    await pumpApp(tester, phone, demo: false, store: store);
    await tester.tap(find.byKey(const Key('add-title')));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'harbor town');
    await settle(tester);
    expect(find.text('Add to Home Sonarr'), findsOneWidget);

    await tester.tap(find.text('Home Sonarr'));
    await settle(tester);
    await tester.tap(find.text('Other Sonarr').last);
    await settle(tester);
    expect(find.text('Add to Other Sonarr'), findsOneWidget);
    expect(find.text('Add to Home Sonarr'), findsNothing);
    await unmount(tester);
  });

  group('discover', () {
    Future<void> openDiscover(WidgetTester tester) async {
      openPage(appContext(tester), const DiscoverHomePage());
      await settle(tester);
    }

    Future<void> openPoster(WidgetTester tester, String title) async {
      final tile = find.text(title).last;
      await tester.ensureVisible(tile);
      await settle(tester);
      await tester.tap(tile);
      await settle(tester);
    }

    testWidgets('home shows movies and shows, and opens the full page', (
      tester,
    ) async {
      await pumpApp(tester, phone);
      final section = find.byKey(const ValueKey('home-discover'));
      await scrollTo(tester, section);
      expect(find.byKey(const ValueKey('discover-row-home-movies')), findsOne);
      expect(find.byKey(const ValueKey('discover-row-home-shows')), findsOne);
      await tester.tap(find.text('See all'));
      await settle(tester);
      expect(find.byType(DiscoverHomePage), findsOneWidget);
      expect(find.text('Trending now'), findsOneWidget);
      // The hero is the first title the user doesn't have.
      expect(
        find.bySemanticsLabel(RegExp('^Featured: The Cartographer’s Daughter')),
        findsOneWidget,
      );
      expect(find.text('More info'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Popular movies'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Popular movies'), findsOneWidget);

      await openPoster(tester, 'Lowlight');
      expect(find.byType(DiscoverTitlePage), findsOneWidget);
      expect(find.text('2026 · TV show · 8.3 / 10'), findsOneWidget);
      expect(
        find.text(
          'Night-shift paramedics in a coastal city where the power fails every evening at nine.',
        ),
        findsOneWidget,
      );
      expect(find.text('Download'), findsOneWidget);
      expect(
        find.text(
          'Adds it to Sonarr, monitored, and starts searching for a release.',
        ),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('sends a title to Radarr for download', (tester) async {
      await pumpApp(tester, phone);
      await openDiscover(tester);
      await tester.scrollUntilVisible(
        find.text('Kilnfire'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await openPoster(tester, 'Kilnfire');
      await tester.tap(find.text('Download'));
      await settle(tester);
      expect(find.text('Add to Radarr'), findsOneWidget);
      expect(find.text('HD 1080p'), findsOneWidget);
      await tester.tap(find.text('Add movie'));
      await settle(tester);
      expect(find.text('Added Kilnfire to Radarr'), findsOneWidget);
      expect(find.text('Added, waiting for a release'), findsWidgets);
      expect(find.text('Download'), findsNothing);
      await tester.pump(const Duration(seconds: 5));

      // Back on Discover, the refreshed rows mark it too.
      await tester.tap(find.byTooltip('Back').first);
      await settle(tester);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Kilnfire, 2026, Added, waiting for a release$'),
        ),
        findsWidgets,
      );
      await unmount(tester);
    });

    testWidgets(
      'titles already in the library or queue are not offered again',
      (tester) async {
        await pumpApp(tester, phone);
        await openDiscover(tester);
        expect(
          find.bySemanticsLabel('Glasswork, 2025, Downloading'),
          findsOneWidget,
        );
        await openPoster(tester, 'Glasswork');
        expect(find.text('Downloading'), findsWidgets);
        expect(find.text('Download'), findsNothing);
        expect(find.text('Request'), findsNothing);
        await tester.tap(find.byTooltip('Back').first);
        await settle(tester);

        await openPoster(tester, 'Saltmarsh');
        expect(find.text('In your library'), findsWidgets);
        expect(find.text('Download'), findsNothing);
        expect(find.text('Request'), findsNothing);
        await tester.tap(find.text('Open in library'));
        await settle(tester);
        expect(find.byType(DetailPage), findsOneWidget);
        await unmount(tester);
      },
    );

    testWidgets('requests in Jellyseerr when there is no Sonarr or Radarr', (
      tester,
    ) async {
      final store = MemoryServiceStore()
        ..items = const [
          ServiceConfig(
            id: 'seerr',
            kind: ServiceKind.jellyseerr,
            name: 'Jellyseerr',
            baseUrl: 'https://media.example/seerr',
            apiKey: 'key',
          ),
        ];
      await pumpApp(tester, phone, demo: false, store: store);
      await openDiscover(tester);
      await openPoster(tester, 'Lowlight');
      expect(find.text('Sends a request to Jellyseerr.'), findsOneWidget);
      await tester.tap(find.text('Request'));
      await settle(tester);
      // A show asks which seasons first.
      await tester.tap(find.text('All seasons'));
      await settle(tester);
      expect(find.text('Requested Lowlight'), findsOneWidget);
      expect(find.text('Requested'), findsWidgets);
      expect(find.text('Request'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await unmount(tester);
    });

    testWidgets('lays out on desktop with the sidebar', (tester) async {
      await pumpApp(tester, desktop);
      await openDiscover(tester);
      expect(find.text('Trending now'), findsOneWidget);
      await openPoster(tester, 'Glasswork');
      expect(find.text('Downloading'), findsWidgets);
      expect(find.text('Open in library'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('asks for a service when nothing can be browsed', (
      tester,
    ) async {
      final store = MemoryServiceStore()
        ..items = const [
          ServiceConfig(
            id: 'lidarr',
            kind: ServiceKind.lidarr,
            name: 'Lidarr',
            baseUrl: 'https://media.example/lidarr',
          ),
        ];
      await pumpApp(tester, phone, demo: false, store: store);
      await openDiscover(tester);
      expect(find.text('Nothing to browse yet'), findsOneWidget);
      expect(find.text('Add a service'), findsOneWidget);
      await unmount(tester);
    });
  });

  testWidgets('search sits in the tab bar instead of on every screen', (
    tester,
  ) async {
    await pumpApp(tester, phone);
    for (final tab in [0, 2]) {
      ProviderScope.containerOf(appContext(tester))
          .read(tabProvider.notifier)
          .set(tab);
      await settle(tester);
      expect(
        find.text('Search the library or add something new'),
        findsNothing,
      );
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byKey(const Key('add-title')), findsOneWidget);
    }
    expect(find.text('Discover'), findsNothing, reason: 'no Discover tab');
    await unmount(tester);
  });

  testWidgets('library view options fold away until asked for', (tester) async {
    await pumpApp(tester, phone);
    ProviderScope.containerOf(appContext(tester))
        .read(tabProvider.notifier)
        .set(2);
    await settle(tester);
    expect(find.text('Sort by'), findsNothing);
    await tester.tap(find.byKey(const Key('library-options')));
    await settle(tester);
    expect(find.text('Sort by'), findsOneWidget);
    expect(find.text('Availability'), findsOneWidget);
    await unmount(tester);
  });
}
