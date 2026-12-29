import '../data/content_rating.dart';
import '../src/rust/api/models.dart';

enum DiscoverSort {
  standard('As listed'),
  popularity('Popularity'),
  rating('Rating'),
  newest('Release date'),
  title('Title');

  const DiscoverSort(this.label);
  final String label;
}

/// TMDB's genres, so any of them can be picked, not only those on screen.
const discoverGenres = [
  'Action',
  'Action & Adventure',
  'Adventure',
  'Animation',
  'Comedy',
  'Crime',
  'Documentary',
  'Drama',
  'Family',
  'Fantasy',
  'History',
  'Horror',
  'Kids',
  'Music',
  'Mystery',
  'News',
  'Reality',
  'Romance',
  'Sci-Fi & Fantasy',
  'Science Fiction',
  'Soap',
  'TV Movie',
  'Talk',
  'Thriller',
  'War',
  'War & Politics',
  'Western',
];

/// The languages the core has names for.
const discoverLanguages = [
  'Arabic',
  'Chinese',
  'Danish',
  'Dutch',
  'English',
  'French',
  'German',
  'Hindi',
  'Italian',
  'Japanese',
  'Korean',
  'Norwegian',
  'Polish',
  'Portuguese',
  'Russian',
  'Spanish',
  'Swedish',
  'Tamil',
  'Telugu',
  'Thai',
  'Turkish',
];

class DiscoverFilters {
  const DiscoverFilters({
    this.hideOwned = false,
    this.kind,
    this.genre = '',
    this.language = '',
    this.minRating = 0,
    this.sinceYear = 0,
    this.sort = DiscoverSort.standard,
  });

  /// Leaves out what's in the library, requested or downloading.
  final bool hideOwned;
  final MediaKind? kind;
  final String genre, language;
  final int minRating, sinceYear;
  final DiscoverSort sort;

  bool get isDefault =>
      !hideOwned &&
      kind == null &&
      genre.isEmpty &&
      language.isEmpty &&
      minRating == 0 &&
      sinceYear == 0 &&
      sort == DiscoverSort.standard;

  /// Set to something Jellyseerr can search its whole catalogue for, rather than
  /// only narrowing the rows on screen.
  bool get isSearch =>
      genre.isNotEmpty ||
      language.isNotEmpty ||
      minRating > 0 ||
      sinceYear > 0 ||
      sort != DiscoverSort.standard;

  DiscoverQuery queryFor(MediaKind kind) => DiscoverQuery(
    kind: kind,
    genre: genre,
    language: language,
    minRating: minRating,
    sinceYear: sinceYear,
    sort: sort.name,
  );

  DiscoverFilters copyWith({
    bool? hideOwned,
    (MediaKind?,)? kind,
    String? genre,
    String? language,
    int? minRating,
    int? sinceYear,
    DiscoverSort? sort,
  }) => DiscoverFilters(
    hideOwned: hideOwned ?? this.hideOwned,
    kind: kind == null ? this.kind : kind.$1,
    genre: genre ?? this.genre,
    language: language ?? this.language,
    minRating: minRating ?? this.minRating,
    sinceYear: sinceYear ?? this.sinceYear,
    sort: sort ?? this.sort,
  );

  List<DiscoverTitle> apply(List<DiscoverTitle> items, String maxRating) {
    final out = [
      for (final t in items)
        if ((!hideOwned || t.state == DiscoverState.missing) &&
            (kind == null || t.kind == kind) &&
            (genre.isEmpty || t.genres.contains(genre)) &&
            (language.isEmpty || t.originalLanguage == language) &&
            (minRating == 0 || (t.rating ?? 0) >= minRating) &&
            (sinceYear == 0 || (t.year ?? 0) >= sinceYear) &&
            withinRating(t.certification, maxRating))
          t,
    ];
    String date(DiscoverTitle t) => t.releaseDate ?? '${t.year ?? 0}';
    final int Function(DiscoverTitle, DiscoverTitle)? compare = switch (sort) {
      DiscoverSort.standard => null,
      DiscoverSort.popularity => (a, b) => (b.popularity ?? 0).compareTo(
        a.popularity ?? 0,
      ),
      DiscoverSort.rating => (a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0),
      DiscoverSort.newest => (a, b) => date(b).compareTo(date(a)),
      DiscoverSort.title => (a, b) => a.title.toLowerCase().compareTo(
        b.title.toLowerCase(),
      ),
    };
    if (compare == null) return out;
    // Ties keep the listed order.
    final indexed = out.indexed.toList()
      ..sort((a, b) {
        final c = compare(a.$2, b.$2);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return [for (final (_, t) in indexed) t];
  }
}
