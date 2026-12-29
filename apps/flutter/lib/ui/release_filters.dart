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
    this.formats = const [],
    this.qualityWeight,
    this.categoryIds = const [],
    this.categoryNames = const [],
  });

  final List<String> languages, categoryNames, formats;
  final List<int> categoryIds;
  final int? score, leechers, qualityWeight;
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
      formats: pick<String>(raw['customFormats'], 'name'),
      qualityWeight: number(raw['qualityWeight']),
      categoryIds: pick<int>(raw['categories'], 'id'),
      categoryNames: pick<String>(raw['categories'], 'name'),
    );
  }
}

String resolutionOf(Release r) {
  // Prowlarr's quality is a category, so fall back to the release name.
  final m =
      RegExp(r'(2160|1080|720|480)').firstMatch(r.quality) ??
      RegExp(
        r'\b(2160|1080|720|480)[pi]\b',
        caseSensitive: false,
      ).firstMatch(r.title);
  return m == null ? 'Other' : '${m[1]}p';
}

/// Tags read from the release name, by filter value.
final releaseSources = {
  'web': ('WEB', _tag(r'web(-?(dl|rip))?')),
  'bluray': ('Blu-ray', _tag(r'(blu-?ray|bdrip|brrip|bdremux)')),
  'remux': ('Remux', _tag(r'(bd)?remux')),
  'hdtv': ('HDTV', _tag(r'(hdtv|pdtv)')),
  'dvd': ('DVD', _tag(r'dvd(rip|r|5|9)?')),
};
final releaseCodecs = {
  'hevc': ('HEVC / x265', _tag(r'(hevc|[xh][ .]?265)')),
  'avc': ('AVC / x264', _tag(r'(avc|[xh][ .]?264)')),
  'av1': ('AV1', _tag('av1')),
};
final releaseRanges = {
  'hdr': ('HDR', _tag(r'hdr(10)?(\+|p|plus)?')),
  'dv': ('Dolby Vision', _tag(r'(dv|dovi|dolby[ .]?vision)')),
};
final properTag = _tag(r'(proper|repack|rerip)\d?');

RegExp _tag(String pattern) =>
    RegExp('(?<![a-z0-9])$pattern(?![a-z0-9])', caseSensitive: false);

/// Size ranges in GB, by filter value.
const releaseSizes = {
  'small': ('Under 2 GB', 0, 2),
  'medium': ('2 to 10 GB', 2, 10),
  'large': ('10 to 30 GB', 10, 30),
  'huge': ('Over 30 GB', 30, 1 << 20),
};

const resolutionOrder = ['2160p', '1080p', '720p', '480p', 'Other'];

enum ReleaseSort {
  recommended('Recommended'),
  quality('Quality'),
  score('Format score'),
  seeders('Seeders'),
  largest('Largest'),
  smallest('Smallest'),
  newest('Newest'),
  indexer('Indexer'),
  title('Title');

  const ReleaseSort(this.label);
  final String label;
}

/// A sorted copy. [ReleaseSort.recommended] keeps the order the service sent.
/// Ties keep that order too.
List<Release> sortReleases(List<Release> releases, ReleaseSort sort) {
  final indexed = releases.indexed.toList();
  final scores = switch (sort) {
    ReleaseSort.score => {
      for (final (i, r) in indexed) i: ReleaseMeta.of(r).score ?? 0,
    },
    // Without the profile's own order, by resolution.
    ReleaseSort.quality => {
      for (final (i, r) in indexed)
        i:
            ReleaseMeta.of(r).qualityWeight ??
            -resolutionOrder.indexOf(resolutionOf(r)),
    },
    _ => const <int, int>{},
  };
  int compare((int, Release) a, (int, Release) b) => switch (sort) {
    ReleaseSort.recommended => 0,
    ReleaseSort.quality ||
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
    ReleaseSort.indexer => a.$2.indexer.toLowerCase().compareTo(
      b.$2.indexer.toLowerCase(),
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
    for (final n
        in meta.categoryNames.isEmpty ? [r.quality] : meta.categoryNames)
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
