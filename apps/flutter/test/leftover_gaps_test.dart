import 'dart:async';

import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/screens/detail.dart';
import 'package:arrdeck/screens/discover.dart';
import 'package:arrdeck/screens/indexers.dart';
import 'package:arrdeck/screens/requests.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/episode_state.dart';
import 'package:arrdeck/ui/nav.dart';
import 'package:arrdeck/ui/widgets.dart';
import 'package:arrdeck/data/content_rating.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Records what the screens ask the core for.
class _Spy extends DemoBackend {
  final searches = <(List<int>, int)>[];
  final browsed = <(DiscoverQuery, bool)>[];
  final requested = <(String?, bool)>[];
  final rated = <bool>[];

  /// Searches wait for these, in the order they were sent.
  final holds = <Completer<void>>[];

  @override
  Future<List<Release>> indexerSearch(
    String serviceId,
    String term, {
    List<int> categories = const [],
    int offset = 0,
  }) async {
    searches.add((categories, offset));
    final n = searches.length - 1;
    if (n < holds.length) await holds[n].future;
    return [
      for (var i = offset; i < (offset == 0 ? 100 : offset + 1); i++)
        Release(
          serviceId: serviceId,
          guid: 'g$i',
          indexerId: 1,
          title: 'Release ${categories.join()} $i',
          quality: 'Movies',
          sizeBytes: BigInt.one,
          ageHours: BigInt.from(i),
          indexer: 'Nyx',
          rejected: false,
          rejections: const [],
          payload: '{}',
        ),
    ];
  }

  @override
  Future<DiscoverResponse> discoverHome({bool ratings = false}) {
    rated.add(ratings);
    return super.discoverHome(ratings: ratings);
  }

  @override
  Future<List<DiscoverTitle>> discoverBrowse(
    String serviceId,
    DiscoverQuery query,
    int page, {
    bool ratings = false,
  }) {
    browsed.add((query, ratings));
    return super.discoverBrowse(serviceId, query, page, ratings: ratings);
  }

  @override
  Future<RequestOptions> requestOptions(String serviceId) async =>
      const RequestOptions(movie4K: true, series4K: false);

  @override
  Future<void> requestMedia(
    DiscoverItem item, {
    String? seasons,
    bool is4K = false,
  }) {
    requested.add((seasons, is4K));
    return super.requestMedia(item, seasons: seasons, is4K: is4K);
  }
}

void main() {
  setUpAll(loadFont);

  test('sorts episodes into the filter they belong to', () {
    final now = DateTime(2026, 6);
    Episode e({bool file = false, bool monitored = true, int days = -1}) =>
        Episode(
          id: 1,
          serviceId: 's',
          seriesId: 1,
          season: 1,
          number: 1,
          title: 'x',
          airDate: now.add(Duration(days: days)).millisecondsSinceEpoch ~/ 1000,
          hasFile: file,
          monitored: monitored,
        );
    bool m(Episode e, String? pick) => matchesEpisode(e, pick, now);
    expect(m(e(), 'missing'), isTrue);
    expect(m(e(days: 1), 'missing'), isFalse);
    expect(m(e(days: 1), 'unaired'), isTrue);
    expect(m(e(monitored: false), 'missing'), isFalse);
    expect(m(e(monitored: false), 'unmonitored'), isTrue);
    expect(m(e(file: true), 'ondisk'), isTrue);
    expect(m(e(), null), isTrue);
  });

  testWidgets('indexer search narrows by category and loads more', (
    tester,
  ) async {
    final spy = _Spy();
    await pumpApp(tester, phone, backend: spy);
    openPage(appContext(tester), const IndexerSearchPage());
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'owl');
    spy.holds.addAll([Completer(), Completer()]);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    // Changing the scope repeats a search that is still running.
    await tester.tap(find.text('Everything'));
    await settle(tester);
    await tester.tap(find.text('Movies').last);
    await settle(tester);
    expect(spy.searches.length, 2);
    // The first answer comes last, and must not replace the newer one.
    spy.holds[1].complete();
    await settle(tester);
    spy.holds[0].complete();
    await settle(tester);
    expect(find.text('Release 2000 0'), findsOneWidget);
    expect(find.text('Release  0'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Load more'),
      3000,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Load more'));
    await settle(tester);
    expect(spy.searches.map((s) => '$s'), [
      '([], 0)',
      '([2000], 0)',
      '([2000], 100)',
    ]);
    await unmount(tester);
  });

  testWidgets('Discover filters search the whole catalogue', (tester) async {
    final spy = _Spy();
    await pumpApp(tester, phone, backend: spy);
    openPage(appContext(tester), const DiscoverHomePage());
    await settle(tester);
    expect(spy.browsed, isEmpty);
    await tester.tap(find.text('Filters'));
    await settle(tester);
    await tester.tap(find.text('Any score'));
    await settle(tester);
    await tester.tap(find.text('7 and up').last);
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('All matching TV shows'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(spy.browsed.map((b) => b.$1.minRating), everyElement(7));
    expect(spy.browsed.map((b) => b.$1.kind).toSet(), {
      MediaKind.movie,
      MediaKind.series,
    });
    await unmount(tester);
  });

  testWidgets('recently added sits below the downloads', (tester) async {
    // Tall enough to lay out both.
    await pumpApp(tester, const Size(390, 3000));
    expect(
      tester.getTopLeft(find.text('Recently added')).dy,
      greaterThan(tester.getTopLeft(find.text('Downloading').first).dy),
    );
    await unmount(tester);
  });

  testWidgets('an age limit asks for age ratings', (tester) async {
    final spy = _Spy();
    await pumpApp(tester, phone, backend: spy);
    final container = ProviderScope.containerOf(appContext(tester));
    openPage(appContext(tester), const DiscoverHomePage());
    await settle(tester);
    expect(spy.rated, everyElement(isFalse));
    await container.read(maxRatingProvider.notifier).set('PG');
    await settle(tester);
    expect(spy.rated.last, isTrue);
    await container.read(maxRatingProvider.notifier).set('');
    await unmount(tester);
  });

  testWidgets('a movie can be requested in 4K where the server takes it', (
    tester,
  ) async {
    final spy = _Spy();
    await pumpApp(tester, phone, backend: spy);
    openPage(appContext(tester), const DiscoverPage());
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'night');
    await settle(tester);
    await tester.tap(find.text('Request'));
    await settle(tester);
    await tester.tap(find.byType(Switch2));
    await settle(tester);
    await tester.tap(find.text('Request movie'));
    await settle(tester);
    expect(spy.requested, [(null, true)]);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('episodes can be narrowed to the missing ones', (tester) async {
    final backend = DemoBackend();
    await pumpApp(tester, phone, backend: backend);
    final item = (await backend.library(MediaKind.series)).items
        .firstWhere((i) => i.title == 'Harbor Lights');
    openPage(appContext(tester), DetailPage(item: item));
    await settle(tester);
    expect(find.text('On disk'), findsWidgets);
    await tester.ensureVisible(find.text('Filters'));
    await tester.tap(find.text('Filters'));
    await settle(tester);
    await tester.tap(find.text('All episodes'));
    await settle(tester);
    await tester.tap(find.text('Missing').last);
    await settle(tester);
    expect(find.text('On disk'), findsNothing);
    expect(find.text('Breakwater'), findsOneWidget);
    await unmount(tester);
  });
}
