import 'dart:typed_data';

import '../src/rust/api/models.dart';
import '../src/rust/api/arr.dart' show ApiError;
import 'backend.dart';

BigInt _b(num n) => BigInt.from(n.toInt());
const _gb = 1073741824;
const _mb = 1048576;

final demoServices = <ServiceConfig>[
  for (final (id, kind, port) in [
    ('sonarr', ServiceKind.sonarr, '8989'),
    ('radarr', ServiceKind.radarr, '7878'),
    ('lidarr', ServiceKind.lidarr, '8686'),
    ('qbit', ServiceKind.qbittorrent, '8080'),
    ('sab', ServiceKind.sabnzbd, '8085'),
    ('jf', ServiceKind.jellyfin, '8096'),
    ('prowlarr', ServiceKind.prowlarr, '9696'),
    ('seerr', ServiceKind.jellyseerr, '5055'),
  ])
    ServiceConfig(
      id: id,
      kind: kind,
      name: switch (kind) {
        ServiceKind.qbittorrent => 'qBittorrent',
        ServiceKind.sabnzbd => 'SABnzbd',
        _ => kind.name[0].toUpperCase() + kind.name.substring(1),
      },
      baseUrl: 'http://192.168.1.10:$port',
      apiKey: 'demo-key-3f9a',
    ),
];

const _versions = {
  'sonarr': '4.0.11',
  'radarr': '5.14.0',
  'lidarr': '2.8.2',
  'qbit': '5.0.3',
  'jf': '10.10.3',
  'prowlarr': '1.28.2',
  'seerr': '2.1.0',
};

/// Fixture data matching the Figma frames. All titles are fictional.
class DemoBackend implements Backend {
  DemoBackend() : _today = DateTime.now();
  final DateTime _today;
  bool _grabbed = false;

  DateTime _at(int dayOffset, int h, int m) =>
      DateTime(_today.year, _today.month, _today.day + dayOffset, h, m);
  int _s(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  @override
  Future<void> setServices(List<ServiceConfig> s) async {}

  @override
  Future<ServiceInfo> testConnection(ServiceConfig c) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (c.id == 'sab' || (c.apiKey ?? '').contains('bad')) {
      throw const ApiError(
        message: 'SABnzbd rejected the credentials. Check the API key or username and password.',
      );
    }
    return ServiceInfo(
      serviceId: c.id,
      kind: c.kind,
      version: _versions[c.id] ?? '4.0.11',
      summary: switch (c.kind) {
        ServiceKind.sonarr => '58 series',
        ServiceKind.radarr => '412 movies',
        ServiceKind.lidarr => '126 artists',
        ServiceKind.prowlarr => '5 of 6 indexers enabled',
        ServiceKind.jellyseerr => '4 recent requests',
        _ => null,
      },
    );
  }

  static const _sabFailure = ServiceFailure(
    serviceId: 'sab',
    serviceName: 'SABnzbd',
    message: 'The API key was rejected, so Usenet downloads are missing here.',
  );

  QueueItem _q(
    String id,
    String title,
    String sub,
    QueueStatus st,
    double p,
    int size, {
    int? eta,
    int? speed,
    String? msg,
    MediaKind kind = MediaKind.series,
    String? client,
    bool dl = true,
  }) {
    return QueueItem(
      id: id,
      serviceId: 'qbit',
      title: title,
      subtitle: sub,
      mediaKind: kind,
      status: st,
      progress: p,
      sizeBytes: _b(size),
      remainingBytes: _b(size * (1 - p)),
      etaSeconds: eta == null ? null : _b(eta),
      speedBps: speed == null ? null : _b(speed),
      transferProtocol: TransferProtocol.torrent,
      clientName: client ?? 'qBittorrent',
      message: msg,
      downloaderLink: dl
          ? DownloaderLink(serviceId: 'qbit', nativeId: id)
          : null,
    );
  }

