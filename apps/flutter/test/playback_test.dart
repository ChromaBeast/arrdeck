import 'package:arrdeck/data/demo.dart';
import 'package:arrdeck/data/playback.dart';
import 'package:arrdeck/data/providers.dart';
import 'package:arrdeck/screens/detail.dart';
import 'package:arrdeck/screens/remote.dart';
import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/theme.dart';
import 'package:arrdeck/ui/continue_watching.dart';
import 'package:arrdeck/ui/nav.dart';
import 'package:arrdeck/ui/player_parts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

MediaTrack _track(
  int index,
  TrackKind kind,
  String label, {
  int? position,
  String? url,
  bool text = true,
}) => MediaTrack(
  index: index,
  kind: kind,
  label: label,
  isDefault: false,
  isForced: false,
  isExternal: url != null,
  isText: text,
  position: position,
  url: url,
);

PlaybackInfo _info({
  PlayMethod method = PlayMethod.directPlay,
  int? cap,
  int? burned,
}) => PlaybackInfo(
  serviceId: 'jf',
  itemId: 'e4',
  title: 'Harbor Lights',
  streamUrl: 'http://x',
  resumeSecs: BigInt.zero,
  tracks: [
    _track(1, TrackKind.audio, 'English 5.1', position: 0),
    _track(2, TrackKind.audio, 'Commentary', position: 1),
    _track(3, TrackKind.subtitle, 'English PGS', position: 0, text: false),
    _track(4, TrackKind.subtitle, 'English SRT', url: 'http://x/sub.srt'),
  ],
  playMethod: method,
  audioIndex: 1,
  burnedSubtitle: burned,
  maxBitrate: cap == null ? null : BigInt.from(cap),
  bitrate: BigInt.from(12000000),
  videoLabel: '1080p HEVC',
  chapters: const [],
  segments: const [],
);

