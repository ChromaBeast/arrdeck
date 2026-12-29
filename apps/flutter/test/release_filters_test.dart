import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/release_filters.dart';
import 'package:arrdeck/ui/screen_filters.dart';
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

  test('sorts by quality, from the profile or the resolution', () {
    final weighted = [
      release('a', payload: '{"qualityWeight":5}'),
      release('b', payload: '{"qualityWeight":9}'),
    ];
    expect(sortReleases(weighted, ReleaseSort.quality).first.title, 'b');
    final plain = [
      release('x.720p', quality: 'TV/HD'),
      release('x.2160p', quality: 'TV/HD'),
    ];
    expect(sortReleases(plain, ReleaseSort.quality).first.title, 'x.2160p');
  });

  test('reads source, codec, HDR, proper and size', () {
    const gb = 1 << 30;
    final list = [
      release('Owl.2024.2160p.WEB-DL.DV.HDR10.H.265-A', size: 15 * gb),
      release('Owl.2024.1080p.BluRay.PROPER.x264-B', size: 9 * gb),
      release('The.Webster.Hdrop.S01.720p.HDTV-C', size: gb),
    ];
    List<String> by(String key, String value) => [
      for (final r in filterReleases(list, {key: value}))
        r.title.substring(r.title.length - 1),
    ];
    expect(by('source', 'web'), ['A']);
    expect(by('source', 'bluray'), ['B']);
    expect(by('source', 'hdtv'), ['C']);
    expect(by('codec', 'hevc'), ['A']);
    expect(by('codec', 'avc'), ['B']);
    expect(by('range', 'hdr'), ['A']);
    expect(by('range', 'dv'), ['A']);
    expect(by('proper', 'only'), ['B']);
    expect(by('size', 'small'), ['C']);
    expect(by('size', 'medium'), ['B']);
    expect(by('size', 'large'), ['A']);
    expect(by('resolution', '1080p'), ['A', 'B', 'C']);
  });
}
