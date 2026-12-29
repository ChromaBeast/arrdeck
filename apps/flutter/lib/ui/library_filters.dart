import '../src/rust/api/models.dart';

enum LibSort {
  title('Title'),
  added('Date added'),
  completion('Completion'),
  year('Year'),
  size('Size on disk'),
  missing('Missing count'),
  rating('Rating'),
  release('Release date');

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
    // Sonarr only counts episodes that have aired.
    (i.totalCount == 0 ||
        const {
          'tba',
          'announced',
          'incinemas',
          'upcoming',
        }.contains(i.status.toLowerCase()));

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
    LibSort.release => (b.releaseDate ?? 0).compareTo(a.releaseDate ?? 0),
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
  const LibTags({
    this.genre = '',
    this.certification = '',
    this.language = '',
    this.profile = '',
    this.folder = '',
    this.tag = '',
    this.run = '',
    this.since = '',
  });
  final String genre, certification, language, profile, folder, tag;

  /// "continuing" or "ended", for shows and artists.
  final String run;

  /// Earliest year.
  final String since;

  bool get isEmpty =>
      genre.isEmpty &&
      certification.isEmpty &&
      language.isEmpty &&
      profile.isEmpty &&
      folder.isEmpty &&
      tag.isEmpty &&
      run.isEmpty &&
      since.isEmpty;

  bool matches(MediaItem i) =>
      (genre.isEmpty || i.genres.contains(genre)) &&
      (certification.isEmpty || i.certification == certification) &&
      (language.isEmpty || i.originalLanguage == language) &&
      (profile.isEmpty || i.qualityProfile == profile) &&
      (folder.isEmpty || i.rootFolder == folder) &&
      (tag.isEmpty || i.tags.contains(tag)) &&
      (run.isEmpty || i.status.toLowerCase() == run) &&
      (since.isEmpty || (i.year ?? 0) >= int.parse(since));

  LibTags copyWith({
    String? genre,
    String? certification,
    String? language,
    String? profile,
    String? folder,
    String? tag,
    String? run,
    String? since,
  }) => LibTags(
    genre: genre ?? this.genre,
    certification: certification ?? this.certification,
    language: language ?? this.language,
    profile: profile ?? this.profile,
    folder: folder ?? this.folder,
    tag: tag ?? this.tag,
    run: run ?? this.run,
    since: since ?? this.since,
  );
}

/// What a library tile says about a title that isn't all there.
enum LibState {
  complete,
  partial,
  downloading,
  missing,
  unreleased,
  unmonitored,
}

LibState libraryState(MediaItem i, [List<QueueItem> queue = const []]) =>
    _isComplete(i)
    ? LibState.complete
    : isDownloading(i, queue)
    ? LibState.downloading
    : i.haveCount > 0
    ? LibState.partial
    : !i.monitored
    ? LibState.unmonitored
    : _isUnreleased(i)
    ? LibState.unreleased
    : LibState.missing;

enum LibWatch {
  any('Any'),
  playable('In Jellyfin'),
  absent('Not in Jellyfin'),
  watched('Watched'),
  unwatched('Not watched'),
  favorite('Favourites');

  const LibWatch(this.label);
  final String label;
}

/// Finds library titles in Jellyfin by database id, or by name and year for
/// titles Jellyfin has no ids for.
class JellyfinIndex {
  JellyfinIndex(Iterable<JellyfinItem> items) {
    for (final j in items) {
      final keys = [
        if (j.tmdbId != null) 'tmdb:${j.tmdbId}',
        if (j.tvdbId != null) 'tvdb:${j.tvdbId}',
      ];
      for (final k in keys.isEmpty ? [_name(j.title, j.year)] : keys) {
        (_by[k] ??= []).add(j);
      }
    }
  }
  final _by = <String, List<JellyfinItem>>{};

  static String _name(String title, int? year) =>
      'name:${title.toLowerCase().trim()}:$year';

  /// The title's copies, across servers.
  Set<JellyfinItem> find(MediaItem i) => {
    if (i.tmdbId != null) ...?_by['tmdb:${i.tmdbId}'],
    if (i.tvdbId != null) ...?_by['tvdb:${i.tvdbId}'],
    if (i.year != null) ...?_by[_name(i.title, i.year)],
  };

  bool matches(MediaItem i, LibWatch watch) {
    if (watch == LibWatch.any) return true;
    final found = find(i);
    return switch (watch) {
      LibWatch.any => true,
      LibWatch.playable => found.isNotEmpty,
      LibWatch.absent => found.isEmpty,
      LibWatch.watched => found.any((j) => j.played),
      LibWatch.unwatched => found.isNotEmpty && !found.any((j) => j.played),
      LibWatch.favorite => found.any((j) => j.favorite),
    };
  }
}
