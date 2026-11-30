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
    final all = [
      ('The Harbormaster', 2022, '2 seasons, ended'),
      ('Harbor Town', 2019, '4 seasons, ended'),
      ('Lights of the Harbor', 2016, 'miniseries'),
      ('Harbor Point', 2011, '1 season'),
    ];
    final t = term.toLowerCase();
    return [
      for (final (title, year, note) in all)
        if (title.toLowerCase().contains(t))
          SearchResult(
            serviceId: serviceId,
            kind: MediaKind.series,
            title: title,
            year: year,
            overview: note,
            remoteId: title.hashCode.toString(),
            alreadyAdded: false,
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
      _m(result.title, MediaKind.series, result.title, 0, 0, year: result.year);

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
}
