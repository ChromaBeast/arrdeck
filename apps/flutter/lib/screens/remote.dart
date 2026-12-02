import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/widgets.dart';

/// Audio and subtitle tracks of what another session is playing.
final remoteTracksProvider = FutureProvider.autoDispose
    .family<List<MediaTrack>, (String, String)>((ref, key) {
      return ref.watch(backendProvider).itemTracks(key.$1, key.$2);
    });

/// Control another Jellyfin session: seek, play/pause, next/previous, volume, tracks, stop.
class RemotePage extends ConsumerStatefulWidget {
  const RemotePage({
    super.key,
    required this.sessionId,
    required this.serviceId,
  });
  final String sessionId, serviceId;
  @override
  ConsumerState<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends ConsumerState<RemotePage> {
  double? drag;
  double? volumeDrag;

  /// Whether the session says it takes [command] (unknown lists allow everything).
  bool _can(NowPlaying n, String command) =>
      n.supportedCommands.isEmpty || n.supportedCommands.contains(command);

  Future<void> _send(RemoteCommand c) async {
    try {
      await ref
          .read(backendProvider)
          .remoteControl(widget.serviceId, widget.sessionId, c);
      if (mounted) ref.invalidate(dashboardProvider);
    } catch (_) {
      if (mounted) {
        toast(
          context,
          'Couldn’t control this device. Check its connection and permissions.',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(dashboardProvider).value;
    final n = d?.nowPlaying
        .where(
          (x) =>
              x.sessionId == widget.sessionId &&
              x.serviceId == widget.serviceId,
        )
        .firstOrNull;
    final wide = isWide(context);

    Widget body;
    if (n == null) {
      body = d == null
          ? const SizedBox(height: 120)
          : const CenterMessage(
              'Playback ended',
              body: 'Nothing is playing on this device any more.',
            );
    } else {
      final run = n.runtimeSecs?.toInt() ?? 0;
      final pos = n.positionSecs.toInt();
      final shownPos = drag != null ? (drag! * run).round() : pos;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(n.device, style: T.title),
          const SizedBox(height: 4),
          Text('${n.user}, ${n.client}', style: T.sec),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Poster(url: n.imageUrl, seed: n.title, width: 96, height: 144),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n.title, style: T.section),
                    Text(prettySub(null, n.subtitle), style: T.sec),
                    const SizedBox(height: 4),
                    Text(switch (n.playMethod) {
                      'Transcode' => 'Transcoding',
                      'DirectStream' => 'Direct stream',
                      _ => 'Direct play',
                    }, style: T.meta),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              activeTrackColor: C.accent,
              inactiveTrackColor: C.line,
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
              value: run > 0 ? ((drag ?? pos / run)).clamp(0.0, 1.0) : 0,
              onChanged: run > 0 ? (v) => setState(() => drag = v) : null,
              onChangeEnd: (v) {
                _send(
                  RemoteCommand.seek(
                    positionSecs: BigInt.from((v * run).round()),
                  ),
                );
                setState(() => drag = null);
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(fmtClock(shownPos), style: T.meta.copyWith(color: C.text)),
              if (run > 0) Text(fmtClock(run), style: T.meta),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _round(
                Icons.skip_previous,
                () => _send(const RemoteCommand.previous()),
                tooltip: 'Previous',
              ),
              const SizedBox(width: 24),
              _round(
                Icons.replay_10,
                () => _send(
                  RemoteCommand.seek(
                    positionSecs: BigInt.from((pos - 10).clamp(0, 1 << 30)),
                  ),
                ),
              ),
              const SizedBox(width: 32),
              GestureDetector(
                onTap: () => _send(const RemoteCommand.playPause()),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: C.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    n.paused ? Icons.play_arrow : Icons.pause,
                    color: C.onAccent,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(width: 32),
              _round(
                Icons.forward_30,
                () => _send(
                  RemoteCommand.seek(
                    positionSecs: BigInt.from(
                      run > 0 ? (pos + 30).clamp(0, run) : pos + 30,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 24),
              _round(
                Icons.skip_next,
                () => _send(const RemoteCommand.next()),
                tooltip: 'Next',
              ),
            ],
          ),
          if (n.volume != null && _can(n, 'SetVolume')) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                _round(
                  n.muted ? Icons.volume_off : Icons.volume_down,
                  _can(n, 'ToggleMute')
                      ? () => _send(const RemoteCommand.toggleMute())
                      : () {},
                  size: 24,
                  tooltip: n.muted ? 'Unmute' : 'Mute',
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Slider(
                    value: (volumeDrag ?? n.volume!.toDouble()).clamp(0, 100),
                    max: 100,
                    activeColor: n.muted ? C.meta : C.accent,
                    inactiveColor: C.line,
                    onChanged: (v) => setState(() => volumeDrag = v),
                    onChangeEnd: (v) async {
                      await _send(RemoteCommand.setVolume(level: v.round()));
                      if (mounted) setState(() => volumeDrag = null);
                    },
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '${(volumeDrag ?? n.volume!.toDouble()).round()}',
                    style: T.meta,
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ],
          if (n.itemId != null) _tracks(n),
          const SizedBox(height: 32),
          Btn(
            'Stop playback',
            kind: BtnKind.danger,
            expand: true,
            onTap: () async {
              await _send(const RemoteCommand.stop());
              if (context.mounted) Navigator.of(context).maybePop();
            },
          ),
        ],
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 520 : double.infinity),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: BackLink('Overview'),
                ),
                const SizedBox(height: 24),
                body,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _round(
    IconData i,
    VoidCallback onTap, {
    double size = 32,
    String? tooltip,
  }) {
    final b = GestureDetector(
      onTap: onTap,
      child: Icon(i, size: size, color: C.text),
    );
    return tooltip == null ? b : Tooltip(message: tooltip, child: b);
  }

  Widget _tracks(NowPlaying n) {
    final canAudio = _can(n, 'SetAudioStreamIndex');
    final canSubs = _can(n, 'SetSubtitleStreamIndex');
    if (!canAudio && !canSubs) return const SizedBox.shrink();
    final tracks =
        ref.watch(remoteTracksProvider((n.serviceId, n.itemId!))).value ??
        const <MediaTrack>[];
    final audio = tracks.where((t) => t.kind == TrackKind.audio).toList();
    final subs = tracks.where((t) => t.kind == TrackKind.subtitle).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canAudio && audio.length > 1) ...[
          const SizedBox(height: 24),
          Text('Audio', style: T.meta),
          const SizedBox(height: 8),
          ChipScroller<int>(
            value: n.audioIndex ?? audio.first.index,
            onChanged: (i) => _send(RemoteCommand.setAudio(index: i)),
            options: [for (final t in audio) (t.index, t.label, null)],
          ),
        ],
        if (canSubs && subs.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Subtitles', style: T.meta),
          const SizedBox(height: 8),
          ChipScroller<int>(
            value: n.subtitleIndex ?? -1,
            onChanged: (i) => _send(RemoteCommand.setSubtitle(index: i)),
            options: [
              (-1, 'Off', null),
              for (final t in subs) (t.index, t.label, null),
            ],
          ),
        ],
      ],
    );
  }
}
