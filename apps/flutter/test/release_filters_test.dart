import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/release_filters.dart';
import 'package:flutter_test/flutter_test.dart';

Release release(
  String title, {
  String quality = 'WEB-DL 1080p',
  int size = 1,
  int? seeders,
  int age = 1,
  String payload = '{}',
}) => Release(
  serviceId: 's',
  guid: title,
  indexerId: 1,
  title: title,
  quality: quality,
  sizeBytes: BigInt.from(size),
  protocol: TransferProtocol.torrent,
  seeders: seeders,
  ageHours: BigInt.from(age),
  indexer: 'i',
  rejected: false,
  rejections: const [],
  payload: payload,
);

void main() {
  test('reads the extra release details from the payload', () {
    final meta = ReleaseMeta.of(
      release(
        'a',
        payload:
            '{"languages":[{"id":1,"name":"English"}],"customFormatScore":-5,'
            '"leechers":3,"releaseGroup":"GRP","fullSeason":true}',
      ),
    );
    expect(meta.languages, ['English']);
    expect(meta.score, -5);
    expect(meta.leechers, 3);
    expect(meta.group, 'GRP');
    expect(meta.fullSeason, isTrue);
    expect(ReleaseMeta.of(release('b', payload: 'nope')).score, isNull);
  });

  test('finds 480p', () {
    expect(resolutionOf(release('a', quality: 'WEBDL-480p')), '480p');
    expect(resolutionOrder, contains('480p'));
  });

  test('sorts and keeps the service order for ties', () {
    final list = [
      release('b', size: 2, seeders: 5, age: 3),
      release('a', size: 3, age: 1, payload: '{"customFormatScore":10}'),
      release('c', size: 1, seeders: 5, age: 2),
    ];
    List<String> titles(ReleaseSort sort) => [
      for (final r in sortReleases(list, sort)) r.title,
    ];
    expect(titles(ReleaseSort.recommended), ['b', 'a', 'c']);
    expect(titles(ReleaseSort.score), ['a', 'b', 'c']);
    expect(titles(ReleaseSort.seeders), ['b', 'c', 'a']);
    expect(titles(ReleaseSort.largest), ['a', 'b', 'c']);
    expect(titles(ReleaseSort.smallest), ['c', 'b', 'a']);
    expect(titles(ReleaseSort.newest), ['a', 'c', 'b']);
    expect(titles(ReleaseSort.title), ['a', 'b', 'c']);
  });

  test('groups Prowlarr categories and spots adult ones', () {
    ReleaseCategory of(String payload, [String label = '']) =>
        categoryOf(release('a', quality: label, payload: payload));
    expect(of('{"categories":[{"id":2040}]}'), ReleaseCategory.movies);
    expect(of('{"categories":[{"id":5030}]}'), ReleaseCategory.tv);
    expect(of('{"categories":[{"id":3010}]}'), ReleaseCategory.music);
    expect(
      of('{"categories":[{"id":2000},{"id":6040}]}'),
      ReleaseCategory.adult,
    );
    expect(of('{}', 'TV/HD'), ReleaseCategory.tv);
    expect(of('{}', 'XXX/x264'), ReleaseCategory.adult);
    expect(of('{}', 'Books'), ReleaseCategory.other);
  });
}
