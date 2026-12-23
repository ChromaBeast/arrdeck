import 'package:arrdeck/data/content_rating.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/discover_filters.dart';
import 'package:flutter_test/flutter_test.dart';

DiscoverTitle title(
  String name, {
  DiscoverState state = DiscoverState.missing,
  String? certification,
  double? rating,
  int year = 2020,
}) => DiscoverTitle(
  kind: MediaKind.movie,
  tmdbId: name.hashCode,
  title: name,
  year: year,
  rating: rating,
  genres: const ['Drama'],
  certification: certification,
  originalLanguage: 'English',
  state: state,
);

void main() {
  test('applies the age limit and shows unrated titles', () {
    expect(withinRating('R', 'PG-13'), isFalse);
    expect(withinRating('TV-14', 'PG-13'), isTrue);
    expect(withinRating(null, 'G'), isTrue);
    expect(withinRating('NC-17', ''), isTrue);
  });

  test('filters and sorts Discover titles', () {
    final list = [
      title('b', rating: 6),
      title('a', rating: 8, state: DiscoverState.available),
      title('c', rating: 9, certification: 'R', year: 2025),
    ];
    List<String> names(DiscoverFilters f, [String limit = '']) => [
      for (final t in f.apply(list, limit)) t.title,
    ];
    expect(names(const DiscoverFilters()), ['b', 'a', 'c']);
    expect(names(const DiscoverFilters(hideOwned: true)), ['b', 'c']);
    expect(names(const DiscoverFilters(minRating: 8)), ['a', 'c']);
    expect(names(const DiscoverFilters(sinceYear: 2024)), ['c']);
    expect(names(const DiscoverFilters(sort: DiscoverSort.rating)), [
      'c',
      'a',
      'b',
    ]);
    expect(names(const DiscoverFilters(genre: 'Horror')), isEmpty);
    expect(names(const DiscoverFilters(), 'PG-13'), ['b', 'a']);
  });
}
