import 'dart:ui' show Color;

import '../src/rust/api/models.dart';
import '../theme.dart';
import 'nav.dart';
import 'widgets.dart';

/// How a download is doing, in words a person can act on.
class QueueState {
  const QueueState(this.label, this.color, [this.reason]);

  /// One or two words: "Downloading", "Stalled", "Import failed".
  final String label;
  final Color color;

  /// Why, in plain words, when there is something to explain.
  final String? reason;

  /// "Import failed. No video file in the download." or just the label.
  String get sentence => reason == null ? label : '$label. $reason';
}

bool isProblem(QueueItem i) =>
    i.status == QueueStatus.failed || i.status == QueueStatus.warning;

/// Downloading, stalled, checking or importing: something is happening.
bool isActive(QueueItem i) => i.status.index <= QueueStatus.importing.index;

/// The bar is worth showing: the download has started and isn't finished.
bool showsProgress(QueueItem i) => switch (i.status) {
  QueueStatus.downloading ||
  QueueStatus.stalled ||
  QueueStatus.checking => true,
  QueueStatus.paused => i.progress > 0,
  _ => false,
};

bool canPause(QueueItem i) =>
    i.downloaderLink != null &&
    switch (i.status) {
      QueueStatus.downloading ||
      QueueStatus.stalled ||
      QueueStatus.queued ||
      QueueStatus.paused => true,
      _ => false,
    };

/// Sonarr/Radarr/Lidarr can be asked to import it again.
bool canRetryImport(QueueItem i) =>
    isProblem(i) &&
    i.progress >= 1 &&
    (i.arrLink?.outputPath?.isNotEmpty ?? false);

/// The queue item knows which series / movie / artist it belongs to.
bool canOpenMedia(QueueItem i) => i.arrLink?.mediaId != null;

String mediaNoun(MediaKind? k) => switch (k) {
  MediaKind.movie => 'movie',
  MediaKind.artist => 'artist',
  _ => 'series',
};

QueueState queueState(QueueItem i) {
  final reason = plainReason(i.message);
  return switch (i.status) {
    QueueStatus.downloading => const QueueState('Downloading', C.accent),
    QueueStatus.stalled => QueueState(
      'Stalled',
      C.warning,
      i.transferProtocol == TransferProtocol.usenet
          ? 'No data is arriving'
          : 'No peers are sending data',
    ),
    QueueStatus.checking => const QueueState('Checking files', C.secondary),
    QueueStatus.importing => QueueState(
      'Importing',
      C.success,
      reason != null && reason.toLowerCase() != 'importing' ? reason : null,
    ),
    QueueStatus.warning => QueueState('Needs attention', C.warning, reason),
    QueueStatus.failed => QueueState(
      i.progress >= 1 || i.arrLink?.outputPath != null
          ? 'Import failed'
          : 'Download failed',
      C.error,
      reason,
    ),
    QueueStatus.queued => QueueState(
      'Queued',
      C.secondary,
      i.clientName == null ? null : 'Waiting in ${i.clientName}',
    ),
    QueueStatus.paused => const QueueState('Paused', C.secondary),
    QueueStatus.completed => const QueueState('Done', C.success),
    QueueStatus.unknown => QueueState('Unknown', C.meta, reason),
  };
}

/// One line under the bar: "72% · 1.7 of 2.4 GB", "Paused at 38%", or the state.
String queueDetail(QueueItem i) {
  final pct = '${(i.progress * 100).floor()}%';
  final size = i.sizeBytes.toInt();
  final done = (size - i.remainingBytes.toInt()).clamp(0, size);
  return switch (i.status) {
    QueueStatus.downloading when size > 0 =>
      '$pct · ${fmtSize(done)} of ${fmtSize(size)}',
    QueueStatus.downloading => pct,
    QueueStatus.stalled =>
      'Stalled at $pct, ${queueState(i).reason!.toLowerCase()}',
    QueueStatus.paused when i.progress > 0 => 'Paused at $pct',
    QueueStatus.checking => 'Checking files, $pct',
    _ => queueState(i).sentence,
  };
}

