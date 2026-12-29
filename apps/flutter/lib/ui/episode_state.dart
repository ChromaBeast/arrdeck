import '../src/rust/api/models.dart';

/// The queue row downloading [e], if any. Matched by the series id the *arr
/// reports, so duplicate or translated titles don't mix up.
QueueItem? episodeDownload(MediaItem item, Episode e, List<QueueItem> queue) {
  for (final q in queue) {
    // A finished download stays until the episode reports its file.
    if (q.arrLink?.serviceId != item.serviceId ||
        q.arrLink?.mediaId != item.nativeId) {
      continue;
    }
    final m = RegExp(r'^S(\d+)E(\d+)').firstMatch(q.subtitle ?? '');
    if (m != null &&
        int.parse(m[1]!) == e.season &&
        int.parse(m[2]!) == e.number) {
      return q;
    }
  }
  return null;
}

/// Whether [e] belongs under the episode filter [pick]; null shows everything.
bool matchesEpisode(Episode e, String? pick, [DateTime? now]) {
  final aired =
      e.airDate != null &&
      e.airDate! * 1000 <= (now ?? DateTime.now()).millisecondsSinceEpoch;
  return switch (pick) {
    'missing' => !e.hasFile && e.monitored && aired,
    'ondisk' => e.hasFile,
    'unaired' => !e.hasFile && !aired,
    'unmonitored' => !e.monitored,
    _ => true,
  };
}

String downloadLabel(QueueStatus s) => switch (s) {
  QueueStatus.downloading => 'Downloading',
  QueueStatus.stalled => 'Stalled',
  QueueStatus.checking => 'Checking',
  QueueStatus.importing => 'Importing',
  QueueStatus.warning => 'Needs attention',
  QueueStatus.failed => 'Failed',
  QueueStatus.queued => 'Queued',
  QueueStatus.paused => 'Paused',
  QueueStatus.completed => 'In queue',
  QueueStatus.unknown => 'Unknown',
};
