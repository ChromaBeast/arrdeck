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
    // A download that is simply moving needs no pill; anything else says why.
    final pill = item.status != QueueStatus.downloading;
    final detail = switch (item.status) {
      QueueStatus.downloading =>
        moving
            ? '${queueDetail(item)} · ${fmtSpeed(item.speedBps!.toInt())}'
            : queueDetail(item),
      QueueStatus.stalled || QueueStatus.checking => queueDetail(item),
      QueueStatus.paused => item.progress > 0 ? queueDetail(item) : null,
      _ => state.reason,
    };
    final detailColor = switch (item.status) {
      QueueStatus.downloading ||
      QueueStatus.checking ||
      QueueStatus.queued => C.meta,
      _ => state.color,
    };
    final row = Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Poster(url: item.posterUrl, seed: item.title, width: 48, height: 66),
          const SizedBox(width: 14),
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
                    if (pill)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: StatusPill(state.label, state.color),
                      )
                    else if (moving && item.etaSeconds != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '${fmtEta(item.etaSeconds!.toInt())} left',
                          style: T.label.copyWith(color: C.accent),
                        ),
                      ),
                  ],
                ),
                Text(
                  prettySub(item.mediaKind, item.subtitle),
                  style: T.sec,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (showsProgress(item)) ...[
                  const SizedBox(height: 8),
                  Bar2(item.progress, color: barColor(item)),
                ],
                if (detail != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    detail,
                    style: T.meta.copyWith(color: detailColor),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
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
              child: _SwipeLabel(
                paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                paused ? 'Resume' : 'Pause',
                C.text,
              ),
            ),
          CustomSlidableAction(
            onPressed: (_) => onRemove(),
            backgroundColor: C.error,
            foregroundColor: C.onAccent,
            padding: EdgeInsets.zero,
            child: const _SwipeLabel(
              Icons.delete_outline,
              'Remove',
              C.onAccent,
            ),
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

class _SwipeLabel extends StatelessWidget {
  const _SwipeLabel(this.icon, this.text, this.color);
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(height: 4),
        Text(text, style: T.label.copyWith(color: color)),
      ],
    ),
  );
}

class UpcomingRow extends StatelessWidget {
  const UpcomingRow({
    super.key,
    required this.entry,
    this.showDay = false,
    this.showUpcoming = false,
    this.onTap,
  });
  final CalendarEntry entry;
  final bool showDay;

  /// Mark entries that haven't aired, as the calendar does.
  final bool showUpcoming;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.fromMillisecondsSinceEpoch(
      entry.airDate * 1000,
      isUtc: true,
    );
    final allDay = entry.airDate % 86400 == 0 && entry.kind != MediaKind.series;
    final local = d.toLocal();
    final time = allDay ? 'All day' : timeOfDay(context, local);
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
    final pill =
        status ??
        (showUpcoming &&
                // All-day entries are dated in UTC, not by local time.
                (allDay
                    ? DateTime(d.year, d.month, d.day).isAfter(today)
                    : local.isAfter(now))
            ? ('Upcoming', C.meta)
            : null);
    return Tappable(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Poster(
            url: entry.posterUrl,
            seed: entry.title,
            width: 56,
            height: 76,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [?day, time].join(' '),
                  style: T.meta.copyWith(
                    color: C.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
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
          if (pill != null) ...[
            const SizedBox(width: 8),
            StatusPill(pill.$1, pill.$2),
          ],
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