  late final List<QueueItem> _queue = [
    _q(
      'a',
      'The Long Static',
      'S02E05 · Dead Air',
      QueueStatus.downloading,
      .72,
      2.4 * _gb ~/ 1,
      eta: 240,
      speed: (9.1 * _mb).toInt(),
    ),
    _q(
      'b',
      'Glasswork',
      '2025',
      QueueStatus.downloading,
      .38,
      (14.2 * _gb).toInt(),
      eta: 1260,
      speed: (6.8 * _mb).toInt(),
      kind: MediaKind.movie,
    ),
    _q(
      'c',
      'Marrow & Mile',
      'Low Country',
      QueueStatus.downloading,
      .91,
      (1.2 * _gb).toInt(),
      eta: 60,
      speed: (2.5 * _mb).toInt(),
      kind: MediaKind.artist,
    ),
    _q(
      'd',
      'Harbor Lights',
      'S01E06 · Undertow',
      QueueStatus.importing,
      1,
      (2.2 * _gb).toInt(),
      msg: 'Importing into Sonarr',
    ),
    _q(
      'e',
      'Copper Sun',
      'S03E01 · Kiln',
      QueueStatus.failed,
      1,
      (1.9 * _gb).toInt(),
      msg: 'Import failed: no video file in the download. Remove it and pick another release.',
    ),
    _q(
      'f',
      'Nightjar',
      '2024',
      QueueStatus.queued,
      0,
      (6.8 * _gb).toInt(),
      kind: MediaKind.movie,
    ),
  ];

  @override
  Future<QueueResponse> queue() async => QueueResponse(
    items: _queue,
    errors: const [_sabFailure],
    totalSpeedBps: _b(18.4 * _mb),
  );

  @override
  Future<void> pause(QueueItem item) async {}
  @override
  Future<void> resume(QueueItem item) async {}
  @override
  Future<void> remove(QueueItem item, {bool blocklist = false}) async =>
      _queue.removeWhere((i) => i.id == item.id);

  @override
  Future<CalendarResponse> calendar(DateTime start, DateTime end) async {
    CalendarEntry e(
      String id,
      DateTime d,
      String t,
      String sub,
      MediaKind k,
      bool file,
    ) => CalendarEntry(
      id: id,
      serviceId: 'sonarr',
      kind: k,
      title: t,
      subtitle: sub,
      airDate: _s(d),
      hasFile: file,
      mediaId: 1,
    );
    DateTime allDay(int off) =>
        DateTime.utc(_today.year, _today.month, _today.day + off);
    return CalendarResponse(
      errors: const [],
      entries: [
        e(
          '1',
          _at(0, 18, 0),
          'Harbor Lights',
          'S01E06 · Undertow',
          MediaKind.series,
          true,
        ),
        e(
          '2',
          _at(0, 19, 30),
          'Saltmarsh',
          'S02E03 · Brackish',
          MediaKind.series,
          false,
        ),
        e(
          '3',
          _at(0, 21, 0),
          'The Long Static',
          'S02E06 · Carrier Wave',
          MediaKind.series,
          false,
        ),
        e(
          '4',
          _at(1, 2, 0),
          'Paper Moons',
          'S01E01 · Pilot',
          MediaKind.series,
          false,
        ),
        e(
          '5',
          _at(2, 3, 0),
          'Harbor Lights',
          'S01E07 · Low Tide',
          MediaKind.series,
          false,
        ),
        e(
          '6',
          _at(4, 22, 0),
          'Copper Sun',
          'S03E02 · Slag',
          MediaKind.series,
          false,
        ),
        e(
          '7',
          allDay(5),
          'Glasswork',
          'Digital release',
          MediaKind.movie,
          false,
        ),
        e(
          '8',
          allDay(5),
          'Marrow & Mile',
          'Tidewater',
          MediaKind.artist,
          false,
        ),
        e(
          '9',
          _at(6, 21, 0),
          'Saltmarsh',
          'S02E04 · Tide',
          MediaKind.series,
          false,
        ),
      ].where((x) => x.airDate >= _s(start) && x.airDate <= _s(end)).toList(),
    );
  }

  @override
  Future<DashboardResponse> dashboard() async {
    final cal = await calendar(_today, _today.add(const Duration(days: 14)));
    return DashboardResponse(
      activeDownloads: 4,
      waitingDownloads: 1,
      totalSpeedBps: _b(18.4 * _mb),
      upcoming: cal.entries,
      nowPlaying: [
        NowPlaying(
          sessionId: 's1',
          serviceId: 'jf',
          user: 'sam',
          device: 'Living room TV',
          client: 'Jellyfin for Android TV',
          title: 'Harbor Lights',
          subtitle: 'S01E04 · The Fog Bell',
          mediaType: 'Episode',
          positionSecs: _b(23 * 60 + 10),
          runtimeSecs: _b(48 * 60),
          paused: false,
        ),
      ],
      stats: LibraryStats(
        movies: _b(412),
        series: _b(58),
        episodes: _b(1920),
        artists: _b(126),
        albums: _b(900),
        songs: _b(9000),
      ),
      errors: const [_sabFailure],
    );
  }

