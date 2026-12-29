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
  int? tmdb,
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
  tmdbId: tmdb,
  qualityProfile: 'HD',
  rootFolder: '/films',
  tags: const ['kids'],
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

  test('labels a tile by why it is not complete', () {
    expect(libraryState(item('a', have: 1)), LibState.complete);
    expect(libraryState(item('a', have: 1, total: 3)), LibState.partial);
    expect(libraryState(item('a')), LibState.missing);
    expect(libraryState(item('a', status: 'announced')), LibState.unreleased);
    expect(libraryState(item('a', total: 0)), LibState.unreleased);
    expect(libraryState(item('a', monitored: false)), LibState.unmonitored);
  });

  test('narrows by profile, folder, tag, status and year', () {
    final i = item('a', year: 2020, status: 'ended');
    expect(
      const LibTags(
        profile: 'HD',
        folder: '/films',
        tag: 'kids',
        run: 'ended',
        since: '2020',
      ).matches(i),
      isTrue,
    );
    expect(const LibTags(profile: 'SD').matches(i), isFalse);
    expect(const LibTags(tag: 'x').matches(i), isFalse);
    expect(const LibTags(run: 'continuing').matches(i), isFalse);
    expect(const LibTags(since: '2021').matches(i), isFalse);
  });

  test('matches Jellyfin by id first, then by name and year', () {
    JellyfinItem jf(
      String title, {
      int? year,
      int? tmdb,
      bool played = false,
      bool favorite = false,
    }) => JellyfinItem(
      serviceId: 'jf',
      itemId: title,
      itemType: 'Movie',
      title: title,
      year: year,
      positionSecs: BigInt.zero,
      played: played,
      favorite: favorite,
      tmdbId: tmdb,
    );
    final index = JellyfinIndex([
      jf('Der Nachtfalke', tmdb: 5, played: true),
      jf('Glasswork', year: 2025, favorite: true),
      // Same name, but known to be another film.
      jf('Copper Sun', year: 2020, tmdb: 9),
    ]);
    bool m(MediaItem i, LibWatch w) => index.matches(i, w);
    final owl = item('Night Hawk', year: 2020, tmdb: 5);
    expect(m(owl, LibWatch.watched), isTrue);
    expect(m(owl, LibWatch.unwatched), isFalse);
    final glass = item('Glasswork', year: 2025, tmdb: 7);
    expect(m(glass, LibWatch.playable), isTrue);
    expect(m(glass, LibWatch.unwatched), isTrue);
    expect(m(glass, LibWatch.favorite), isTrue);
    final copper = item('Copper Sun', year: 2020, tmdb: 8);
    expect(m(copper, LibWatch.absent), isTrue);
    expect(m(copper, LibWatch.unwatched), isFalse);
    expect(m(copper, LibWatch.any), isTrue);
  });

  test('a title with nothing out yet is found under Unreleased', () {
    final i = item('a', total: 0);
    expect(matchesStatus(i, LibStatus.unreleased, const []), isTrue);
  });
}
