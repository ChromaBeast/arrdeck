import 'package:arrdeck/src/rust/api/models.dart';
import 'package:arrdeck/ui/queue_state.dart';
import 'package:flutter_test/flutter_test.dart';

const _gb = 1073741824;

QueueItem item(
  String id,
  QueueStatus status, {
  double progress = .5,
  int? eta,
  String? message,
  String? outputPath,
  int? mediaId,
  bool downloader = true,
  TransferProtocol protocol = TransferProtocol.torrent,
}) => QueueItem(
  id: id,
  serviceId: 'qbit',
  title: id,
  status: status,
  progress: progress,
  sizeBytes: BigInt.from(2 * _gb),
  remainingBytes: BigInt.from(2 * _gb * (1 - progress)),
  etaSeconds: eta == null ? null : BigInt.from(eta),
  transferProtocol: protocol,
  clientName: 'qBittorrent',
  message: message,
  arrLink: outputPath == null && mediaId == null
      ? null
      : ArrLink(
          serviceId: 'sonarr',
          queueId: 1,
          mediaId: mediaId,
          outputPath: outputPath,
        ),
  downloaderLink: downloader
      ? DownloaderLink(serviceId: 'qbit', nativeId: id)
      : null,
);

void main() {
  group('plainReason', () {
    test('drops a repeated "Import failed:" prefix', () {
      expect(
        plainReason('Import failed: no video file in the download.'),
        'No video file in the download',
      );
    });

    test('rewrites known *arr messages', () {
      expect(
        plainReason(
          'No files found are eligible for import in /downloads/Show.S01E01',
        ),
        'No usable file in the download',
      );
      expect(
        plainReason('Not an upgrade for existing episode file(s)'),
        'You already have this in the same or better quality',
      );
      expect(plainReason('Sample'), 'Only a sample was downloaded');
      expect(
        plainReason(
          'Found archive file, might need to be extracted (has a rar file)',
        ),
        'The download is still packed in a RAR archive',
      );
    });

    test('keeps unknown messages and ignores empty ones', () {
      expect(plainReason('Disk on fire'), 'Disk on fire');
      expect(plainReason('   '), isNull);
      expect(plainReason(null), isNull);
    });

    test('does not mistake words that merely contain "rar"', () {
      expect(plainReason('Library folder missing'), 'Library folder missing');
    });
  });

  group('queueState', () {
    test('stalled says why, by protocol', () {
      expect(
        queueState(item('a', QueueStatus.stalled)).reason,
        'No peers are sending data',
      );
      expect(
        queueState(
          item('a', QueueStatus.stalled, protocol: TransferProtocol.usenet),
        ).reason,
        'No data is arriving',
      );
    });

    test('failed tells import failures from download failures', () {
      expect(
        queueState(item('a', QueueStatus.failed, progress: 1)).label,
        'Import failed',
      );
      expect(
        queueState(item('a', QueueStatus.failed, progress: .2)).label,
        'Download failed',
      );
    });

    test('queued names the client', () {
      expect(
        queueState(item('a', QueueStatus.queued)).sentence,
        'Queued. Waiting in qBittorrent',
      );
    });
  });

  test('queueDetail shows progress in words', () {
    expect(
      queueDetail(item('a', QueueStatus.downloading, progress: .75)),
      '75% · 1.5 GB of 2.0 GB',
    );
    expect(
      queueDetail(item('a', QueueStatus.paused, progress: .46)),
      'Paused at 46%',
    );
    expect(
      queueDetail(item('a', QueueStatus.stalled, progress: .12)),
      'Stalled at 12%, no peers are sending data',
    );
  });

  test('paused downloads keep their progress bar once started', () {
    expect(showsProgress(item('a', QueueStatus.paused, progress: .3)), isTrue);
    expect(showsProgress(item('a', QueueStatus.paused, progress: 0)), isFalse);
    expect(showsProgress(item('a', QueueStatus.importing)), isFalse);
  });

  test('actions are offered only when they can work', () {
    final failed = item(
      'a',
      QueueStatus.failed,
      progress: 1,
      outputPath: '/dl/a',
      mediaId: 7,
    );
    expect(canRetryImport(failed), isTrue);
    expect(canOpenMedia(failed), isTrue);
    expect(canPause(failed), isFalse);
    expect(
      canRetryImport(item('b', QueueStatus.failed, progress: 1)),
      isFalse,
      reason: 'no output path to scan',
    );
    expect(canPause(item('c', QueueStatus.downloading)), isTrue);
    expect(
      canPause(item('d', QueueStatus.downloading, downloader: false)),
      isFalse,
    );
    expect(canOpenMedia(item('e', QueueStatus.downloading)), isFalse);
  });

  test('sortQueue puts problems first, then soonest-done downloads', () {
    final sorted = sortQueue([
      item('queued', QueueStatus.queued),
      item('slow', QueueStatus.downloading, eta: 900),
      item('paused', QueueStatus.paused),
      item('failed', QueueStatus.failed),
      item('fast', QueueStatus.downloading, eta: 60),
      item('importing', QueueStatus.importing),
      item('stalled', QueueStatus.stalled),
      item('warning', QueueStatus.warning),
    ]);
    expect(sorted.map((i) => i.id), [
      'failed',
      'warning',
      'stalled',
      'fast',
      'slow',
      'importing',
      'queued',
      'paused',
    ]);
  });

  test('queueSemantics reads the row as a sentence', () {
    expect(
      queueSemantics(item('Glasswork', QueueStatus.downloading, eta: 240)),
      'Glasswork. 50% · 1.0 GB of 2.0 GB. 4 min left',
    );
  });
}