  MediaItem _m(
    String id,
    MediaKind k,
    String title,
    int have,
    int total, {
    int? year,
    String status = 'continuing',
    String? overview,
  }) => MediaItem(
    id: 'x:$id',
    serviceId: k == MediaKind.series
        ? 'sonarr'
        : k == MediaKind.movie
        ? 'radarr'
        : 'lidarr',
    nativeId: id.hashCode & 0xffff,
    kind: k,
    title: title,
    sortTitle: title.toLowerCase().replaceFirst('the ', ''),
    year: year,
    overview: overview,
    monitored: true,
    status: status,
    sizeOnDisk: _b(have * 1.1 * _gb),
    completion: total == 0 ? 0 : have / total,
    haveCount: have,
    totalCount: total,
    network: 'Northline',
  );

  late final _tv = [
    _m('copper', MediaKind.series, 'Copper Sun', 24, 30, year: 2023),
    _m(
      'harbor',
      MediaKind.series,
      'Harbor Lights',
      6,
      10,
      year: 2025,
      overview: 'A harbour pilot keeps the lights burning while the town she grew up in slowly leaves for the city.',
    ),
    _m('paper', MediaKind.series, 'Paper Moons', 0, 12, year: 2026),
    _m(
      'salt',
      MediaKind.series,
      'Saltmarsh',
      20,
      20,
      year: 2021,
      status: 'ended',
    ),
    _m('long', MediaKind.series, 'The Long Static', 15, 19, year: 2024),
    _m(
      'ninth',
      MediaKind.series,
      'The Ninth Floor',
      8,
      8,
      year: 2019,
      status: 'ended',
    ),
  ];
  late final _movies = [
    _m(
      'glass',
      MediaKind.movie,
      'Glasswork',
      0,
      1,
      year: 2025,
      status: 'announced',
    ),
    _m(
      'night',
      MediaKind.movie,
      'Nightjar',
      1,
      1,
      year: 2024,
      status: 'released',
    ),
    _m(
      'lights',
      MediaKind.movie,
      'Lights of the Harbor',
      1,
      1,
      year: 2016,
      status: 'released',
    ),
  ];
  late final _music = [
    _m('marrow', MediaKind.artist, 'Marrow & Mile', 9, 12, year: 2022),
    _m('tide', MediaKind.artist, 'Tidewater', 12, 12, year: 2019),
  ];

  @override
  Future<LibraryResponse> library(MediaKind? kind) async => LibraryResponse(
    errors: const [],
    items: switch (kind) {
      MediaKind.series => _tv,
      MediaKind.movie => _movies,
      MediaKind.artist => _music,
      null => [..._tv, ..._movies, ..._music],
    },
  );

  @override
  Future<void> searchMissing(MediaItem item) async {}

  @override
  Future<List<SearchResult>> search(String serviceId, String term) async {
    final kind = switch (serviceId) {
      'radarr' => MediaKind.movie,
      'lidarr' => MediaKind.artist,
      _ => MediaKind.series,
    };
    final all = switch (kind) {
      MediaKind.series => [
        ('The Harbormaster', 2022, '2 seasons, ended'),
        ('Harbor Town', 2019, '4 seasons, ended'),
        ('Copper Sun', 2023, '3 seasons, continuing'),
        ('Harbor Point', 2011, '1 season'),
      ],
      MediaKind.movie => [
        ('Harbor Lights', 2021, 'Drama'),
        ('Nightjar', 2024, 'Thriller'),
        ('The Last Lighthouse', 2018, 'Adventure'),
        ('Glasswork', 2025, 'Announced'),
      ],
      MediaKind.artist => [
        ('Marrow & Mile', null, 'Folk'),
        ('Harbor & Hush', 2020, 'Indie'),
        ('Tidewater', 2019, 'Ambient'),
        ('The Lanternmen', 2014, 'Rock'),
      ],
    };
    final have = (await library(kind)).items
        .map((i) => i.title.toLowerCase())
        .toSet();
    final t = term.toLowerCase();
    return [
      for (final (title, year, note) in all)
        if (title.toLowerCase().contains(t))
          SearchResult(
            serviceId: serviceId,
            kind: kind,
            title: title,
            year: year,
            overview: note,
            remoteId: title.hashCode.toString(),
            alreadyAdded: have.contains(title.toLowerCase()),
            payload: '{}',
          ),
    ];
  }

