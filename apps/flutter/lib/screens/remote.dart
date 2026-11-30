import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/widgets.dart';

/// Control another Jellyfin session: seek, play/pause, stop.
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

  Future<void> _send(RemoteCommand c) async {
    try {
      await ref
          .read(backendProvider)
          .remoteControl(widget.serviceId, widget.sessionId, c);
      ref.invalidate(dashboardProvider);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(dashboardProvider).value;
    final n = d?.nowPlaying
        .where((x) => x.sessionId == widget.sessionId)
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
                    Text('Direct play', style: T.meta),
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
            ],
          ),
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

  Widget _round(IconData i, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Icon(i, size: 32, color: C.text),
  );
}
