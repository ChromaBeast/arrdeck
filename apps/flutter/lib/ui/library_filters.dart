import '../src/rust/api/models.dart';

enum LibSort {
  title('Title'),
  added('Date added'),
  completion('Completion'),
  year('Year'),
  size('Size on disk'),
  missing('Missing count'),
  rating('Rating');

  const LibSort(this.label);
  final String label;
}

enum LibStatus {
  all('All titles'),
  complete('Complete'),
  partial('Partly on disk'),
  missing('Missing'),
  downloading('Downloading'),
  unreleased('Unreleased'),
  unmonitored('Unmonitored');

  const LibStatus(this.label);
  final String label;
}

bool isDownloading(MediaItem item, List<QueueItem> queue) => queue.any(
  (q) =>
      // Downloading, stalled, checking or importing.
      q.status.index <= QueueStatus.importing.index &&
      q.arrLink?.serviceId == item.serviceId &&
      q.arrLink?.mediaId == item.nativeId,
);

bool _isComplete(MediaItem i) =>
    i.totalCount > 0 && i.haveCount >= i.totalCount;

bool _isUnreleased(MediaItem i) =>
    i.haveCount == 0 &&
    const {
      'tba',
      'announced',
      'incinemas',
      'upcoming',
    }.contains(i.status.toLowerCase());

int _missingCount(MediaItem i) =>
    !i.monitored || _isUnreleased(i) || i.haveCount >= i.totalCount
    ? 0
    : i.totalCount - i.haveCount;

bool matchesStatus(MediaItem i, LibStatus status, List<QueueItem> queue) =>
    switch (status) {
      LibStatus.all => true,
      LibStatus.complete => _isComplete(i),
      LibStatus.partial => i.haveCount > 0 && i.haveCount < i.totalCount,
      // Nothing on disk, though it's wanted and out.
      LibStatus.missing => i.haveCount == 0 && _missingCount(i) > 0,
      LibStatus.downloading => isDownloading(i, queue),
      LibStatus.unreleased => _isUnreleased(i),
      LibStatus.unmonitored => !i.monitored,
    };

bool matchesSearch(MediaItem i, String term) =>
    i.title.toLowerCase().contains(term.trim().toLowerCase());

/// Sorts in place. [items] arrive in title order, which also breaks ties.
/// Each sort starts with what you'd look for first; [reversed] flips it.
void sortLibrary(List<MediaItem> items, LibSort sort, {bool reversed = false}) {
  final order = {for (final (i, m) in items.indexed) m.id: i};
  int compare(MediaItem a, MediaItem b) => switch (sort) {
    LibSort.title => a.sortTitle.compareTo(b.sortTitle),
    LibSort.added => (b.addedAt ?? 0).compareTo(a.addedAt ?? 0),
    LibSort.completion => a.completion.compareTo(b.completion),
    LibSort.year => (b.year ?? 0).compareTo(a.year ?? 0),
    LibSort.size => b.sizeOnDisk.toInt().compareTo(a.sizeOnDisk.toInt()),
    LibSort.missing => _missingCount(b).compareTo(_missingCount(a)),
    LibSort.rating => (b.rating ?? 0).compareTo(a.rating ?? 0),
  };
  items.sort((a, b) {
    final c = compare(a, b);
    final result = c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
    return reversed ? -result : result;
  });
}

/// Narrowing by what the *arr knows about a title. Empty means any.
class LibTags {
  const LibTags({this.genre = '', this.certification = '', this.language = ''});
  final String genre, certification, language;

  bool get isEmpty =>
      genre.isEmpty && certification.isEmpty && language.isEmpty;

  bool matches(MediaItem i) =>
      (genre.isEmpty || i.genres.contains(genre)) &&
      (certification.isEmpty || i.certification == certification) &&
      (language.isEmpty || i.originalLanguage == language);

  LibTags copyWith({String? genre, String? certification, String? language}) =>
      LibTags(
        genre: genre ?? this.genre,
        certification: certification ?? this.certification,
        language: language ?? this.language,
      );
}