  @override
  Future<AddContext> addContext(String serviceId) async => const AddContext(
    qualityProfiles: [
      Profile(id: 1, name: 'HD 1080p'),
      Profile(id: 2, name: 'Ultra HD'),
      Profile(id: 3, name: 'Any'),
    ],
    metadataProfiles: [Profile(id: 1, name: 'Standard')],
    rootFolders: [RootFolder(id: 1, path: '/data/tv', freeSpace: null)],
  );

  @override
  Future<MediaItem> add(SearchResult result, AddRequest request) async =>
      _m(result.title, result.kind, result.title, 0, 0, year: result.year);

  @override
  Future<List<Release>> releases(String serviceId, int targetId) async {
    Release r(
      String g,
      String title,
      String q,
      int size,
      TransferProtocol p,
      int? seeders,
      int age,
      String idx, {
      bool rejected = false,
      List<String> why = const [],
    }) => Release(
      serviceId: serviceId,
      guid: g,
      indexerId: 1,
      title: title,
      quality: q,
      sizeBytes: _b(size),
      protocol: p,
      seeders: seeders,
      ageHours: _b(age),
      indexer: idx,
      rejected: rejected,
      rejections: why,
      payload: '{}',
    );
    return [
      r(
        '1',
        'Harbor.Lights.S01E05.1080p.WEB.H264-NTb',
        'WEB-DL 1080p',
        (2.4 * _gb).toInt(),
        TransferProtocol.torrent,
        412,
        3,
        'Nyx',
      ),
      r(
        '2',
        'Harbor.Lights.S01E05.Breakwater.1080p.AMZN.WEB-DL.DDP5.1',
        'WEB-DL 1080p',
        (3.1 * _gb).toInt(),
        TransferProtocol.usenet,
        null,
        5,
        'Kestrel',
      ),
      r(
        '3',
        'Harbor.Lights.S01E05.1080p.HDTV.x264-FLX',
        'HDTV 1080p',
        (1.6 * _gb).toInt(),
        TransferProtocol.torrent,
        88,
        24,
        'Nyx',
      ),
      r(
        '4',
        'Harbor.Lights.S01E05.720p.WEB.h264',
        'WEB-DL 720p',
        (0.9 * _gb).toInt(),
        TransferProtocol.torrent,
        12,
        48,
        'Nyx',
        rejected: true,
        why: ['Not allowed by your HD 1080p profile'],
      ),
      r(
        '5',
        'Harbor.Lights.S01E05.2160p.WEB.H265-GRP',
        'WEB-DL 2160p',
        (9.8 * _gb).toInt(),
        TransferProtocol.torrent,
        60,
        6,
        'Nyx',
      ),
      r(
        '6',
        'Harbor.Lights.S01E05.2160p.HDR.WEB.H265-GRP',
        'WEB-DL 2160p',
        (11.2 * _gb).toInt(),
        TransferProtocol.usenet,
        null,
        8,
        'Kestrel',
      ),
    ];
  }

  @override
  Future<void> grab(Release release) async => _grabbed = true;
  bool get grabbed => _grabbed;

  @override
  Future<List<Episode>> episodes(String serviceId, int seriesId) async {
    Episode e(
      int s,
      int n,
      String t,
      bool file, {
      DateTime? air,
      bool monitored = true,
    }) => Episode(
      id: s * 100 + n,
      serviceId: serviceId,
      seriesId: seriesId,
      season: s,
      number: n,
      title: t,
      airDate: air == null ? null : _s(air),
      hasFile: file,
      monitored: monitored,
    );
    return [
      e(1, 1, 'Lamplighter', true, air: _at(-40, 20, 0)),
      e(1, 2, 'Slack Water', true, air: _at(-33, 20, 0)),
      e(1, 3, 'Pilot Boat', true, air: _at(-26, 20, 0)),
      e(1, 4, 'The Fog Bell', true, air: _at(-19, 20, 0)),
      e(1, 5, 'Breakwater', false, air: _at(-12, 20, 0)),
      e(1, 6, 'Undertow', false, air: _at(0, 18, 0)),
      e(1, 7, 'Low Tide', false, air: _at(2, 3, 0)),
      e(2, 1, 'Second Watch', false, air: _at(30, 20, 0)),
      for (var n = 3; n <= 5; n++)
        e(n, 1, 'Season $n opener', false, air: _at(30 * n, 20, 0)),
    ];
  }

