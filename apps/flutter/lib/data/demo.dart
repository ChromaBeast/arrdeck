import 'dart:typed_data';

import '../src/rust/api/models.dart';
import '../src/rust/api/arr.dart' show ApiError;
import 'backend.dart';

BigInt _b(num n) => BigInt.from(n.toInt());

/// Demo library ids, shared by library items and the queue rows that point at them.
int _nid(String key) => key.hashCode & 0xffff;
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
  Future<List<ActiveAddress>> resolveAddresses() async => const [];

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
      address: AddressKind.home,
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
    String? media,
    TransferProtocol protocol = TransferProtocol.torrent,
  }) {
    final arr = switch (kind) {
      MediaKind.movie => 'radarr',
      MediaKind.artist => 'lidarr',
      _ => 'sonarr',
    };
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
      transferProtocol: protocol,
      clientName: client ?? 'qBittorrent',
      message: msg,
      arrLink: media == null
          ? null
          : ArrLink(
              serviceId: arr,
              queueId: id.codeUnitAt(0),
              mediaId: _nid(media),
              downloadId: id.toUpperCase(),
              outputPath: p >= 1 ? '/downloads/complete/$title' : null,
            ),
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
      media: 'long',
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
      media: 'glass',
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
      media: 'marrow',
    ),
    _q(
      'd',
      'Harbor Lights',
      'S01E06 · Undertow',
      QueueStatus.importing,
      1,
      (2.2 * _gb).toInt(),
      msg: 'Importing into Sonarr',
      media: 'harbor',
    ),
    _q(
      'e',
      'Copper Sun',
      'S03E01 · Kiln',
      QueueStatus.failed,
      1,
      (1.9 * _gb).toInt(),
      msg: 'Import failed: no video file in the download. Remove it and pick another release.',
      media: 'copper',
    ),
    _q(
      'g',
      'Paper Moons',
      'S01E02 · Tracing',
      QueueStatus.stalled,
      .12,
      (1.4 * _gb).toInt(),
      media: 'paper',
    ),
    _q(
      'f',
      'Nightjar',
      '2024',
      QueueStatus.queued,
      0,
      (6.8 * _gb).toInt(),
      kind: MediaKind.movie,
      media: 'night',
    ),
    _q(
      'h',
      'Saltmarsh',
      'S02E01 · Low Tide',
      QueueStatus.paused,
      .46,
      (2.1 * _gb).toInt(),
      media: 'salt',
    ),
  ];

  @override
  Future<QueueResponse> queue({bool includeCompleted = false}) async =>
      QueueResponse(
        items: [
          ..._queue,
          if (includeCompleted)
            _q(
              'z',
              'Glasswork',
              '2025',
              QueueStatus.completed,
              1,
              (4.2 * _gb).toInt(),
              kind: MediaKind.movie,
              media: 'glass',
            ),
        ],
        errors: const [_sabFailure],
        totalSpeedBps: _b(18.4 * _mb),
      );

  void _setQueueStatus(QueueItem item, QueueStatus st, {String? msg}) {
    final at = _queue.indexWhere((i) => i.id == item.id);
    if (at < 0) return;
    final o = _queue[at];
    _queue[at] = QueueItem(
      id: o.id,
      serviceId: o.serviceId,
      title: o.title,
      subtitle: o.subtitle,
      releaseName: o.releaseName,
      mediaKind: o.mediaKind,
      posterUrl: o.posterUrl,
      status: st,
      progress: o.progress,
      sizeBytes: o.sizeBytes,
      remainingBytes: o.remainingBytes,
      etaSeconds: st == QueueStatus.downloading ? o.etaSeconds : null,
      speedBps: st == QueueStatus.downloading ? o.speedBps : null,
      transferProtocol: o.transferProtocol,
      clientName: o.clientName,
      message: msg,
      arrLink: o.arrLink,
      downloaderLink: o.downloaderLink,
    );
  }

  @override
  Future<void> pause(QueueItem item) async =>
      _setQueueStatus(item, QueueStatus.paused);
  @override
  Future<void> resume(QueueItem item) async => _setQueueStatus(
    item,
    item.progress > 0 ? QueueStatus.downloading : QueueStatus.queued,
  );
  @override
  Future<void> remove(
    QueueItem item, {
    bool blocklist = false,
    bool deleteFiles = true,
  }) async => _queue.removeWhere((i) => i.id == item.id);
  @override
  Future<void> retryImport(QueueItem item) async => _setQueueStatus(
    item,
    QueueStatus.importing,
    msg: 'Importing into Sonarr',
  );

  @override
  Future<CalendarResponse> calendar(
    DateTime start,
    DateTime end, {
    bool unmonitored = false,
  }) async {
    CalendarEntry e(
      String id,
      DateTime d,
      String t,
      String sub,
      MediaKind k,
      bool file,
    ) {
      final item = [
        ..._tv,
        ..._movies,
        ..._music,
      ].where((m) => m.title == t && m.kind == k).firstOrNull;
      return CalendarEntry(
        id: id,
        serviceId: item?.serviceId ?? 'sonarr',
        kind: k,
        title: t,
        subtitle: sub,
        airDate: _s(d),
        hasFile: file,
        mediaId: item?.nativeId,
        monitored: true,
      );
    }

    DateTime allDay(int off) =>
        DateTime.utc(_today.year, _today.month, _today.day + off);
    return CalendarResponse(
      errors: const [],
      entries: [
        if (unmonitored)
          CalendarEntry(
            id: 'u',
            serviceId: 'sonarr',
            kind: MediaKind.series,
            title: 'Night Shift Radio',
            subtitle: 'S01E01 · Sign On',
            airDate: _s(_at(1, 20, 0)),
            hasFile: false,
            monitored: false,
          ),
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
          subtitle:
              'S01E${_remote.ep.toString().padLeft(2, '0')} · ${_harbor[_remote.ep]}',
          mediaType: 'Episode',
          positionSecs: _b(_remote.pos),
          runtimeSecs: _b(48 * 60),
          paused: _remote.paused,
          itemId: 'e${_remote.ep}',
          audioIndex: _remote.audio,
          subtitleIndex: _remote.sub,
          volume: _remote.volume,
          muted: _remote.muted,
          playMethod: 'DirectPlay',
          supportedCommands: const [
            'SetVolume',
            'ToggleMute',
            'SetAudioStreamIndex',
            'SetSubtitleStreamIndex',
          ],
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
    nativeId: _nid(id),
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
    genres: k == MediaKind.artist ? const ['Ambient'] : const ['Drama'],
    certification: switch (k) {
      MediaKind.series => 'TV-14',
      MediaKind.movie => 'PG-13',
      MediaKind.artist => null,
    },
    originalLanguage: 'English',
    qualityProfile: 'HD-1080p',
    rootFolder: '/media/${k.name}',
    tags: const [],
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
            genres: const ['Drama'],
            originalLanguage: 'English',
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
  Future<MediaItem> add(SearchResult result, AddRequest request) async {
    if (result.payload.startsWith('discover:')) {
      _discoverAdded.add(int.parse(result.payload.substring(9)));
    }
    return _m(result.title, result.kind, result.title, 0, 0, year: result.year);
  }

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

  // -- Jellyfin playback ------------------------------------------------------

  /// The demo stream is a ~10 minute public sample, so demo runtimes match it.
  static const _demoRuntime = 596;
  static const _demoStream =
      'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';
  static const _demoVtt =
      'WEBVTT\n\n00:00:01.000 --> 00:00:06.000\nThe harbour lights came on one by one.\n\n'
      '00:00:20.000 --> 00:00:26.000\n(fog bell rings in the distance)\n\n'
      '00:02:30.000 --> 00:02:36.000\nNobody keeps a lighthouse for the money.\n';

  /// Per-item demo state: resume position, played, favourite.
  final _jf = <String, ({int pos, bool played, bool fav})>{
    'e4': (pos: 150, played: false, fav: false),
    'm-nightjar': (pos: 2410, played: false, fav: true),
    'e1': (pos: 0, played: true, fav: false),
    'e2': (pos: 0, played: true, fav: false),
    'e3': (pos: 0, played: true, fav: false),
    'm-lights-of-the-harbor': (pos: 0, played: true, fav: false),
  };

  static const _harbor = {
    1: 'Lamplighter',
    2: 'Slack Water',
    3: 'Pilot Boat',
    4: 'The Fog Bell',
    5: 'Breakwater',
  };

  String _slug(String t) =>
      t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

  JellyfinItem _item(String id, {int? year}) {
    final st = _jf[id] ?? (pos: 0, played: false, fav: false);
    if (id.startsWith('e')) {
      final n = int.tryParse(id.substring(1)) ?? 1;
      return JellyfinItem(
        serviceId: 'jf',
        itemId: id,
        itemType: 'Episode',
        title: 'Harbor Lights',
        subtitle:
            'S01E${n.toString().padLeft(2, '0')} · ${_harbor[n] ?? 'Episode $n'}',
        year: 2025,
        seriesId: 'harbor',
        season: 1,
        number: n,
        runtimeSecs: _b(_demoRuntime),
        positionSecs: _b(st.pos),
        played: st.played,
        favorite: st.fav,
      );
    }
    if (id == 'harbor' || id.startsWith('s-')) {
      final title = id == 'harbor' ? 'Harbor Lights' : _titles[id] ?? id;
      return JellyfinItem(
        serviceId: 'jf',
        itemId: id,
        itemType: 'Series',
        title: title,
        year: year,
        positionSecs: _b(0),
        played: st.played,
        favorite: st.fav,
        unplayedCount: id == 'harbor' ? 2 : null,
      );
    }
    final title = _titles[id] ?? 'Nightjar';
    return JellyfinItem(
      serviceId: 'jf',
      itemId: id,
      itemType: 'Movie',
      title: title,
      subtitle: '${year ?? 2024}',
      year: year ?? 2024,
      runtimeSecs: _b(id == 'm-nightjar' ? 6120 : _demoRuntime),
      positionSecs: _b(st.pos),
      played: st.played,
      favorite: st.fav,
    );
  }

  final _titles = <String, String>{
    'm-nightjar': 'Nightjar',
    'm-lights-of-the-harbor': 'Lights of the Harbor',
  };

  @override
  Future<PlaybackInfo> playback(
    String title,
    int? year,
    int? season,
    int? number,
  ) {
    final id = season != null ? 'e${number ?? 1}' : 'm-${_slug(title)}';
    _titles.putIfAbsent(id, () => title);
    return playItem('jf', id, const PlaybackOptions());
  }

  @override
  Future<PlaybackInfo> playItem(
    String serviceId,
    String itemId,
    PlaybackOptions options,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final it = _item(itemId);
    final capped =
        options.maxBitrate != null &&
        options.maxBitrate! < BigInt.from(10000000);
    final burn = options.burnSubtitle != null;
    final method = burn || capped
        ? PlayMethod.transcode
        : PlayMethod.directPlay;
    final vtt = Uri.dataFromString(_demoVtt, mimeType: 'text/vtt').toString();
    return PlaybackInfo(
      serviceId: 'jf',
      itemId: itemId,
      title: it.title,
      subtitle: it.itemType == 'Episode' ? it.subtitle : null,
      streamUrl: _demoStream,
      resumeSecs: it.positionSecs,
      runtimeSecs: _b(_demoRuntime),
      mediaSourceId: 'ms-$itemId',
      playSessionId: 'demo-${DateTime.now().millisecondsSinceEpoch}',
      playMethod: method,
      audioIndex: options.audioIndex ?? 1,
      burnedSubtitle: method == PlayMethod.directPlay
          ? null
          : options.burnSubtitle,
      maxBitrate: options.maxBitrate,
      bitrate: _b(9200000),
      videoLabel: method == PlayMethod.directPlay ? '1080p H264' : '720p H264',
      seriesId: it.seriesId,
      tracks: [
        const MediaTrack(
          index: 1,
          kind: TrackKind.audio,
          label: 'English, stereo',
          language: 'eng',
          isDefault: true,
          isForced: false,
          isExternal: false,
          isText: false,
          codec: 'aac',
          position: 0,
        ),
        const MediaTrack(
          index: 2,
          kind: TrackKind.audio,
          label: 'Director commentary',
          language: 'eng',
          isDefault: false,
          isForced: false,
          isExternal: false,
          isText: false,
          codec: 'aac',
          position: 1,
        ),
        const MediaTrack(
          index: 3,
          kind: TrackKind.subtitle,
          label: 'English (PGS)',
          language: 'eng',
          isDefault: false,
          isForced: false,
          isExternal: false,
          isText: false,
          codec: 'pgssub',
          position: 0,
        ),
        MediaTrack(
          index: 4,
          kind: TrackKind.subtitle,
          label: 'English (SRT, external)',
          language: 'eng',
          isDefault: false,
          isForced: false,
          isExternal: true,
          isText: true,
          codec: 'srt',
          url: vtt,
        ),
      ],
      chapters: const [
        Chapter(name: 'Opening', startSecs: 0),
        Chapter(name: 'The meadow', startSecs: 125),
        Chapter(name: 'Trouble', startSecs: 290),
        Chapter(name: 'Payback', startSecs: 430),
      ],
      segments: const [
        MediaSegment(kind: SegmentKind.intro, startSecs: 2, endSecs: 24),
        MediaSegment(kind: SegmentKind.outro, startSecs: 568, endSecs: 596),
      ],
    );
  }

  @override
  Future<void> reportPlayback(PlaybackReport r) async {
    final st = _jf[r.itemId] ?? (pos: 0, played: false, fav: false);
    final frac = r.positionSecs / _demoRuntime;
    _jf[r.itemId] = r.event == ReportEvent.stopped && frac >= .9
        ? (pos: 0, played: true, fav: st.fav)
        : (
            pos: frac < .05 ? 0 : r.positionSecs.round(),
            played: st.played,
            fav: st.fav,
          );
  }

  @override
  Future<ContinueWatching> continueWatching() async => ContinueWatching(
    resume: [
      for (final e in _jf.entries)
        if (e.value.pos > 0 && !e.value.played) _item(e.key),
    ],
    nextUp: [
      if (!_jf.keys.any((k) => k.startsWith('e') && (_jf[k]!.pos > 0)))
        _item('e5'),
      JellyfinItem(
        serviceId: 'jf',
        itemId: 'cs-s3e2',
        itemType: 'Episode',
        title: 'Copper Sun',
        subtitle: 'S03E02 · Ember Season',
        seriesId: 's-copper',
        season: 3,
        number: 2,
        runtimeSecs: _b(_demoRuntime),
        positionSecs: _b(0),
        played: false,
        favorite: false,
      ),
    ],
    recentlyAdded: [_item('m-nightjar')],
    errors: const [],
  );

  @override
  Future<JellyfinLibrary> jellyfinLibrary({required bool series}) async =>
      JellyfinLibrary(
        items: [
          for (final m in series ? _tv : _movies)
            if (m.haveCount > 0)
              (await jellyfinTitle(m.title, m.year, series: series))!,
        ],
        errors: const [],
      );

  @override
  Future<JellyfinItem?> nextEpisode(
    String serviceId,
    String seriesId,
    String itemId,
  ) async {
    if (!itemId.startsWith('e')) return null;
    final n = int.tryParse(itemId.substring(1)) ?? 99;
    return _harbor.containsKey(n + 1) ? _item('e${n + 1}') : null;
  }

  @override
  Future<JellyfinItem?> jellyfinTitle(
    String title,
    int? year, {
    required bool series,
  }) async {
    if (series) {
      final id = title == 'Harbor Lights' ? 'harbor' : 's-${_slug(title)}';
      _titles.putIfAbsent(id, () => title);
      return _item(id, year: year);
    }
    final id = 'm-${_slug(title)}';
    _titles.putIfAbsent(id, () => title);
    return _item(id, year: year);
  }

  @override
  Future<void> setPlayed(String serviceId, String itemId, bool played) async {
    final st = _jf[itemId] ?? (pos: 0, played: false, fav: false);
    _jf[itemId] = (pos: played ? 0 : st.pos, played: played, fav: st.fav);
  }

  @override
  Future<void> setFavorite(String serviceId, String itemId, bool fav) async {
    final st = _jf[itemId] ?? (pos: 0, played: false, fav: false);
    _jf[itemId] = (pos: st.pos, played: st.played, fav: fav);
  }

  @override
  Future<List<MediaTrack>> itemTracks(String serviceId, String itemId) async =>
      (await playItem(serviceId, itemId, const PlaybackOptions())).tracks
          .map(
            (t) => MediaTrack(
              index: t.index,
              kind: t.kind,
              label: t.label,
              language: t.language,
              isDefault: t.isDefault,
              isForced: t.isForced,
              isExternal: t.isExternal,
              isText: t.isText,
              codec: t.codec,
              position: t.position,
            ),
          )
          .toList();

  // The other device on the Overview, which the remote page controls.
  ({int pos, bool paused, int volume, bool muted, int audio, int sub, int ep})
  _remote = (
    pos: 23 * 60 + 10,
    paused: false,
    volume: 70,
    muted: false,
    audio: 1,
    sub: -1,
    ep: 4,
  );

  @override
  Future<void> remoteControl(
    String serviceId,
    String sessionId,
    RemoteCommand command,
  ) async {
    final r = _remote;
    _remote = switch (command) {
      RemoteCommand_PlayPause() => (
        pos: r.pos,
        paused: !r.paused,
        volume: r.volume,
        muted: r.muted,
        audio: r.audio,
        sub: r.sub,
        ep: r.ep,
      ),
      RemoteCommand_Seek(:final positionSecs) => (
        pos: positionSecs.toInt(),
        paused: r.paused,
        volume: r.volume,
        muted: r.muted,
        audio: r.audio,
        sub: r.sub,
        ep: r.ep,
      ),
      RemoteCommand_SetVolume(:final level) => (
        pos: r.pos,
        paused: r.paused,
        volume: level,
        muted: false,
        audio: r.audio,
        sub: r.sub,
        ep: r.ep,
      ),
      RemoteCommand_ToggleMute() => (
        pos: r.pos,
        paused: r.paused,
        volume: r.volume,
        muted: !r.muted,
        audio: r.audio,
        sub: r.sub,
        ep: r.ep,
      ),
      RemoteCommand_SetAudio(:final index) => (
        pos: r.pos,
        paused: r.paused,
        volume: r.volume,
        muted: r.muted,
        audio: index,
        sub: r.sub,
        ep: r.ep,
      ),
      RemoteCommand_SetSubtitle(:final index) => (
        pos: r.pos,
        paused: r.paused,
        volume: r.volume,
        muted: r.muted,
        audio: r.audio,
        sub: index,
        ep: r.ep,
      ),
      RemoteCommand_Next() => (
        pos: 0,
        paused: r.paused,
        volume: r.volume,
        muted: r.muted,
        audio: r.audio,
        sub: r.sub,
        ep: (r.ep + 1).clamp(1, 5),
      ),
      RemoteCommand_Previous() => (
        pos: 0,
        paused: r.paused,
        volume: r.volume,
        muted: r.muted,
        audio: r.audio,
        sub: r.sub,
        ep: (r.ep - 1).clamp(1, 5),
      ),
      RemoteCommand_Stop() => r,
    };
  }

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
  Future<List<Release>> indexerSearch(
    String serviceId,
    String term, {
    List<int> categories = const [],
    int offset = 0,
  }) async {
    if (term.trim().isEmpty || offset > 0) return const [];
    // Everything here is TV.
    if (categories.isNotEmpty && !categories.contains(5000)) return const [];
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
    int? tmdbId,
    bool is4K = false,
  }) => MediaRequest(
    id: 'seerr:$id',
    serviceId: 'seerr',
    nativeId: id,
    kind: kind,
    tmdbId: tmdbId ?? 1000 + id,
    title: title,
    year: year,
    posterUrl: null,
    status: status,
    availability: availability,
    requestedBy: by,
    requestedAt: _s(_today.subtract(Duration(minutes: minutesAgo))),
    seasons: Int32List.fromList(seasons),
    is4K: is4K,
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
      tmdbId: x.tmdbId,
      is4K: x.is4K,
    );
  }

  @override
  Future<RequestsResponse> requests({int take = 200}) async => RequestsResponse(
    requests: _requests.take(take).toList(),
    hasMore: _requests.length > take,
    errors: const [],
  );

  @override
  Future<void> approveRequest(MediaRequest request) async =>
      _setStatus(request, RequestStatus.approved, Availability.processing);

  @override
  Future<void> declineRequest(MediaRequest request) async =>
      _setStatus(request, RequestStatus.declined, Availability.unknown);

  @override
  Future<void> deleteRequest(MediaRequest request) async {
    _requests.removeWhere((x) => x.id == request.id);
    _discoverRequested.remove(request.tmdbId);
  }

  @override
  Future<List<DiscoverItem>> discover(
    String serviceId,
    String term, {
    bool ratings = false,
  }) async {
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
          genres: const ['Drama'],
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
  Future<RequestOptions> requestOptions(String serviceId) async =>
      const RequestOptions(movie4K: false, series4K: false);

  @override
  Future<void> requestMedia(
    DiscoverItem item, {
    String? seasons,
    bool is4K = false,
  }) async {
    _discoverRequested.add(item.tmdbId);
    _requests.insert(
      0,
      _req(
        _nextRequestId++,
        item.kind,
        item.title,
        item.year ?? 0,
        RequestStatus.approved,
        Availability.processing,
        'You',
        0,
        tmdbId: item.tmdbId,
        is4K: is4K,
        // Demo shows have two seasons.
        seasons: item.kind != MediaKind.series
            ? const []
            : switch (seasons) {
                'first' => const [1],
                'latest' => const [2],
                _ => const [1, 2],
              },
      ),
    );
  }

  // -- Discover ---------------------------------------------------------------

  var _nextRequestId = 30;
  final _discoverAdded = <int>{};
  final _discoverRequested = <int>{};

  /// Fictional titles: id, kind, title, year, rating, logline, library id.
  static const _catalog =
      <(int, MediaKind, String, int, double, String, String?)>[
        (
          9001,
          MediaKind.movie,
          'The Cartographer’s Daughter',
          2026,
          7.9,
          'A mapmaker’s daughter follows her late father’s unfinished charts into a valley that no survey has ever recorded.',
          null,
        ),
        (
          9002,
          MediaKind.series,
          'Lowlight',
          2026,
          8.3,
          'Night-shift paramedics in a coastal city where the power fails every evening at nine.',
          null,
        ),
        (
          9003,
          MediaKind.movie,
          'Glasswork',
          2025,
          7.1,
          'A glassblower’s apprentice is asked to copy a piece that should not exist.',
          'x:glass',
        ),
        (
          9004,
          MediaKind.series,
          'Saltmarsh',
          2021,
          8.6,
          'Two families share one tidal island and a hundred years of grudges.',
          'x:salt',
        ),
        (
          9005,
          MediaKind.movie,
          'Fieldnotes',
          2026,
          6.8,
          'An ornithologist records a birdsong that seems to answer back.',
          null,
        ),
        (
          9006,
          MediaKind.series,
          'The Quiet Orbit',
          2025,
          7.7,
          'The last crew of a decommissioned station refuses to come home.',
          null,
        ),
        (
          9007,
          MediaKind.movie,
          'Kilnfire',
          2026,
          7.4,
          'A potter returns to her hometown the summer the old kiln is lit again.',
          null,
        ),
        (
          9008,
          MediaKind.movie,
          'Northbound Freight',
          2025,
          6.9,
          'Three strangers ride a cargo train across a frozen plateau.',
          null,
        ),
        (
          9009,
          MediaKind.series,
          'Paper Moons',
          2026,
          7.2,
          'A pop-up bookshop moves to a new town every month, and so does its secret.',
          'x:paper',
        ),
        (
          9010,
          MediaKind.series,
          'Common Ground',
          2026,
          7.0,
          'A community garden becomes the centre of a small town election.',
          null,
        ),
        (
          9011,
          MediaKind.movie,
          'Second Tide',
          2027,
          0,
          'A sequel nobody expected: the harbour pilot is back, and so is the storm.',
          null,
        ),
        (
          9012,
          MediaKind.series,
          'Static Bloom',
          2027,
          0,
          'A radio host starts receiving calls from next week.',
          null,
        ),
        (
          9013,
          MediaKind.movie,
          'Overpass',
          2026,
          6.4,
          'A heist planned on the one bridge in town that never has traffic.',
          null,
        ),
        (
          9014,
          MediaKind.movie,
          'Run the Ridge',
          2025,
          6.6,
          'A mountain courier has one night to cross the border on foot.',
          null,
        ),
        (
          9015,
          MediaKind.movie,
          'Uncle Bram’s Wedding',
          2026,
          7.0,
          'Every relative has a plan to stop the wedding. None of them work.',
          null,
        ),
        (
          9016,
          MediaKind.movie,
          'The Tidy Ones',
          2025,
          6.2,
          'Two rival home organisers are booked for the same chaotic house.',
          null,
        ),
        (
          9017,
          MediaKind.movie,
          'Beneath the Chalk',
          2026,
          8.1,
          'Divers map the flooded chalk mines under a sleepy market town.',
          null,
        ),
        (
          9018,
          MediaKind.movie,
          'Small Engines',
          2025,
          7.6,
          'A year inside the last repair shop that will fix anything.',
          null,
        ),
        (
          9019,
          MediaKind.series,
          'Ferrous',
          2026,
          7.8,
          'A detective in an iron-mining town where everyone owes the mine something.',
          null,
        ),
        (
          9020,
          MediaKind.movie,
          'Nightjar',
          2024,
          7.3,
          'A night-time courier is followed by a bird that won’t leave.',
          'x:night',
        ),
      ];

  static const _rows = <(String, String, List<int>)>[
    ('trending', 'Trending now', [9001, 9002, 9003, 9004, 9005, 9006, 9020]),
    ('popular-movies', 'Popular movies', [9007, 9008, 9001, 9013, 9020, 9014]),
    ('popular-series', 'Popular series', [9002, 9006, 9010, 9009, 9004, 9019]),
    ('upcoming-movies', 'Upcoming movies', [9011, 9007, 9005]),
    ('upcoming-series', 'Upcoming series', [9012, 9010, 9019]),
    ('genre-movie-28', 'Action', [9014, 9013, 9008]),
    ('genre-movie-35', 'Comedy', [9015, 9016, 9007]),
    ('genre-movie-99', 'Documentaries', [9017, 9018]),
  ];

  DiscoverTitle _discoverTitle(int id) {
    final (_, kind, title, year, rating, overview, libraryId) = _catalog
        .firstWhere((c) => c.$1 == id);
    final downloading = {'x:glass', 'x:paper', 'x:night'};
    final state = libraryId != null
        ? (downloading.contains(libraryId)
              ? DiscoverState.downloading
              : DiscoverState.available)
        : _discoverAdded.contains(id)
        ? DiscoverState.wanted
        : _discoverRequested.contains(id) || id == 9008
        ? DiscoverState.requested
        : DiscoverState.missing;
    return DiscoverTitle(
      kind: kind,
      tmdbId: id,
      title: title,
      year: year,
      overview: overview,
      rating: rating > 0 ? rating : null,
      genres: [kind == MediaKind.series ? 'Drama' : 'Adventure'],
      originalLanguage: 'English',
      state: state,
      libraryId: libraryId,
      seerrId: 'seerr',
    );
  }

  @override
  Future<DiscoverResponse> discoverHome({bool ratings = false}) async =>
      DiscoverResponse(
        rows: [
          for (final (id, title, ids) in _rows)
            DiscoverRow(
              id: id,
              title: title,
              items: [for (final i in ids) _discoverTitle(i)],
            ),
        ],
        errors: const [],
      );

  @override
  Future<SearchResult> discoverLookup(
    String serviceId,
    DiscoverTitle title,
  ) async => SearchResult(
    serviceId: serviceId,
    kind: title.kind,
    title: title.title,
    year: title.year,
    overview: title.overview,
    posterUrl: title.posterUrl,
    remoteId: '${title.tmdbId}',
    alreadyAdded: title.libraryId != null,
    genres: title.genres,
    payload: 'discover:${title.tmdbId}',
  );

  @override
  Future<List<DiscoverTitle>> discoverMore(
    String serviceId,
    String rowId,
    int page, {
    bool ratings = false,
  }) async => page > 2
      ? const []
      : [
          for (final (_, _, ids) in _rows)
            for (final i in ids) _discoverTitle(i),
        ];

  @override
  Future<List<DiscoverTitle>> discoverBrowse(
    String serviceId,
    DiscoverQuery query,
    int page, {
    bool ratings = false,
  }) async => page > 1
      ? const []
      : [
          for (final c in _catalog)
            if (c.$2 == query.kind) _discoverTitle(c.$1),
        ];

  @override
  Future<WantedResponse> wanted(bool cutoff) async => WantedResponse(
    errors: const [],
    items: cutoff
        ? const []
        : [
            WantedItem(
              id: 'sonarr:w105',
              serviceId: 'sonarr',
              kind: MediaKind.series,
              title: 'Harbor Lights',
              subtitle: 'S01E05 · Breakwater',
              targetId: 105,
            ),
          ],
  );

  // -- Activity ---------------------------------------------------------------

  @override
  Future<ActivityResponse> activity(DateTime since) async =>
      const ActivityResponse(events: [], errors: []);
}
