import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/library_filters.dart';
import 'package:flutter_test/flutter_test.dart';

MediaItem item(
  String title, {
  int have = 0,
  int total = 1,
  int? year,
  bool monitored = true,
  String status = 'released',
}) => MediaItem(
  id: title,
  serviceId: 's',
  nativeId: title.length,
  kind: MediaKind.movie,
  title: title,
  sortTitle: title,
  year: year,
  monitored: monitored,
  status: status,
  sizeOnDisk: BigInt.zero,
  completion: total == 0 ? 0 : have / total,
  haveCount: have,
  totalCount: total,
  genres: const ['Drama'],
  certification: 'PG',
  originalLanguage: 'English',
);

void main() {
  test('tells availability states apart', () {
    bool m(MediaItem i, LibStatus s) => matchesStatus(i, s, const []);
    expect(m(item('a', have: 1), LibStatus.complete), isTrue);
    expect(m(item('a', have: 1, total: 3), LibStatus.partial), isTrue);
    expect(m(item('a'), LibStatus.missing), isTrue);
    expect(m(item('a', monitored: false), LibStatus.missing), isFalse);
    expect(m(item('a', monitored: false), LibStatus.unmonitored), isTrue);
    expect(m(item('a', status: 'announced'), LibStatus.missing), isFalse);
    expect(m(item('a', status: 'inCinemas'), LibStatus.unreleased), isTrue);
  });

  test('narrows by genre, rating and language', () {
    final i = item('a');
    expect(const LibTags(genre: 'Drama').matches(i), isTrue);
    expect(const LibTags(certification: 'PG').matches(i), isTrue);
    expect(const LibTags(language: 'English').matches(i), isTrue);
    expect(const LibTags(certification: 'R').matches(i), isFalse);
    expect(const LibTags(language: 'French').matches(i), isFalse);
  });

  test('counts only active queue rows for this title as downloading', () {
    final movie = item('abc');
    QueueItem row(
      QueueStatus status, {
      String service = 's',
      int mediaId = 3,
    }) => QueueItem(
      id: 'q',
      serviceId: service,
      title: 'abc',
      status: status,
      progress: 0,
      sizeBytes: BigInt.zero,
      remainingBytes: BigInt.zero,
      arrLink: ArrLink(serviceId: service, queueId: 1, mediaId: mediaId),
    );
    bool m(QueueItem q) => matchesStatus(movie, LibStatus.downloading, [q]);
    expect(m(row(QueueStatus.downloading)), isTrue);
    expect(m(row(QueueStatus.importing)), isTrue);
    expect(m(row(QueueStatus.stalled)), isTrue);
    expect(m(row(QueueStatus.checking)), isTrue);
    expect(m(row(QueueStatus.paused)), isFalse);
    expect(m(row(QueueStatus.failed)), isFalse);
    expect(m(row(QueueStatus.completed)), isFalse);
    expect(m(row(QueueStatus.downloading, service: 'other')), isFalse);
    expect(m(row(QueueStatus.downloading, mediaId: 9)), isFalse);
  });

  test('searches titles', () {
    expect(matchesSearch(item('Harbor Lights'), ' lights '), isTrue);
    expect(matchesSearch(item('Harbor Lights'), 'town'), isFalse);
  });

  test('sorts and reverses', () {
    final list = [
      item('a', year: 2001),
      item('b', year: 2024),
      item('c', year: 2001),
    ];
    sortLibrary(list, LibSort.year);
    expect(list.map((i) => i.title), ['b', 'a', 'c']);
    sortLibrary(list, LibSort.title, reversed: true);
    expect(list.map((i) => i.title), ['c', 'b', 'a']);
  });
}