  @override
  Future<PlaybackInfo> playback(
    String title,
    int? year,
    int? season,
    int? number,
  ) async => PlaybackInfo(
    serviceId: 'jf',
    itemId: 'e4',
    title: title,
    subtitle: season == null
        ? null
        : 'S${season.toString().padLeft(2, "0")}E${number.toString().padLeft(2, "0")} · The Fog Bell',
    streamUrl: 'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
    resumeSecs: _b(0),
    runtimeSecs: _b(48 * 60),
    tracks: const [
      MediaTrack(
        index: 1,
        kind: TrackKind.audio,
        label: 'English, 5.1',
        language: 'eng',
        isDefault: true,
      ),
      MediaTrack(
        index: 2,
        kind: TrackKind.audio,
        label: 'English, stereo',
        language: 'eng',
        isDefault: false,
      ),
      MediaTrack(
        index: 3,
        kind: TrackKind.subtitle,
        label: 'English',
        language: 'eng',
        isDefault: false,
      ),
    ],
  );

  @override
  Future<void> remoteControl(
    String serviceId,
    String sessionId,
    RemoteCommand command,
  ) async {}

  // -- Prowlarr ---------------------------------------------------------------

  late final _indexers = <Indexer>[
    for (final (id, name, proto, privacy, on, q, g, f, ms) in [
      (1, 'Nyx', TransferProtocol.torrent, 'private', true, 4210, 318, 12, 420),
      (
        2,
        'Orchard',
        TransferProtocol.torrent,
        'public',
        true,
        2988,
        96,
        140,
        910,
      ),
      (
        3,
        'Lantern',
        TransferProtocol.usenet,
        'private',
        true,
        3577,
        401,
        3,
        260,
      ),
      (
        4,
        'Quarry',
        TransferProtocol.usenet,
        'semiPrivate',
        true,
        1240,
        52,
        61,
        640,
      ),
      (
        5,
        'Meadow',
        TransferProtocol.torrent,
        'public',
        true,
        802,
        9,
        388,
        2400,
      ),
      (6, 'Old Mill', TransferProtocol.torrent, 'public', false, 0, 0, 0, null),
    ])
      Indexer(
        id: 'prowlarr:$id',
        serviceId: 'prowlarr',
        nativeId: id,
        name: name,
        protocol: proto,
        enabled: on,
        privacy: privacy,
        priority: 25,
        disabledUntil: id == 5 ? _s(_at(0, 23, 30)) : null,
        lastFailure: id == 5 ? _s(_at(0, 9, 12)) : null,
        queries: q,
        grabs: g,
        failedQueries: f,
        avgResponseMs: ms,
      ),
  ];

  @override
  Future<IndexersResponse> indexers() async =>
      IndexersResponse(indexers: [..._indexers], errors: const []);

  @override
  Future<void> setIndexerEnabled(Indexer indexer, bool enabled) async {
    final i = _indexers.indexWhere((x) => x.id == indexer.id);
    final x = _indexers[i];
    _indexers[i] = Indexer(
      id: x.id,
      serviceId: x.serviceId,
      nativeId: x.nativeId,
      name: x.name,
      protocol: x.protocol,
      enabled: enabled,
      privacy: x.privacy,
      priority: x.priority,
      disabledUntil: x.disabledUntil,
      lastFailure: x.lastFailure,
      queries: x.queries,
      grabs: x.grabs,
      failedQueries: x.failedQueries,
      avgResponseMs: x.avgResponseMs,
    );
  }

