import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/backend.dart';
import '../data/playback.dart';
import '../data/player_pip.dart';
import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/player_parts.dart';
import '../ui/widgets.dart';

/// Plays a movie, or an episode when [season] and [number] are given, found by title.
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

/// Plays a Jellyfin item directly (continue watching, next episode).
Future<void> openItem(
  BuildContext context, {
  required String serviceId,
  required String itemId,
  required String title,
  bool replace = false,
}) {
  final route = MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) =>
        PlayerPage(title: title, serviceId: serviceId, itemId: itemId),
  );
  final nav = Navigator.of(context, rootNavigator: true);
  return replace ? nav.pushReplacement(route) : nav.push(route);
}

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.title,
    this.year,
    this.season,
    this.number,
    this.serviceId,
    this.itemId,
  });
  final String title;
  final int? year, season, number;
  final String? serviceId, itemId;
  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final Player player = Player();
  late final VideoController video = VideoController(player);
  late final Backend backend = ref.read(backendProvider);
  PlaybackInfo? info;
  String? error;
  bool controls = true, panel = false, busy = false;
  Timer? _hide, _progress, _countdown, _startOverTimer;
  final _subs = <StreamSubscription<dynamic>>[];
  Duration pos = Duration.zero, dur = Duration.zero;
  bool playing = false;
  bool get _mobile => defaultTargetPlatformIsMobile;
  double? drag;
  double rate = 1;

  /// Jellyfin stream indexes the viewer picked; subtitle -1 = off.
  int? audioIndex;
  int subtitleIndex = -1;

  /// Set after (re)opening a stream until mpv has listed its tracks.
  bool _applyTracks = false;
  bool _started = false;
  bool _opening = false;
  static int _nextPipOwner = 0;
  final int _pipOwner = ++_nextPipOwner;
  PlayerPictureInPicture? _pip;
  bool _inPip = false;

  JellyfinItem? next;
  int? countdown;
  bool nextCancelled = false;
  bool startOver = false;

  String? _flash;
  Timer? _flashTimer;
  Offset? _tapAt;
  final _focus = FocusNode();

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
    if (defaultTargetPlatform == TargetPlatform.android) _configurePip();
    _subs.addAll([
      player.stream.position.listen((p) {
        if (!mounted) return;
        setState(() => pos = p);
        _checkEnd();
      }),
      player.stream.duration.listen(
        (d) => mounted ? setState(() => dur = d) : null,
      ),
      player.stream.playing.listen((p) {
        if (!mounted) return;
        final changed = p != playing;
        setState(() => playing = p);
        _syncPip();
        if (p && !_started) {
          _started = true;
          _report(ReportEvent.start);
        } else if (changed && _started) {
          _report(ReportEvent.progress);
        }
      }),
      player.stream.tracks.listen((_) => _onTracks()),
      player.stream.error.listen((_) {
        if (!mounted) return;
        setState(
          () => error = 'The stream stopped. Check the Jellyfin connection or try another quality.',
        );
        _syncPip();
      }),
      player.stream.completed.listen((done) {
        if (done) {
          _syncPip();
          if (next != null && !nextCancelled) _playNext();
        }
      }),
    ]);
    _progress = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_started && playing) _report(ReportEvent.progress);
    });
    _open();
    _poke();
  }

  Future<void> _configurePip() async {
    final pip = PlayerPictureInPicture.instance;
    if (!await pip.isSupported() || !mounted) return;
    pip.inPictureInPicture.addListener(_onPipModeChanged);
    _subs.add(
      pip.backgrounded.listen((owner) {
        if (mounted && owner == _pipOwner && !_inPip) {
          unawaited(player.pause());
        }
      }),
    );
    setState(() {
      _pip = pip;
      _inPip = pip.inPictureInPicture.value;
    });
    _syncPip();
  }

  bool get _pipReady =>
      playing &&
      info != null &&
      error == null &&
      !_opening &&
      !busy &&
      !player.state.completed;

  void _syncPip() {
    final pip = _pip;
    if (pip == null || !mounted || ModalRoute.isCurrentOf(context) == false)
      return;
    unawaited(pip.setPlayback(_pipOwner, playing: _pipReady));
  }

  void _onPipModeChanged() {
    final inPip = _pip?.inPictureInPicture.value ?? false;
    if (!mounted || inPip == _inPip) return;
    setState(() {
      _inPip = inPip;
      if (inPip) panel = false;
    });
    if (!inPip) _poke();
  }

  Future<void> _enterPip() async {
    final pip = _pip;
    if (pip == null || !_pipReady) return;
    await pip.setPlayback(_pipOwner, playing: true);
    if (!mounted) return;
    final entered = await pip.enter(_pipOwner);
    if (!entered && mounted) {
      toast(
        context,
        'Picture-in-picture is unavailable. Check the Android app settings.',
      );
    }
  }

  // -- Opening streams -------------------------------------------------------

  Future<void> _open() async {
    if (_opening || busy) return;
    _opening = true;
    setState(() => error = null);
    _syncPip();
    try {
      if (info != null) {
        final hadStarted = _started;
        _started = false;
        next = null;
        _countdown?.cancel();
        _countdown = null;
        countdown = null;
        nextCancelled = false;
        _startOverTimer?.cancel();
        if (hadStarted) await _report(ReportEvent.stopped);
        if (!mounted) return;
        await player.stop();
        if (!mounted) return;
      }
      final id = widget.itemId;
      final i = id != null
          ? await backend.playItem(
              widget.serviceId ?? '',
              id,
              const PlaybackOptions(),
            )
          : await backend.playback(
              widget.title,
              widget.year,
              widget.season,
              widget.number,
            );
      if (!mounted) return;
      final resume = i.resumeSecs.toInt();
      // Forced subtitles (foreign dialogue) are on unless the viewer turns them off.
      final forced = subtitleTracks(i)
          .where(
            (t) => t.isForced && subtitleRoute(i, t) != SubtitleRoute.burnIn,
          )
          .firstOrNull;
      setState(() {
        info = i;
        audioIndex = i.audioIndex;
        subtitleIndex = forced?.index ?? -1;
        startOver = resume > 0;
      });
      if (resume > 0) {
        _startOverTimer = Timer(const Duration(seconds: 8), () {
          if (mounted) setState(() => startOver = false);
        });
      }
      await _play(i, Duration(seconds: resume));
      _loadNext(i);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Check that this title is still available in Jellyfin and that your connection can play it.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _opening = false);
        _syncPip();
      }
    }
  }

  Future<void> _play(PlaybackInfo i, Duration at) async {
    _applyTracks = true;
    await player.open(Media(i.streamUrl, start: at));
    await player.setRate(rate);
  }

  /// Asks the server for a new stream (quality, audio or burned-in subtitle) and resumes there.
  Future<void> _reopen({
    int? maxBitrate,
    bool keepQuality = true,
    int? audio,
    int? burn,
  }) async {
    final i = info;
    if (i == null || busy) return;
    final at = pos;
    setState(() => busy = true);
    _syncPip();
    try {
      final cap = keepQuality ? i.maxBitrate : _big(maxBitrate);
      final n = await backend.playItem(
        i.serviceId,
        i.itemId,
        PlaybackOptions(
          maxBitrate: cap,
          audioIndex: audio ?? audioIndex,
          burnSubtitle: burn,
          mediaSourceId: i.mediaSourceId,
        ),
      );
      if (!mounted) return;
      await _report(ReportEvent.stopped);
      _started = false;
      setState(() {
        info = n;
        audioIndex = n.audioIndex ?? audioIndex;
        if (burn != null) subtitleIndex = burn;
      });
      await _play(n, at);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _syncPip();
      }
    }
  }

  BigInt? _big(int? n) => n == null ? null : BigInt.from(n);

  Future<void> _loadNext(PlaybackInfo i) async {
    final sid = i.seriesId;
    if (sid == null) return;
    try {
      final n = await backend.nextEpisode(i.serviceId, sid, i.itemId);
      if (mounted) setState(() => next = n);
    } catch (_) {
      // No next episode button, nothing else lost.
    }
  }

  // -- Tracks -----------------------------------------------------------------

  /// mpv's own tracks (not auto/no, not ones loaded from a URL), in file order.
  List<X> _embedded<X>(List<X> all, String Function(X) id) => all.where((t) {
    final i = id(t);
    return i != 'auto' &&
        i != 'no' &&
        !i.contains('://') &&
        !i.startsWith('data:') &&
        !i.startsWith('WEBVTT');
  }).toList();

  void _onTracks() {
    final i = info;
    if (!_applyTracks || i == null || !mounted) return;
    final tracks = player.state.tracks;
    if (tracks.audio.length <= 2 && tracks.subtitle.length <= 2) return;
    _applyTracks = false;
    if (i.playMethod == PlayMethod.directPlay) {
      final a = audioTracks(i).where((t) => t.index == audioIndex).firstOrNull;
      final local = _embedded(tracks.audio, (t) => t.id);
      if (a?.position != null && a!.position! < local.length) {
        player.setAudioTrack(local[a.position!]);
      }
    }
    // Keep the viewer's subtitle across stream changes; burned-in ones are part of the video.
    final s = subtitleTracks(i)
        .where((t) => t.index == subtitleIndex)
        .firstOrNull;
    if (s != null && i.burnedSubtitle != s.index) {
      _showSubtitle(i, s);
    } else if (s == null || i.burnedSubtitle == s.index) {
      player.setSubtitleTrack(SubtitleTrack.no());
    }
  }

  Future<void> _setAudio(MediaTrack t) async {
    final i = info;
    if (i == null) return;
    if (audioIsLocal(i, t)) {
      final local = _embedded(player.state.tracks.audio, (a) => a.id);
      if (t.position! < local.length) {
        await player.setAudioTrack(local[t.position!]);
      }
      setState(() => audioIndex = t.index);
    } else {
      setState(() => audioIndex = t.index);
      await _reopen(audio: t.index, burn: i.burnedSubtitle);
    }
    _report(ReportEvent.progress);
  }

  Future<void> _setSubtitle(MediaTrack? t) async {
    final i = info;
    if (i == null) return;
    if (t == null) {
      setState(() => subtitleIndex = -1);
      if (i.burnedSubtitle != null) {
        await _reopen();
      } else {
        await player.setSubtitleTrack(SubtitleTrack.no());
      }
    } else if (subtitleRoute(i, t) == SubtitleRoute.burnIn) {
      if (i.burnedSubtitle == t.index) return;
      await _reopen(burn: t.index);
    } else {
      setState(() => subtitleIndex = t.index);
      if (i.burnedSubtitle != null) {
        await _reopen();
      } else {
        await _showSubtitle(i, t);
      }
    }
    _report(ReportEvent.progress);
  }

  Future<void> _showSubtitle(PlaybackInfo i, MediaTrack t) async {
    final url = t.url;
    if (url != null) {
      if (url.startsWith('data:')) {
        final data = Uri.parse(url).data?.contentAsString() ?? '';
        await player.setSubtitleTrack(
          SubtitleTrack.data(data, title: t.label, language: t.language),
        );
      } else {
        await player.setSubtitleTrack(
          SubtitleTrack.uri(url, title: t.label, language: t.language),
        );
      }
    } else if (t.position != null) {
      final local = _embedded(player.state.tracks.subtitle, (s) => s.id);
      if (t.position! < local.length) {
        await player.setSubtitleTrack(local[t.position!]);
      }
    }
  }

  // -- Reporting --------------------------------------------------------------

  Future<void> _report(ReportEvent event) async {
    final i = info;
    if (i == null) return;
    try {
      await backend.reportPlayback(
        PlaybackReport(
          event: event,
          serviceId: i.serviceId,
          itemId: i.itemId,
          mediaSourceId: i.mediaSourceId,
          playSessionId: i.playSessionId,
          playMethod: i.playMethod,
          positionSecs: pos.inMilliseconds / 1000,
          runtimeSecs: dur > Duration.zero
              ? BigInt.from(dur.inSeconds)
              : i.runtimeSecs,
          paused: !playing,
          audioIndex: audioIndex,
          subtitleIndex: subtitleIndex,
        ),
      );
    } catch (_) {
      // Losing one report only costs a few seconds of resume position.
      debugPrint('Jellyfin progress report failed.');
    }
  }

  // -- Next episode -----------------------------------------------------------

  void _checkEnd() {
    final i = info;
    if (i == null || next == null || nextCancelled || busy) return;
    final near = nearEnd(
      secs: pos.inMilliseconds / 1000,
      duration: dur.inMilliseconds / 1000,
      segments: i.segments,
    );
    if (near && _countdown == null) {
      setState(() => countdown = 10);
      _countdown = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return t.cancel();
        if (!playing) return;
        final c = (countdown ?? 1) - 1;
        if (c <= 0) {
          t.cancel();
          _playNext();
        } else {
          setState(() => countdown = c);
        }
      });
    } else if (!near && _countdown != null) {
      _countdown?.cancel();
      _countdown = null;
      setState(() => countdown = null);
    }
  }

  void _playNext() {
    final n = next;
    if (n == null || !mounted) return;
    _countdown?.cancel();
    openItem(
      context,
      serviceId: n.serviceId,
      itemId: n.itemId,
      title: n.title,
      replace: true,
    );
  }

  void _cancelNext() {
    _countdown?.cancel();
    _countdown = null;
    setState(() {
      nextCancelled = true;
      countdown = null;
    });
  }

  // -- Controls ---------------------------------------------------------------

  void _poke() {
    _hide?.cancel();
    setState(() => controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && playing && !panel) setState(() => controls = false);
    });
  }

  void _seekTo(Duration t) {
    player.seek(
      t < Duration.zero
          ? Duration.zero
          : (dur > Duration.zero && t > dur ? dur : t),
    );
  }

  void _seekBy(int secs, {bool flash = false}) {
    _seekTo(pos + Duration(seconds: secs));
    if (flash) {
      _flashTimer?.cancel();
      setState(() => _flash = secs < 0 ? '−${-secs} s' : '+$secs s');
      _flashTimer = Timer(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _flash = null);
      });
    } else {
      _poke();
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      player.playOrPause();
    } else if (k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.keyJ) {
      _seekBy(-10);
    } else if (k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.keyL) {
      _seekBy(10);
    } else if (k == LogicalKeyboardKey.escape) {
      if (panel) {
        setState(() => panel = false);
      } else {
        Navigator.of(context).maybePop();
      }
    } else {
      return KeyEventResult.ignored;
    }
    _poke();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    if (_pip case final pip?) {
      pip.inPictureInPicture.removeListener(_onPipModeChanged);
      unawaited(pip.release(_pipOwner));
    }
    for (final t in [
      _hide,
      _progress,
      _countdown,
      _startOverTimer,
      _flashTimer,
    ]) {
      t?.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    if (_started) _report(ReportEvent.stopped);
    player.dispose();
    _focus.dispose();
    if (_mobile) {
      SystemChrome.setPreferredOrientations([]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  Widget _icon(
    IconData i,
    VoidCallback onTap, {
    double size = 28,
    String? tooltip,
  }) {
    final button = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(i, size: size, color: Colors.white),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final i = info;
    final total = dur.inMilliseconds / 1000;
    final cur = pos.inMilliseconds / 1000;
    final value = drag ?? (total > 0 ? cur / total : 0).toDouble();
    final shown = drag != null ? drag! * total : cur;
    final left = (total - shown).round().clamp(0, 1 << 30);
    final segment = i == null ? null : activeSegment(i.segments, cur);
    // With a next episode the countdown card replaces "Skip credits".
    final showSkip =
        segment != null &&
        !(segment.kind == SegmentKind.outro && next != null && !nextCancelled);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              controls && !panel ? setState(() => controls = false) : _poke(),
          onDoubleTapDown: _mobile ? (d) => _tapAt = d.localPosition : null,
          onDoubleTap: _mobile
              ? () {
                  final w = MediaQuery.sizeOf(context).width;
                  final x = _tapAt?.dx ?? w / 2;
                  if (x < w / 3) {
                    _seekBy(-10, flash: true);
                  } else if (x > w * 2 / 3) {
                    _seekBy(10, flash: true);
                  } else {
                    player.playOrPause();
                  }
                }
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(
                controller: video,
                controls: NoVideoControls,
                fill: Colors.black,
                pauseUponEnteringBackgroundMode: _pip == null,
              ),
              if (!_inPip) ...[
                if (error != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: CenterMessage(
                        'Couldn’t play this title',
                        body: error,
                        action: Btn(
                          'Try again',
                          kind: BtnKind.primary,
                          onTap: _open,
                        ),
                      ),
                    ),
                  ),
                if (error == null && (i == null || busy || _opening))
                  const Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: C.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: BrandLoader(size: 48, label: 'Buffering'),
                      ),
                    ),
                  ),
                if (_flash != null)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(_flash!, style: T.label),
                    ),
                  ),
                AnimatedOpacity(
                  opacity: controls ? 1 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  child: IgnorePointer(
                    ignoring: !controls,
                    child: _chrome(context, i, total, value, shown, left),
                  ),
                ),
                Positioned(
                  right: 24,
                  bottom: controls ? 110 : 32,
                  child: SafeArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (startOver)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _pill('Start from the beginning', () {
                              _seekTo(Duration.zero);
                              setState(() => startOver = false);
                            }),
                          ),
                        if (showSkip)
                          SkipButton(
                            segment: segment,
                            onTap: () => _seekTo(
                              Duration(
                                milliseconds: (segment.endSecs * 1000).round(),
                              ),
                            ),
                          ),
                        if (countdown != null && next != null)
                          UpNextCard(
                            next: next!,
                            seconds: countdown!,
                            onPlay: _playNext,
                            onCancel: _cancelNext,
                          ),
                      ],
                    ),
                  ),
                ),
                if (panel && i != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: PlaybackPanel(
                      info: i,
                      audioIndex: audioIndex,
                      subtitleIndex: subtitleIndex,
                      rate: rate,
                      busy: busy,
                      onClose: () => setState(() => panel = false),
                      onAudio: _setAudio,
                      onSubtitle: _setSubtitle,
                      onQuality: (bps) {
                        if (bps == i.maxBitrate?.toInt()) return;
                        // Original quality plays the file itself, which can show image
                        // subtitles without burning them in.
                        _reopen(
                          maxBitrate: bps,
                          keepQuality: false,
                          burn: bps == null ? null : i.burnedSubtitle,
                        );
                      },
                      onRate: (r) {
                        setState(() => rate = r);
                        player.setRate(r);
                      },
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(String label, VoidCallback onTap) => Material(
    color: Colors.black54,
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(label, style: T.label),
      ),
    ),
  );

  Widget _chrome(
    BuildContext context,
    PlaybackInfo? i,
    double total,
    double value,
    double shown,
    int left,
  ) {
    final sub = i?.subtitle;
    return Stack(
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _icon(
                      Icons.chevron_left,
                      () => Navigator.of(context).pop(),
                      tooltip: 'Close',
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(i?.title ?? widget.title, style: T.label),
                            if (sub != null)
                              Text(
                                prettySub(null, sub),
                                style: T.meta.copyWith(color: Colors.white70),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_pip != null && _pipReady)
                      _icon(
                        Icons.picture_in_picture_alt,
                        _enterPip,
                        size: 24,
                        tooltip: 'Picture in picture',
                      ),
                    if (next != null)
                      _icon(
                        Icons.skip_next,
                        _playNext,
                        size: 24,
                        tooltip: 'Next episode',
                      ),
                  ],
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _labelled(Icons.replay, '10 s', () => _seekBy(-10)),
                    const SizedBox(width: 48),
                    _icon(
                      playing ? Icons.pause : Icons.play_arrow,
                      () {
                        player.playOrPause();
                        _poke();
                      },
                      size: 48,
                      tooltip: playing ? 'Pause' : 'Play',
                    ),
                    const SizedBox(width: 48),
                    _labelled(Icons.refresh, '30 s', () => _seekBy(30)),
                  ],
                ),
                const Spacer(),
                SeekBar(
                  value: value,
                  duration: total,
                  chapters: i?.chapters ?? const [],
                  trickplay: i?.trickplay,
                  dragging: drag != null,
                  onChanged: (v) {
                    _hide?.cancel();
                    setState(() => drag = v);
                  },
                  onChangeEnd: (v) {
                    _seekTo(Duration(milliseconds: (v * total * 1000).round()));
                    setState(() => drag = null);
                    _poke();
                  },
                ),
                Row(
                  children: [
                    Text(
                      fmtClock(shown.round()),
                      style: T.meta.copyWith(color: Colors.white),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '-${fmtClock(left)}',
                      style: T.meta.copyWith(color: Colors.white70),
                    ),
                    const Spacer(),
                    if (i != null)
                      Flexible(
                        child: Text(
                          [
                            streamLabel(i),
                            if (rate != 1) speedLabel(rate),
                          ].join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.meta.copyWith(color: Colors.white70),
                        ),
                      ),
                    const SizedBox(width: 8),
                    _icon(
                      Icons.closed_caption_outlined,
                      () => setState(() => panel = true),
                      size: 22,
                      tooltip: 'Subtitles',
                    ),
                    _icon(
                      Icons.tune,
                      () => setState(() => panel = true),
                      size: 22,
                      tooltip: 'Audio, quality and speed',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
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
}

bool get defaultTargetPlatformIsMobile =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.android;
