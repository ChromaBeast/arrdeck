import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/screen_filters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final demo = DemoBackend();

  test('filters and sorts the queue', () async {
    final all = (await demo.queue()).items;
    final series = filterQueue(all, const {'kind': 'series'});
    expect(series, isNotEmpty);
    expect(series.every((i) => i.mediaKind == MediaKind.series), isTrue);
    final bySize = filterQueue(all, const {'sort': 'size'});
    expect(bySize.length, all.length);
    for (var i = 1; i < bySize.length; i++) {
      expect(bySize[i - 1].sizeBytes >= bySize[i].sizeBytes, isTrue);
    }
    expect(filterQueue(all, const {}, 'no such download'), isEmpty);
  });

  test('filters requests and indexers', () async {
    final requests = (await demo.requests()).requests;
    expect(filterRequests(requests, const {'status': 'pending'}), isNotEmpty);
    expect(
      filterRequests(requests, const {'status': 'pending'}),
      everyElement(
        isA<MediaRequest>().having(
          (r) => r.status,
          'status',
          RequestStatus.pending,
        ),
      ),
    );
    final indexers = (await demo.indexers()).indexers;
    final off = filterIndexers(indexers, const {
      'state': 'disabled',
    }, (_) => false);
    expect(off.length, indexers.where((i) => !i.enabled).length);
  });

  test('filters releases by protocol, seeders and name', () async {
    final releases = await demo.releases('sonarr', 105);
    expect(filterReleases(releases, const {'protocol': 'usenet'}).length, 2);
    final seeded = filterReleases(releases, const {'seeders': '50'});
    expect(seeded, isNotEmpty);
    expect(seeded.any((r) => (r.seeders ?? 99) < 50), isFalse);
    expect(filterReleases(releases, const {}, 'hdr').length, 1);
  });

  test('offers only the values present', () {
    expect(anyOption('Any', ['b', null, 'a', 'b', '']), {
      '': 'Any',
      'a': 'a',
      'b': 'b',
    });
  });
}