void main() {
  setUpAll(loadFont);

  group('playback helpers', () {
    const segs = [
      MediaSegment(kind: SegmentKind.intro, startSecs: 30, endSecs: 90),
      MediaSegment(kind: SegmentKind.commercial, startSecs: 100, endSecs: 130),
      MediaSegment(kind: SegmentKind.outro, startSecs: 2700, endSecs: 2880),
    ];

    test('skip button only inside intro, recap, preview or credits', () {
      expect(activeSegment(segs, 10), isNull);
      expect(activeSegment(segs, 45)?.kind, SegmentKind.intro);
      expect(activeSegment(segs, 89.5), isNull);
      expect(activeSegment(segs, 110), isNull);
      expect(skipLabel(activeSegment(segs, 2750)!.kind), 'Skip credits');
    });

    test('up next shows in the credits, or the last 30 s without them', () {
      expect(nearEnd(secs: 2600, duration: 2880, segments: segs), isFalse);
      expect(nearEnd(secs: 2701, duration: 2880, segments: segs), isTrue);
      expect(nearEnd(secs: 2840, duration: 2880, segments: const []), isFalse);
      expect(nearEnd(secs: 2860, duration: 2880, segments: const []), isTrue);
      expect(nearEnd(secs: 10, duration: 0, segments: const []), isFalse);
    });

    test('trickplay cells walk the tile grid', () {
      const t = Trickplay(
        width: 320,
        height: 180,
        tileWidth: 10,
        tileHeight: 10,
        thumbnailCount: 250,
        intervalMs: 10000,
        urlTemplate: 'http://jf/Videos/i/Trickplay/320/{index}.jpg?k=1',
      );
      expect(trickplayCell(t, 0), (tile: 0, col: 0, row: 0));
      expect(trickplayCell(t, 125), (tile: 0, col: 2, row: 1));
      expect(trickplayCell(t, 1005), (tile: 1, col: 0, row: 0));
      // Past the last thumbnail clamps to it.
      expect(trickplayCell(t, 99999), (tile: 2, col: 9, row: 4));
      expect(trickplayUrl(t, 2), 'http://jf/Videos/i/Trickplay/320/2.jpg?k=1');
    });

    test('subtitles: embedded in direct play, by URL, or burned in', () {
      final direct = _info();
      final hls = _info(method: PlayMethod.transcode, cap: 4000000);
      final pgs = direct.tracks[2], srt = direct.tracks[3];
      expect(subtitleRoute(direct, pgs), SubtitleRoute.embedded);
      expect(subtitleRoute(direct, srt), SubtitleRoute.url);
      expect(subtitleRoute(hls, pgs), SubtitleRoute.burnIn);
      expect(audioIsLocal(direct, direct.tracks[1]), isTrue);
      expect(audioIsLocal(hls, hls.tracks[1]), isFalse);
    });

    test('labels', () {
      expect(streamLabel(_info()), '1080p HEVC, direct play');
      expect(
        streamLabel(_info(method: PlayMethod.transcode, cap: 1500000)),
        '1080p HEVC, transcoding at 1.5 Mbps',
      );
      expect(mbps(20000000), '20 Mbps');
      expect(speedLabel(1.25), '1.25×');
      expect(speedLabel(2), '2×');
      expect(timeLeft(1490), '25 min left');
    });
  });

  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(fontFamily: kFont),
    home: Scaffold(backgroundColor: C.canvas, body: child),
  );

  testWidgets('playback panel lists tracks, quality and speed', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    MediaTrack? audio, sub;
    var subtitleOff = false;
    int? quality = -1;
    double? rate;
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.centerRight,
          child: PlaybackPanel(
            info: _info(method: PlayMethod.transcode, cap: 4000000, burned: 3),
            audioIndex: 1,
            subtitleIndex: 3,
            rate: 1,
            onAudio: (t) => audio = t,
            onSubtitle: (t) => t == null ? subtitleOff = true : sub = t,
            onQuality: (q) => quality = q,
            onRate: (r) => rate = r,
            onClose: () {},
          ),
        ),
      ),
    );
    expect(find.text('1080p HEVC, transcoding at 4 Mbps'), findsOneWidget);
    expect(find.text('Burned in'), findsOneWidget);
    expect(find.text('Source, 12 Mbps'), findsOneWidget);
    await tester.tap(find.text('Commentary'));
    await tester.tap(find.text('English SRT'));
    await tester.tap(find.text('Off'));
    await tester.tap(find.text('Original'));
    await tester.tap(find.text('1.5×'));
    expect(audio?.index, 2);
    expect(sub?.index, 4);
    expect(subtitleOff, isTrue);
    expect(quality, isNull);
    expect(rate, 1.5);
  });

  testWidgets('seek bar marks chapters; up next counts down', (tester) async {
    var played = false, cancelled = false;
    await tester.pumpWidget(
      host(
        Column(
          children: [
            const SizedBox(
              width: 400,
              child: SeekBar(
                value: .5,
                duration: 600,
                chapters: [
                  Chapter(name: 'Opening', startSecs: 0),
                  Chapter(name: 'Act 2', startSecs: 200),
                  Chapter(name: 'Act 3', startSecs: 400),
                ],
                dragging: true,
              ),
            ),
            const SizedBox(height: 40),
            UpNextCard(
              next: JellyfinItem(
                serviceId: 'jf',
                itemId: 'e5',
                itemType: 'Episode',
                title: 'Harbor Lights',
                subtitle: 'S01E05 · Breakwater',
                positionSecs: BigInt.zero,
                played: false,
                favorite: false,
              ),
              seconds: 7,
              onPlay: () => played = true,
              onCancel: () => cancelled = true,
            ),
          ],
        ),
      ),
    );
    // The chapter at 0 s isn't drawn; the two inside are.
    expect(find.byKey(const ValueKey('chapter-200.0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chapter-400.0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chapter-0.0')), findsNothing);
    // Dragging at 50 % (300 s) shows the chapter name.
    expect(find.text('Act 2'), findsOneWidget);
    expect(find.text('Up next in 7 s'), findsOneWidget);
    await tester.tap(find.text('Play now'));
    await tester.tap(find.text('Cancel'));
    expect(played && cancelled, isTrue);
  });

  test('demo backend keeps resume points and played state', () async {
    final b = DemoBackend();
    final p = await b.playback('Harbor Lights', 2025, 1, 4);
    expect(p.resumeSecs.toInt(), 150);
    expect(p.segments.first.kind, SegmentKind.intro);
    expect((await b.nextEpisode('jf', p.seriesId!, p.itemId))?.itemId, 'e5');
    PlaybackReport at(double s, ReportEvent e) => PlaybackReport(
      event: e,
      serviceId: 'jf',
      itemId: 'e4',
      playMethod: PlayMethod.directPlay,
      positionSecs: s,
      paused: false,
    );
    await b.reportPlayback(at(300, ReportEvent.progress));
    expect(
      (await b.playItem('jf', 'e4', const PlaybackOptions())).resumeSecs,
      BigInt.from(300),
    );
    await b.reportPlayback(at(590, ReportEvent.stopped));
    final cw = await b.continueWatching();
    expect(cw.resume.any((i) => i.itemId == 'e4'), isFalse);
    final burned = await b.playItem(
      'jf',
      'e4',
      const PlaybackOptions(burnSubtitle: 3),
    );
    expect(burned.playMethod, PlayMethod.transcode);
    expect(burned.burnedSubtitle, 3);
  });

  testWidgets('overview shows continue watching from Jellyfin', (tester) async {
    await pumpApp(tester, phone);
    expect(find.text('Continue watching'), findsOneWidget);
    expect(find.byType(ContinueCard), findsWidgets);
    expect(find.text('S1 E4, The Fog Bell · 7 min left'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('title page marks watched and favourite', (tester) async {
    await pumpApp(tester, phone);
    final container = ProviderScope.containerOf(appContext(tester));
    final lib = await tester.runAsync(
      () => container.read(backendProvider).library(MediaKind.movie),
    );
    openPage(
      appContext(tester),
      DetailPage(item: lib!.items.firstWhere((i) => i.title == 'Nightjar')),
    );
    await settle(tester);
    expect(find.text('Resume 40:10'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.tap(find.text('Mark watched'));
    await settle(tester);
    expect(find.text('Mark unwatched'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite));
    await settle(tester);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('remote sets volume and audio track', (tester) async {
    await pumpApp(tester, phone);
    openPage(
      appContext(tester),
      const RemotePage(sessionId: 's1', serviceId: 'jf'),
    );
    await settle(tester);
    expect(find.text('70'), findsOneWidget);
    expect(find.byTooltip('Next'), findsOneWidget);
    expect(find.text('Director commentary'), findsOneWidget);
    await tester.tap(find.text('Director commentary'));
    await settle(tester);
    final backend = ProviderScope.containerOf(appContext(tester))
        .read(backendProvider);
    final d = await tester.runAsync(backend.dashboard);
    expect(d!.nowPlaying.first.audioIndex, 2);
    await tester.tap(find.byTooltip('Mute'));
    await settle(tester);
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    await unmount(tester);
  });
}
