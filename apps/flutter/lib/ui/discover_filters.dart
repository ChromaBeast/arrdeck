import '../data/content_rating.dart';
import '../src/rust/api/models.dart';

enum DiscoverSort {
  standard('As listed'),
  rating('Rating'),
  newest('Release date'),
  title('Title');

  const DiscoverSort(this.label);
  final String label;
}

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
    switch (sort) {
      case DiscoverSort.standard:
        break;
      case DiscoverSort.rating:
        out.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
      case DiscoverSort.newest:
        String date(DiscoverTitle t) => t.releaseDate ?? '${t.year ?? 0}';
        out.sort((a, b) => date(b).compareTo(date(a)));
      case DiscoverSort.title:
        out.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    }
    return out;
  }
}
