import 'package:material_ui/material_ui.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../src/rust/api/models.dart';
import '../theme.dart';
import 'nav.dart';
import 'queue_state.dart';
import 'widgets.dart';

/// A download as it appears on Overview and on the phone Queue.
class QueueRow extends StatelessWidget {
  const QueueRow({super.key, required this.item, this.onTap});
  final QueueItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final state = queueState(item);
    final moving =
        item.status == QueueStatus.downloading && item.speedBps != null;
    final bar = showsProgress(item);
    final detailColor = switch (item.status) {
      QueueStatus.downloading ||
      QueueStatus.paused ||
      QueueStatus.checking => C.meta,
      _ => state.color,
    };
    final row = Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Poster(url: item.posterUrl, seed: item.title, width: 40, height: 58),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        style: T.row,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (moving && item.etaSeconds != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '${fmtEta(item.etaSeconds!.toInt())} left',
                          style: T.tab(T.secText),
                        ),
                      ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        prettySub(item.mediaKind, item.subtitle),
                        style: T.sec,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (moving)
                      Text(
                        fmtSpeed(item.speedBps!.toInt()),
                        style: T.tab(T.meta),
                      ),
                  ],
                ),
                if (bar) ...[
                  const SizedBox(height: 8),
                  Bar2(item.progress, color: barColor(item)),
                ],
                const SizedBox(height: 4),
                Text(
                  queueDetail(item),
                  style: (detailColor == C.meta ? T.tab(T.meta) : T.meta)
                      .copyWith(color: detailColor),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label: queueSemantics(item),
      excludeSemantics: true,
      child: onTap == null ? row : Tappable(onTap: onTap, child: row),
    );
  }
}

/// Accent while moving, amber when stalled, grey when paused.
Color barColor(QueueItem i) => switch (i.status) {
  QueueStatus.stalled => C.warning,
  QueueStatus.paused || QueueStatus.checking => C.meta,
  _ => C.accent,
};

/// Phone queue row: tap for actions, or swipe left for Pause and Remove.
class SwipeQueueRow extends StatelessWidget {
  const SwipeQueueRow({
    super.key,
    required this.item,
    required this.onTap,
    required this.onPause,
    required this.onRemove,
  });
  final QueueItem item;
  final VoidCallback onTap;
  final VoidCallback onPause;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final paused = item.status == QueueStatus.paused;
    return Slidable(
      key: ValueKey(item.id),
      endActionPane: ActionPane(
        motion: const ScrollMotion(),
        extentRatio: 0.45,
        children: [
          if (canPause(item))
            CustomSlidableAction(
              onPressed: (_) => onPause(),
              backgroundColor: C.raised,
              foregroundColor: C.text,
              padding: EdgeInsets.zero,
              child: Text(paused ? 'Resume' : 'Pause', style: T.secText),
            ),
          CustomSlidableAction(
            onPressed: (_) => onRemove(),
            backgroundColor: C.error,
            foregroundColor: C.onAccent,
            padding: EdgeInsets.zero,
            child: Text('Remove', style: T.secText.copyWith(color: C.onAccent)),
          ),
        ],
      ),
      child: Material(
        color: C.surface,
        child: QueueRow(item: item, onTap: onTap),
      ),
    );
  }
}

class UpcomingRow extends StatelessWidget {
  const UpcomingRow({
    super.key,
    required this.entry,
    this.showDay = false,
    this.onTap,
  });
  final CalendarEntry entry;
  final bool showDay;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.fromMillisecondsSinceEpoch(
      entry.airDate * 1000,
      isUtc: true,
    );
    final allDay = entry.airDate % 86400 == 0 && entry.kind != MediaKind.series;
    final local = d.toLocal();
    final time = allDay
        ? 'All day'
        : '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final endOfToday = today.add(const Duration(days: 1));
    final status = entry.hasFile
        ? ('On disk', C.success)
        : (local.isBefore(endOfToday) && entry.kind != MediaKind.artist
              ? ('Missing', C.warning)
              : null);
    final day = showDay
        ? (DateTime(local.year, local.month, local.day) == today
              ? 'Today'
              : weekday(local))
        : null;
    return Tappable(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (day != null) Text(day, style: T.meta),
                Text(
                  time,
                  style: allDay
                      ? T.secText
                      : T.row.copyWith(fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: T.row,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  prettySub(entry.kind, entry.subtitle),
                  style: T.sec,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (status != null)
            Text(status.$1, style: T.sec.copyWith(color: status.$2)),
        ],
      ),
    );
  }
}

const weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
String weekday(DateTime d) => weekdays[d.weekday - 1].substring(0, 3);
String longDay(DateTime d) =>
    '${weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';

/// An *arr service that has a problem.
class ProblemPanel extends StatelessWidget {
  const ProblemPanel({super.key, required this.failure, this.onFix});
  final ServiceFailure failure;
  final VoidCallback? onFix;

  @override
  Widget build(BuildContext context) => Panel(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.error_outline, size: 20, color: C.error),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${failure.serviceName} is not connected', style: T.row),
                const SizedBox(height: 4),
                Text(failure.message, style: T.sec),
              ],
            ),
          ),
          if (onFix != null)
            GestureDetector(
              onTap: onFix,
              child: Text('Fix', style: T.sec.copyWith(color: C.accent)),
            ),
        ],
      ),
    ),
  );
}