/// What a screen reader says for the row.
String queueSemantics(QueueItem i) {
  final sub = prettySub(i.mediaKind, i.subtitle);
  final parts = [
    i.title,
    if (sub.isNotEmpty) sub,
    queueDetail(i),
    if (isActive(i) && i.etaSeconds != null)
      '${fmtEta(i.etaSeconds!.toInt())} left',
  ];
  return parts.join('. ');
}

int _rank(QueueItem i) => switch (i.status) {
  QueueStatus.failed => 0,
  QueueStatus.warning => 1,
  QueueStatus.stalled => 2,
  QueueStatus.downloading => 3,
  QueueStatus.checking => 4,
  QueueStatus.importing => 5,
  QueueStatus.queued => 6,
  QueueStatus.paused => 7,
  QueueStatus.completed => 8,
  QueueStatus.unknown => 9,
};

/// Problems first, then what is moving (soonest done first), then waiting.
List<QueueItem> sortQueue(Iterable<QueueItem> items) {
  final indexed = items.indexed.toList();
  int eta(QueueItem i) => i.etaSeconds?.toInt() ?? 1 << 40;
  indexed.sort((a, b) {
    final r = _rank(a.$2).compareTo(_rank(b.$2));
    if (r != 0) return r;
    if (a.$2.status == QueueStatus.downloading) {
      final e = eta(a.$2).compareTo(eta(b.$2));
      if (e != 0) return e;
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final (_, i) in indexed) i];
}

/// Known Sonarr/Radarr/Lidarr messages rewritten in plain words.
const _plain = <(String, String)>[
  ('no files found are eligible for import', 'No usable file in the download'),
  ('no video files were found', 'No video file in the download'),
  ('no audio files were found', 'No audio file in the download'),
  ('not an upgrade', 'You already have this in the same or better quality'),
  (
    'not a custom format upgrade',
    'You already have this in the same or better quality',
  ),
  ('is a sample', 'Only a sample was downloaded'),
  ('sample file', 'Only a sample was downloaded'),
  ('unable to parse', 'The file name couldn’t be matched to a title'),
  ('unknown series', 'The release couldn’t be matched to a series'),
  ('unknown movie', 'The release couldn’t be matched to a movie'),
  (
    'matched to series by id',
    'The release was matched by ID only. Import it by hand in Sonarr',
  ),
  ('episode file already imported', 'This episode was already imported'),
  ('were not imported or missing', 'Some episodes in the release are missing'),
  ('rar file', 'The download is still packed in a RAR archive'),
  ('rar archive', 'The download is still packed in a RAR archive'),
  ('download client is unavailable', 'The download client isn’t reachable'),
  ('not enough free space', 'Not enough free disk space'),
  ('access to the path', 'Permission denied on the download folder'),
  ('permission denied', 'Permission denied on the download folder'),
];

/// Turns a raw *arr message into something short and readable.
/// Drops a leading "Import failed:" (the label already says it) and known
/// jargon. Unknown messages are kept as they are.
String? plainReason(String? message) {
  if (message == null) return null;
  var m = message.trim();
  if (m.isEmpty) return null;
  m = m.replaceFirst(
    RegExp(
      r'^(import failed|download failed|failed)\s*[:.,-]\s*',
      caseSensitive: false,
    ),
    '',
  );
  final lower = m.toLowerCase();
  if (lower == 'sample') return 'Only a sample was downloaded';
  for (final (needle, plain) in _plain) {
    if (lower.contains(needle)) return plain;
  }
  if (m.isEmpty) return null;
  m = m[0].toUpperCase() + m.substring(1);
  return m.endsWith('.') ? m.substring(0, m.length - 1) : m;
}
