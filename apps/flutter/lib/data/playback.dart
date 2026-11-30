// Pure helpers for the Jellyfin player: quality options, segments, trickplay tiles and
// mapping Jellyfin tracks to the local player's. Kept free of media_kit so they can be tested.

import '../src/rust/api/models.dart';

/// Bitrate caps offered in the player. `null` is original quality.
const qualityOptions = <(int?, String)>[
  (null, 'Original'),
  (20000000, '20 Mbps'),
  (8000000, '8 Mbps'),
  (4000000, '4 Mbps'),
  (1500000, '1.5 Mbps'),
];

const speedOptions = <double>[0.5, 0.75, 1, 1.25, 1.5, 2];

String speedLabel(double r) => '${r == r.roundToDouble() ? r.toInt() : r}×';

String methodLabel(PlayMethod m) => switch (m) {
  PlayMethod.directPlay => 'Direct play',
  PlayMethod.directStream => 'Direct stream',
  PlayMethod.transcode => 'Transcoding',
};

/// "1080p HEVC, direct play" / "720p H264, transcoding at 4 Mbps".
String streamLabel(PlaybackInfo i) {
  final parts = <String>[
    if (i.videoLabel != null && i.videoLabel!.isNotEmpty) i.videoLabel!,
    i.playMethod == PlayMethod.transcode && i.maxBitrate != null
        ? 'transcoding at ${mbps(i.maxBitrate!.toInt())}'
        : methodLabel(i.playMethod).toLowerCase(),
  ];
  return parts.join(', ');
}

String mbps(int bps) {
  final m = bps / 1e6;
  return '${m >= 10 || m == m.roundToDouble() ? m.round() : m.toStringAsFixed(1)} Mbps';
}

/// The segment worth a skip button at [secs], if any.
MediaSegment? activeSegment(List<MediaSegment> segments, double secs) {
  for (final s in segments) {
    if (s.kind == SegmentKind.unknown || s.kind == SegmentKind.commercial) {
      continue;
    }
    // Don't offer a skip in the last second of a segment.
    if (secs >= s.startSecs && secs < s.endSecs - 1) return s;
  }
  return null;
}

String skipLabel(SegmentKind k) => switch (k) {
  SegmentKind.intro => 'Skip intro',
  SegmentKind.recap => 'Skip recap',
  SegmentKind.preview => 'Skip preview',
  SegmentKind.outro => 'Skip credits',
  _ => 'Skip',
};

/// Whether to show the "Up next" countdown: inside the credits, or in the last 30 s
/// when the server has no credits marker.
bool nearEnd({
  required double secs,
  required double duration,
  required List<MediaSegment> segments,
}) {
  if (duration <= 0) return false;
  final outro = segments.where((s) => s.kind == SegmentKind.outro).firstOrNull;
  if (outro != null) {
    return secs >= outro.startSecs && secs < duration - 0.5;
  }
  return duration - secs <= 30 && duration - secs > 0.5;
}

/// Which tile and where in it holds the thumbnail for [secs].
({int tile, int col, int row})? trickplayCell(Trickplay t, double secs) {
  if (t.thumbnailCount <= 0 || t.intervalMs <= 0) return null;
  final per = t.tileWidth * t.tileHeight;
  if (per <= 0) return null;
  final idx = (secs * 1000 ~/ t.intervalMs).clamp(0, t.thumbnailCount - 1);
  final within = idx % per;
  return (
    tile: idx ~/ per,
    col: within % t.tileWidth,
    row: within ~/ t.tileWidth,
  );
}

String trickplayUrl(Trickplay t, int tile) =>
    t.urlTemplate.replaceFirst('{index}', '$tile');

/// Chapter containing [secs].
Chapter? chapterAt(List<Chapter> chapters, double secs) {
  Chapter? found;
  for (final c in chapters) {
    if (c.startSecs <= secs) found = c;
  }
  return found;
}

List<MediaTrack> audioTracks(PlaybackInfo i) =>
    i.tracks.where((t) => t.kind == TrackKind.audio).toList();

List<MediaTrack> subtitleTracks(PlaybackInfo i) =>
    i.tracks.where((t) => t.kind == TrackKind.subtitle).toList();

/// How the player should show a subtitle [t] for the stream in [i].
enum SubtitleRoute {
  /// Inside the file the player is reading (direct play).
  embedded,

  /// Loaded from [MediaTrack.url].
  url,

  /// Needs a new stream with the subtitle burned into the video.
  burnIn,
}

SubtitleRoute subtitleRoute(PlaybackInfo i, MediaTrack t) {
  if (t.url != null) return SubtitleRoute.url;
  if (i.playMethod == PlayMethod.directPlay && t.position != null) {
    return SubtitleRoute.embedded;
  }
  return SubtitleRoute.burnIn;
}

/// Audio can be switched locally only when the player reads the original file.
bool audioIsLocal(PlaybackInfo i, MediaTrack t) =>
    i.playMethod == PlayMethod.directPlay && t.position != null;

String trackLabel(MediaTrack t) {
  final extra = [if (t.isForced) 'forced'];
  return extra.isEmpty ? t.label : '${t.label} (${extra.join(', ')})';
}

/// Short time left: "12 min left", "45 s left".
String timeLeft(int secs) =>
    secs >= 60 ? '${(secs / 60).round()} min left' : '$secs s left';
