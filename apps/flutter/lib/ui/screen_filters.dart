import '../src/rust/api/models.dart';
import 'filter_panel.dart';
import 'release_filters.dart';

/// Sorts a copy, keeping the incoming order for ties.
List<T> _stable<T>(List<T> items, int Function(T, T)? compare) {
  if (compare == null) return items;
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final c = compare(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, v) in indexed) v];
}

int _text(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

bool _has(String text, String term) =>
    text.toLowerCase().contains(term.trim().toLowerCase());

List<QueueItem> filterQueue(
  List<QueueItem> items,
  Map<String, String> picks, [
  String term = '',
]) => _stable(
  [
    for (final i in items)
      if ((picks['kind'] == null || i.mediaKind?.name == picks['kind']) &&
          (picks['protocol'] == null ||
              i.transferProtocol?.name == picks['protocol']) &&
          (picks['status'] == null || i.status.name == picks['status']) &&
          (picks['client'] == null || i.clientName == picks['client']) &&
          _has('${i.title} ${i.subtitle ?? ''} ${i.releaseName ?? ''}', term))
        i,
  ],
  switch (picks['sort']) {
    'progress' => (a, b) => b.progress.compareTo(a.progress),
    'speed' => (a, b) => (b.speedBps?.toInt() ?? 0).compareTo(
      a.speedBps?.toInt() ?? 0,
    ),
    'eta' => (a, b) => (a.etaSeconds?.toInt() ?? 1 << 40).compareTo(
      b.etaSeconds?.toInt() ?? 1 << 40,
    ),
    'added' => (a, b) => (b.addedAt ?? 0).compareTo(a.addedAt ?? 0),
    'size' => (a, b) => b.sizeBytes.toInt().compareTo(a.sizeBytes.toInt()),
    'title' => (a, b) => _text(a.title, b.title),
    _ => null,
  },
);

List<MediaRequest> filterRequests(
  List<MediaRequest> items,
  Map<String, String> picks,
) => _stable(
  [
    for (final r in items)
      if ((picks['status'] == null || r.status.name == picks['status']) &&
          (picks['availability'] == null ||
              r.availability.name == picks['availability']) &&
          (picks['kind'] == null || r.kind.name == picks['kind']) &&
          (picks['quality'] == null || r.is4K == (picks['quality'] == '4k')) &&
          (picks['by'] == null || r.requestedBy == picks['by']))
        r,
  ],
  switch (picks['sort']) {
    'oldest' => (a, b) => (a.requestedAt ?? 0).compareTo(b.requestedAt ?? 0),
    'title' => (a, b) => _text(a.title, b.title),
    'status' => (a, b) => a.status.index.compareTo(b.status.index),
    'availability' => (a, b) => b.availability.index.compareTo(
      a.availability.index,
    ),
    _ => null,
  },
);

List<CalendarEntry> filterCalendar(
  List<CalendarEntry> items,
  Map<String, String> picks,
) => [
  for (final e in items)
    if ((picks['status'] == null ||
            e.hasFile == (picks['status'] == 'ondisk')) &&
        (picks['kind'] == null || e.kind.name == picks['kind']) &&
        (picks['release'] == null || e.subtitle == picks['release']) &&
        (picks['service'] == null || e.serviceId == picks['service']))
      e,
];

/// [failing] says whether an indexer is paused or failed its last test.
List<Indexer> filterIndexers(
  List<Indexer> items,
  Map<String, String> picks,
  bool Function(Indexer) failing,
) => _stable(
  [
    for (final i in items)
      if (switch (picks['state']) {
            'enabled' => i.enabled,
            'disabled' => !i.enabled,
            'failing' => failing(i),
            _ => true,
          } &&
          (picks['protocol'] == null ||
              i.protocol?.name == picks['protocol']) &&
          (picks['privacy'] == null || i.privacy == picks['privacy']))
        i,
  ],
  switch (picks['sort']) {
    'priority' => (a, b) => a.priority.compareTo(b.priority),
    'response' => (a, b) => (a.avgResponseMs ?? 1 << 30).compareTo(
      b.avgResponseMs ?? 1 << 30,
    ),
    'failed' => (a, b) => b.failedQueries.compareTo(a.failedQueries),
    'grabs' => (a, b) => b.grabs.compareTo(a.grabs),
    'name' => (a, b) => _text(a.name, b.name),
    _ => null,
  },
);

bool _tagged(Release r, Map<String, (String, RegExp)> tags, String? pick) =>
    pick == null || (tags[pick]?.$2.hasMatch(r.title) ?? true);

bool _sized(Release r, String? pick) {
  final range = releaseSizes[pick];
  if (range == null) return true;
  final gb = r.sizeBytes.toInt() / (1 << 30);
  return gb >= range.$2 && gb < range.$3;
}

/// Dropdowns for what's in a release's name and size, shared by both release lists.
List<FilterChoice> releaseNameChoices() => [
  FilterChoice('source', 'Source', {
    '': 'Any source',
    for (final e in releaseSources.entries) e.key: e.value.$1,
  }),
  FilterChoice('codec', 'Codec', {
    '': 'Any codec',
    for (final e in releaseCodecs.entries) e.key: e.value.$1,
  }),
  FilterChoice('range', 'HDR', {
    '': 'Any',
    for (final e in releaseRanges.entries) e.key: e.value.$1,
  }),
  FilterChoice('size', 'Size', {
    '': 'Any size',
    for (final e in releaseSizes.entries) e.key: e.value.$1,
  }),
  const FilterChoice('proper', 'Proper or repack', {'': 'Any', 'only': 'Only'}),
];

const seedersChoice = FilterChoice('seeders', 'Seeders', {
  '': 'Any number',
  '1': '1 or more',
  '10': '10 or more',
  '50': '50 or more',
});

/// Years on offer in "since" filters.
Map<String, String> sinceYears() {
  final year = DateTime.now().year;
  return {
    '': 'Any year',
    for (final y in [year, year - 4, year - 9, year - 26]) '$y': '$y',
  };
}

bool _since(int? year, String? pick) =>
    pick == null || (year ?? 0) >= int.parse(pick);

/// Narrows a release list. [term] matches the release name, which is also where
/// source, codec, HDR and proper / repack tags are read from.
List<Release> filterReleases(
  List<Release> items,
  Map<String, String> picks, [
  String term = '',
]) => [
  for (final r in items)
    if ((picks['protocol'] == null ||
            // Shown as Torrent when the service names no protocol.
            (r.protocol ?? TransferProtocol.torrent).name ==
                picks['protocol']) &&
        (picks['indexer'] == null || r.indexer == picks['indexer']) &&
        (picks['language'] == null ||
            ReleaseMeta.of(r).languages.contains(picks['language'])) &&
        (picks['pack'] == null ||
            ReleaseMeta.of(r).fullSeason == (picks['pack'] == 'season')) &&
        (picks['seeders'] == null ||
            r.protocol != TransferProtocol.torrent ||
            (r.seeders ?? 0) >= int.parse(picks['seeders']!)) &&
        (picks['resolution'] == null ||
            resolutionOf(r) == picks['resolution']) &&
        _tagged(r, releaseSources, picks['source']) &&
        _tagged(r, releaseCodecs, picks['codec']) &&
        _tagged(r, releaseRanges, picks['range']) &&
        _sized(r, picks['size']) &&
        (picks['proper'] == null || properTag.hasMatch(r.title)) &&
        _has(r.title, term))
      r,
];

/// Lookup results for adding: hide what's already there, then sort.
List<SearchResult> filterSearch(
  List<SearchResult> items,
  Map<String, String> picks,
) => _stable(
  [
    for (final r in items)
      if ((picks['added'] == null || !r.alreadyAdded) &&
          (picks['genre'] == null || r.genres.contains(picks['genre'])) &&
          (picks['certification'] == null ||
              r.certification == picks['certification']) &&
          _since(r.year, picks['since']) &&
          (picks['language'] == null ||
              r.originalLanguage == picks['language']))
        r,
  ],
  switch (picks['sort']) {
    'year' => (a, b) => (b.year ?? 0).compareTo(a.year ?? 0),
    'rating' => (a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0),
    'title' => (a, b) => _text(a.title, b.title),
    _ => null,
  },
);

/// Jellyseerr search results.
List<DiscoverItem> filterSeerr(
  List<DiscoverItem> items,
  Map<String, String> picks,
) => _stable(
  [
    for (final d in items)
      if ((picks['added'] == null ||
              d.availability == Availability.unknown ||
              d.availability == Availability.partial) &&
          (picks['kind'] == null || d.kind.name == picks['kind']) &&
          (picks['genre'] == null || d.genres.contains(picks['genre'])) &&
          _since(d.year, picks['since']) &&
          (picks['language'] == null ||
              d.originalLanguage == picks['language']))
        d,
  ],
  switch (picks['sort']) {
    'year' => (a, b) => (b.year ?? 0).compareTo(a.year ?? 0),
    'rating' => (a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0),
    'title' => (a, b) => _text(a.title, b.title),
    _ => null,
  },
);

/// Dropdown options from the values present, after an "any" entry.
Map<String, String> anyOption(String any, Iterable<String?> values) {
  final present =
      values.whereType<String>().where((v) => v.isNotEmpty).toSet().toList()
        ..sort();
  return {'': any, for (final v in present) v: v};
}
