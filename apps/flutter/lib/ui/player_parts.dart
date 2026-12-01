// Pieces of the player overlay that don't depend on the video engine, so they can be tested.

import 'package:material_ui/material_ui.dart';

import '../data/playback.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import 'widgets.dart';

/// Seek bar with chapter ticks, and a trickplay thumbnail above the thumb while dragging.
class SeekBar extends StatelessWidget {
  const SeekBar({
    super.key,
    required this.value,
    required this.duration,
    this.chapters = const [],
    this.trickplay,
    this.dragging = false,
    this.onChanged,
    this.onChangeEnd,
  });

  /// 0..1.
  final double value;
  final double duration;
  final List<Chapter> chapters;
  final Trickplay? trickplay;
  final bool dragging;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  static const _inset = 6.0;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth - 2 * _inset;
        final secs = v * duration;
        final chapter = dragging ? chapterAt(chapters, secs) : null;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                activeTrackColor: C.accent,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: _inset,
                  elevation: 0,
                  pressedElevation: 0,
                ),
                overlayShape: SliderComponentShape.noOverlay,
                trackShape: const RectangularSliderTrackShape(),
              ),
              child: Slider(
                value: v,
                onChanged: duration > 0 ? onChanged : null,
                onChangeEnd: onChangeEnd,
              ),
            ),
            if (duration > 0)
              for (final c in chapters)
                if (c.startSecs > 1 && c.startSecs < duration - 1)
                  Positioned(
                    key: ValueKey('chapter-${c.startSecs}'),
                    left: _inset + w * (c.startSecs / duration) - 1,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 2,
                          height: 6,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
            if (dragging && (trickplay != null || chapter != null))
              Positioned(
                left: (_inset + w * v - 90).clamp(0, box.maxWidth - 180),
                bottom: 28,
                width: 180,
                child: IgnorePointer(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trickplay != null)
                        TrickplayThumb(trickplay: trickplay!, secs: secs),
                      if (chapter != null && chapter.name.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            chapter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.meta.copyWith(color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One trickplay thumbnail, cut out of its tile image.
class TrickplayThumb extends StatelessWidget {
  const TrickplayThumb({
    super.key,
    required this.trickplay,
    required this.secs,
    this.width = 180,
  });
  final Trickplay trickplay;
  final double secs;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = trickplay;
    final cell = trickplayCell(t, secs);
    if (cell == null || t.width <= 0 || t.height <= 0) {
      return const SizedBox.shrink();
    }
    final tw = t.width.toDouble(), th = t.height.toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: width,
        height: width * th / tw,
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: tw,
            height: th,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: 0,
                minHeight: 0,
                maxWidth: tw * t.tileWidth,
                maxHeight: th * t.tileHeight,
                child: Transform.translate(
                  offset: Offset(-cell.col * tw, -cell.row * th),
                  child: Image.network(
                    trickplayUrl(t, cell.tile),
                    fit: BoxFit.none,
                    alignment: Alignment.topLeft,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.black),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Skip intro" and friends.
class SkipButton extends StatelessWidget {
  const SkipButton({super.key, required this.segment, required this.onTap});
  final MediaSegment segment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              skipLabel(segment.kind),
              style: T.label.copyWith(color: Colors.black),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.skip_next, size: 18, color: Colors.black),
          ],
        ),
      ),
    ),
  );
}

/// The next episode, with a countdown that plays it.
class UpNextCard extends StatelessWidget {
  const UpNextCard({
    super.key,
    required this.next,
    required this.seconds,
    required this.onPlay,
    required this.onCancel,
  });
  final JellyfinItem next;
  final int seconds;
  final VoidCallback onPlay, onCancel;

  @override
  Widget build(BuildContext context) => Container(
    width: 300,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: C.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Up next in $seconds s', style: T.meta),
        const SizedBox(height: 4),
        Text(
          next.subtitle ?? next.title,
          style: T.label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Btn(
                'Play now',
                kind: BtnKind.primary,
                compact: true,
                expand: true,
                onTap: onPlay,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Btn(
                'Cancel',
                compact: true,
                expand: true,
                onTap: onCancel,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Audio, subtitles, quality and speed.
class PlaybackPanel extends StatelessWidget {
  const PlaybackPanel({
    super.key,
    required this.info,
    required this.audioIndex,
    required this.subtitleIndex,
    required this.rate,
    required this.onAudio,
    required this.onSubtitle,
    required this.onQuality,
    required this.onRate,
    required this.onClose,
    this.busy = false,
  });
  final PlaybackInfo info;
  final int? audioIndex;

  /// -1 = off.
  final int subtitleIndex;
  final double rate;
  final ValueChanged<MediaTrack> onAudio;
  final ValueChanged<MediaTrack?> onSubtitle;
  final ValueChanged<int?> onQuality;
  final ValueChanged<double> onRate;
  final VoidCallback onClose;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final audio = audioTracks(info);
    final subs = subtitleTracks(info);
    final cap = info.maxBitrate?.toInt();
    Widget section(
      String title,
      List<(String, String?, bool, VoidCallback)> rows,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
          child: Text(title, style: T.meta),
        ),
        RowList(
          children: [
            for (final (label, note, on, tap) in rows)
              Tappable(
                onTap: busy ? null : tap,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: T.secText),
                          if (note != null) Text(note, style: T.meta),
                        ],
                      ),
                    ),
                    if (on) const Icon(Icons.check, size: 16, color: C.accent),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
    return Container(
      width: 300,
      color: C.surface,
      child: SafeArea(
        left: false,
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
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.only(right: 12),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: C.secondary,
                        ),
                      ),
                    ),
                  GestureDetector(
                    onTap: onClose,
                    child: const Icon(
                      Icons.close,
                      size: 20,
                      color: C.secondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(streamLabel(info), style: T.meta),
              if (audio.isNotEmpty)
                section('Audio', [
                  for (final t in audio)
                    (
                      trackLabel(t),
                      null,
                      t.index == audioIndex,
                      () => onAudio(t),
                    ),
                ]),
              section('Subtitles', [
                ('Off', null, subtitleIndex < 0, () => onSubtitle(null)),
                for (final t in subs)
                  (
                    trackLabel(t),
                    t.index == info.burnedSubtitle
                        ? 'Burned in'
                        : subtitleRoute(info, t) == SubtitleRoute.burnIn
                        ? 'Will be burned in'
                        : null,
                    t.index == subtitleIndex,
                    () => onSubtitle(t),
                  ),
              ]),
              section('Quality', [
                for (final (bps, label) in qualityOptions)
                  (
                    label,
                    bps == null
                        ? (info.bitrate != null
                              ? 'Source, ${mbps(info.bitrate!.toInt())}'
                              : 'Source')
                        : null,
                    bps == cap,
                    () => onQuality(bps),
                  ),
              ]),
              section('Speed', [
                for (final r in speedOptions)
                  (speedLabel(r), null, r == rate, () => onRate(r)),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