  @override
  Future<List<IndexerTest>> testIndexers(String serviceId) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return [
      for (final i in _indexers.where((i) => i.enabled))
        IndexerTest(
          indexerId: i.id,
          ok: i.nativeId != 5,
          message: i.nativeId == 5 ? 'Unable to connect to indexer' : null,
        ),
    ];
  }

  @override
  Future<List<Release>> indexerSearch(String serviceId, String term) async {
    if (term.trim().isEmpty) return const [];
    Release r(
      int g,
      String t,
      String cat,
      int size,
      TransferProtocol p,
      int? seeders,
      int age,
      String idx,
    ) => Release(
      serviceId: serviceId,
      guid: 'p$g',
      indexerId: 1,
      title: t,
      quality: cat,
      sizeBytes: _b(size),
      protocol: p,
      seeders: seeders,
      ageHours: _b(age),
      indexer: idx,
      rejected: false,
      rejections: const [],
      payload: '{}',
    );
    final name = term
        .trim()
        .split(' ')
        .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
        .join('.');
    return [
      r(
        1,
        '$name.S01E06.1080p.WEB.H264-NTb',
        'TV/HD',
        (2.2 * _gb).toInt(),
        TransferProtocol.torrent,
        288,
        5,
        'Nyx',
      ),
      r(
        2,
        '$name.S01E06.2160p.WEB.H265-FLUX',
        'TV/UHD',
        (6.8 * _gb).toInt(),
        TransferProtocol.usenet,
        null,
        6,
        'Lantern',
      ),
      r(
        3,
        '$name.S01.1080p.BluRay.x264',
        'TV/HD',
        (38 * _gb).toInt(),
        TransferProtocol.torrent,
        41,
        420,
        'Orchard',
      ),
    ];
  }

  // -- Jellyseerr -------------------------------------------------------------

  late final _requests = <MediaRequest>[
    _req(
      21,
      MediaKind.series,
      'Quiet Orbit',
      2024,
      RequestStatus.pending,
      Availability.pending,
      'Maya',
      3,
      seasons: [1, 2],
    ),
    _req(
      22,
      MediaKind.movie,
      'Paper Lanterns',
      2023,
      RequestStatus.pending,
      Availability.pending,
      'Theo',
      20,
    ),
    _req(
      23,
      MediaKind.movie,
      'The Long Field',
      2022,
      RequestStatus.approved,
      Availability.processing,
      'Maya',
      60 * 26,
    ),
    _req(
      24,
      MediaKind.series,
      'Copper Coast',
      2021,
      RequestStatus.completed,
      Availability.available,
      'Sam',
      60 * 24 * 6,
      seasons: [1],
    ),
  ];

  MediaRequest _req(
    int id,
    MediaKind kind,
    String title,
    int year,
    RequestStatus status,
    Availability availability,
    String by,
    int minutesAgo, {
    List<int> seasons = const [],
  }) => MediaRequest(
    id: 'seerr:$id',
    serviceId: 'seerr',
    nativeId: id,
    kind: kind,
    tmdbId: 1000 + id,
    title: title,
    year: year,
    posterUrl: null,
    status: status,
    availability: availability,
    requestedBy: by,
    requestedAt: _s(_today.subtract(Duration(minutes: minutesAgo))),
    seasons: Int32List.fromList(seasons),
    is4K: false,
  );

  void _setStatus(MediaRequest r, RequestStatus status, Availability a) {
    final i = _requests.indexWhere((x) => x.id == r.id);
    if (i < 0) return;
    final x = _requests[i];
    _requests[i] = _req(
      x.nativeId,
      x.kind,
      x.title,
      x.year ?? 0,
      status,
      a,
      x.requestedBy,
      0,
      seasons: x.seasons.toList(),
    );
  }

  @override
  Future<RequestsResponse> requests() async =>
      RequestsResponse(requests: [..._requests], errors: const []);

  @override
  Future<void> approveRequest(MediaRequest request) async =>
      _setStatus(request, RequestStatus.approved, Availability.processing);

  @override
  Future<void> declineRequest(MediaRequest request) async =>
      _setStatus(request, RequestStatus.declined, Availability.unknown);

  @override
  Future<void> deleteRequest(MediaRequest request) async =>
      _requests.removeWhere((x) => x.id == request.id);

  @override
  Future<List<DiscoverItem>> discover(String serviceId, String term) async {
    if (term.trim().isEmpty) return const [];
    DiscoverItem d(int id, MediaKind k, String t, int y, Availability a) =>
        DiscoverItem(
          serviceId: serviceId,
          kind: k,
          tmdbId: id,
          title: t,
          year: y,
          overview: 'A fictional title used for the demo.',
          posterUrl: null,
          availability: a,
        );
    return [
      d(501, MediaKind.movie, 'Night Ferry', 2024, Availability.unknown),
      d(
        502,
        MediaKind.series,
        'Night Shift Radio',
        2019,
        Availability.available,
      ),
      d(503, MediaKind.movie, 'Nightjar', 2021, Availability.processing),
    ];
  }

  @override
  Future<void> requestMedia(DiscoverItem item) async => _requests.insert(
    0,
    _req(
      30 + _requests.length,
      item.kind,
      item.title,
      item.year ?? 0,
      RequestStatus.approved,
      Availability.processing,
      'You',
      0,
    ),
  );

  // -- Activity ---------------------------------------------------------------

  @override
  Future<ActivityResponse> activity(DateTime since) async =>
      const ActivityResponse(events: [], errors: []);
}
