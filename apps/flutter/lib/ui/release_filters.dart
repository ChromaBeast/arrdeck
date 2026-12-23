import 'dart:convert';

import '../src/rust/api/models.dart';

/// Extra details the *arr or Prowlarr already sends with each release, read
/// from the raw payload.
class ReleaseMeta {
  const ReleaseMeta({
    this.languages = const [],
    this.score,
    this.leechers,
    this.group,
    this.fullSeason = false,
    this.categoryIds = const [],
    this.categoryNames = const [],
  });

  final List<String> languages, categoryNames;
  final List<int> categoryIds;
  final int? score, leechers;
  final String? group;
  final bool fullSeason;

  factory ReleaseMeta.of(Release r) {
    Object? raw;
    try {
      raw = jsonDecode(r.payload);
    } on FormatException {
      return const ReleaseMeta();
    }
    if (raw is! Map) return const ReleaseMeta();
    List<T> pick<T>(Object? list, String key) => [
      if (list is List)
        for (final x in list)
          if (x is Map && x[key] is T) x[key] as T,
    ];
    int? number(Object? v) => v is num ? v.toInt() : null;
    final group = raw['releaseGroup'];
    return ReleaseMeta(
      languages: pick<String>(raw['languages'], 'name'),
      score: number(raw['customFormatScore']),
      leechers: number(raw['leechers']),
      group: group is String && group.isNotEmpty ? group : null,
      fullSeason: raw['fullSeason'] == true,
      categoryIds: pick<int>(raw['categories'], 'id'),
      categoryNames: pick<String>(raw['categories'], 'name'),
    );
  }
}

String resolutionOf(Release r) {
  final m = RegExp(r'(2160|1080|720|480)').firstMatch(r.quality);
  return m == null ? 'Other' : '${m[1]}p';
}

const resolutionOrder = ['2160p', '1080p', '720p', '480p', 'Other'];

enum ReleaseSort {
  recommended('Recommended'),
  score('Format score'),
  seeders('Seeders'),
  largest('Largest'),
  smallest('Smallest'),
  newest('Newest'),
  title('Title');

  const ReleaseSort(this.label);
  final String label;
}

/// A sorted copy. [ReleaseSort.recommended] keeps the order the service sent.
/// Ties keep that order too.
List<Release> sortReleases(List<Release> releases, ReleaseSort sort) {
  final indexed = releases.indexed.toList();
  final scores = sort == ReleaseSort.score
      ? {for (final (i, r) in indexed) i: ReleaseMeta.of(r).score ?? 0}
      : const <int, int>{};
  int compare((int, Release) a, (int, Release) b) => switch (sort) {
    ReleaseSort.recommended => 0,
    ReleaseSort.score => scores[b.$1]!.compareTo(scores[a.$1]!),
    ReleaseSort.seeders => (b.$2.seeders ?? -1).compareTo(a.$2.seeders ?? -1),
    ReleaseSort.largest => b.$2.sizeBytes.toInt().compareTo(
      a.$2.sizeBytes.toInt(),
    ),
    ReleaseSort.smallest => a.$2.sizeBytes.toInt().compareTo(
      b.$2.sizeBytes.toInt(),
    ),
    ReleaseSort.newest => a.$2.ageHours.toInt().compareTo(
      b.$2.ageHours.toInt(),
    ),
    ReleaseSort.title => a.$2.title.toLowerCase().compareTo(
      b.$2.title.toLowerCase(),
    ),
  };
  indexed.sort((a, b) {
    final c = compare(a, b);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, r) in indexed) r];
}

enum ReleaseCategory {
  movies('Movies'),
  tv('TV'),
  music('Music'),
  other('Other'),
  adult('Adult');

  const ReleaseCategory(this.label);
  final String label;
}

/// The Newznab family of a Prowlarr result. Anything tagged adult counts as
/// adult, whatever else it is tagged.
ReleaseCategory categoryOf(Release r) {
  final meta = ReleaseMeta.of(r);
  // Without categories in the payload, the label is the category name.
  final names = [
    for (final n in meta.categoryNames.isEmpty
        ? [r.quality]
        : meta.categoryNames)
      n.toLowerCase().split('/').first,
  ];
  bool has(int family, String name) =>
      meta.categoryIds.any((id) => id >= family && id < family + 1000) ||
      names.contains(name);
  if (has(6000, 'xxx')) return ReleaseCategory.adult;
  if (has(2000, 'movies')) return ReleaseCategory.movies;
  if (has(5000, 'tv')) return ReleaseCategory.tv;
  if (has(3000, 'audio')) return ReleaseCategory.music;
  return ReleaseCategory.other;
}
