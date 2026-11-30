import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/widgets.dart';

Future<void> openPlayer(
  BuildContext context, {
  required String title,
  int? year,
  int? season,
  int? number,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          PlayerPage(title: title, year: year, season: season, number: number),
    ),
  );
}

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.title,
    this.year,
    this.season,
    this.number,
  });
  final String title;
  final int? year, season, number;
  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final Player player = Player();
  late final VideoController video = VideoController(player);
  PlaybackInfo? info;
  String? error;
  bool controls = true, panel = false;
  Timer? _hide;
  final _subs = <StreamSubscription<dynamic>>[];
  Duration pos = Duration.zero, dur = Duration.zero;
  bool playing = true;
  bool get _mobile => defaultTargetPlatformIsMobile;
  double? drag;

  @override
  void initState() {
    super.initState();
    if (_mobile) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    _subs.addAll([
      player.stream.position.listen(
        (p) => mounted ? setState(() => pos = p) : null,
      ),
      player.stream.duration.listen(
        (d) => mounted ? setState(() => dur = d) : null,
      ),
      player.stream.playing.listen(
        (p) => mounted ? setState(() => playing = p) : null,
      ),
    ]);
    _open();
    _poke();
  }

  Future<void> _open() async {
    try {
      final i = await ref
          .read(backendProvider)
          .playback(widget.title, widget.year, widget.season, widget.number);
      if (!mounted) return;
      setState(() => info = i);
      await player.open(
        Media(i.streamUrl, start: Duration(seconds: i.resumeSecs.toInt())),
      );
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  void _poke() {
    _hide?.cancel();
    setState(() => controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && playing && !panel) setState(() => controls = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    player.dispose();
    if (_mobile) {
      SystemChrome.setPreferredOrientations([]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void _seekBy(int secs) {
    final t = pos + Duration(seconds: secs);
    player.seek(
      t < Duration.zero
          ? Duration.zero
          : (dur > Duration.zero && t > dur ? dur : t),
    );
    _poke();
  }

  String _label(String? title, String? lang, String id) =>
      (title?.isNotEmpty ?? false)
      ? title!
      : (lang?.isNotEmpty ?? false)
      ? lang!
      : 'Track $id';

  Widget _icon(IconData i, VoidCallback onTap, {double size = 28}) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(i, size: size, color: Colors.white),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final i = info;
    final total = dur.inSeconds.toDouble();
    final value = drag ?? (total > 0 ? pos.inSeconds / total : 0).toDouble();
    final left = Duration(
      seconds:
          (total - (drag != null ? drag! * total : pos.inSeconds.toDouble()))
              .round()
              .clamp(0, 1 << 30),
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () =>
            controls && !panel ? setState(() => controls = false) : _poke(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Video(
              controller: video,
              controls: NoVideoControls,
              fill: Colors.black,
            ),
            if (error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    error!,
                    style: T.body,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            if (error == null && i == null)
              const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: C.secondary,
                ),
              ),
            AnimatedOpacity(
              opacity: controls ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: IgnorePointer(
                ignoring: !controls,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xB3000000),
                            Color(0x00000000),
                            Color(0x00000000),
                            Color(0xB3000000),
                          ],
                          stops: [0, .3, .65, 1],
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Column(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _icon(
                                  Icons.chevron_left,
                                  () => Navigator.of(context).pop(),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(widget.title, style: T.label),
                                        if (i?.subtitle != null)
                                          Text(
                                            prettySub(null, i!.subtitle),
                                            style: T.meta.copyWith(
                                              color: Colors.white70,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _labelled(
                                  Icons.replay,
                                  '10 s',
                                  () => _seekBy(-10),
                                ),
                                const SizedBox(width: 48),
                                _icon(
                                  playing ? Icons.pause : Icons.play_arrow,
                                  () {
                                    player.playOrPause();
                                    _poke();
                                  },
                                  size: 48,
                                ),
                                const SizedBox(width: 48),
                                _labelled(
                                  Icons.refresh,
                                  '30 s',
                                  () => _seekBy(30),
                                ),
                              ],
                            ),
                            const Spacer(),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2,
                                activeTrackColor: C.accent,
                                inactiveTrackColor: Colors.white24,
                                thumbColor: Colors.white,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                  elevation: 0,
                                  pressedElevation: 0,
                                ),
                                overlayShape: SliderComponentShape.noOverlay,
                                trackShape: const RectangularSliderTrackShape(),
                              ),
                              child: Slider(
                                value: value.clamp(0.0, 1.0),
                                onChanged: total > 0
                                    ? (v) => setState(() => drag = v)
                                    : null,
                                onChangeEnd: (v) {
                                  player.seek(
                                    Duration(seconds: (v * total).round()),
                                  );
                                  setState(() => drag = null);
                                  _poke();
                                },
                              ),
                            ),
                            Row(
                              children: [
                                Text(
                                  fmtClock(
                                    (drag != null
                                            ? drag! * total
                                            : pos.inSeconds.toDouble())
                                        .round(),
                                  ),
                                  style: T.meta.copyWith(color: Colors.white),
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  '-${fmtClock(left.inSeconds)}',
                                  style: T.meta.copyWith(color: Colors.white70),
                                ),
                                const Spacer(),
                                Text(
                                  '${(video.player.state.height ?? 0) > 0 ? '${video.player.state.height}p, ' : ''}direct play',
                                  style: T.meta.copyWith(color: Colors.white70),
                                ),
                                const SizedBox(width: 8),
                                _icon(
                                  Icons.closed_caption_outlined,
                                  () => setState(() => panel = true),
                                  size: 22,
                                ),
                                _icon(
                                  Icons.graphic_eq,
                                  () => setState(() => panel = true),
                                  size: 22,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (panel) _panel(),
          ],
        ),
      ),
    );
  }

  Widget _labelled(IconData icon, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          children: [
            Icon(icon, size: 32, color: Colors.white),
            Text(label, style: T.meta.copyWith(color: Colors.white)),
          ],
        ),
      );

  Widget _panel() {
    final tracks = player.state.tracks;
    final cur = player.state.track;
    final audio = tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final subs = tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    Widget section(String title, List<(String, bool, VoidCallback)> rows) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
              child: Text(title, style: T.meta),
            ),
            RowList(
              children: [
                for (final (label, on, tap) in rows)
                  Tappable(
                    onTap: tap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(child: Text(label, style: T.secText)),
                        if (on)
                          const Icon(Icons.check, size: 16, color: C.accent),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: 300,
        color: C.surface,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Playback',
                        style: T.section.copyWith(fontSize: 18),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => panel = false),
                      child: const Icon(
                        Icons.close,
                        size: 20,
                        color: C.secondary,
                      ),
                    ),
                  ],
                ),
                if (audio.isNotEmpty)
                  section('Audio', [
                    for (final t in audio)
                      (
                        _label(t.title, t.language, t.id),
                        cur.audio == t,
                        () async {
                          await player.setAudioTrack(t);
                          setState(() {});
                        },
                      ),
                  ]),
                section('Subtitles', [
                  (
                    'Off',
                    cur.subtitle == SubtitleTrack.no(),
                    () async {
                      await player.setSubtitleTrack(SubtitleTrack.no());
                      setState(() {});
                    },
                  ),
                  for (final t in subs)
                    (
                      _label(t.title, t.language, t.id),
                      cur.subtitle == t,
                      () async {
                        await player.setSubtitleTrack(t);
                        setState(() {});
                      },
                    ),
                ]),
                section('Quality', [('Original, direct play', true, () {})]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool get defaultTargetPlatformIsMobile =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.android;
