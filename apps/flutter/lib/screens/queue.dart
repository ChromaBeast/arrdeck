import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/widgets.dart';

enum QueueFilter { all, active, problems }

class QueueFilterNotifier extends Notifier<QueueFilter> {
  @override
  QueueFilter build() => QueueFilter.all;
  void set(QueueFilter f) => state = f;
}

final queueFilterProvider = NotifierProvider<QueueFilterNotifier, QueueFilter>(
  QueueFilterNotifier.new,
);

class QueuePage extends ConsumerWidget {
  const QueuePage({super.key});

  Future<void> _pause(BuildContext context, WidgetRef ref, QueueItem i) async {
    final b = ref.read(backendProvider);
    try {
      i.status == QueueStatus.paused ? await b.resume(i) : await b.pause(i);
      ref.invalidate(queueProvider);
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, QueueItem i) async {
    var blocklist = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Text('Remove ${i.title}?', style: T.section),
                ),
                const SizedBox(height: 8),
                Text('The download and its files are deleted.', style: T.sec),
                if (i.arrLink != null) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Don’t grab this release again',
                          style: T.secText,
                        ),
                      ),
                      Switch2(
                        value: blocklist,
                        onChanged: (v) => set(() => blocklist = v),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Btn(
                      'Cancel',
                      kind: BtnKind.text,
                      compact: true,
                      onTap: () => Navigator.pop(ctx, false),
                    ),
                    const SizedBox(width: 8),
                    Btn(
                      'Remove ${i.title}',
                      kind: BtnKind.danger,
                      compact: true,
                      onTap: () => Navigator.pop(ctx, true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(backendProvider).remove(i, blocklist: blocklist);
      ref.invalidate(queueProvider);
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = isWide(context);
    final q = ref.watch(queueProvider);
    final filter = ref.watch(queueFilterProvider);
    final all = q.value?.items ?? const <QueueItem>[];
    final active = all
        .where((i) => i.status.index <= QueueStatus.importing.index)
        .toList();
    final problems = all.where(isProblem).toList();
    final shown = switch (filter) {
      QueueFilter.all => all,
      QueueFilter.active => active,
      QueueFilter.problems => problems,
    };
    final speed = q.value == null
        ? ''
        : fmtSpeed(q.value!.totalSpeedBps.toInt());
    final summary = '${pluralize(all.length, 'download')}, $speed';

    final seg = Segmented<QueueFilter>(
      value: filter,
      onChanged: ref.read(queueFilterProvider.notifier).set,
      options: [
        (QueueFilter.all, 'All', all.length),
        (QueueFilter.active, 'Active', active.length),
        (QueueFilter.problems, 'Problems', problems.length),
      ],
    );

    Widget body;
    if (q.isLoading && all.isEmpty) {
      body = const SizedBox(height: 120);
    } else if (shown.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.only(top: 48),
        child: CenterMessage(
          filter == QueueFilter.problems
              ? 'No problems'
              : 'Nothing in the queue',
          body: 'New downloads appear here as soon as they start.',
        ),
      );
    } else if (wide) {
      body = _Table(
        items: shown,
        onPause: (i) => _pause(context, ref, i),
        onRemove: (i) => _remove(context, ref, i),
      );
    } else {
      body = RowList(
        children: [
          for (final i in shown)
            SwipeQueueRow(
              item: i,
              onPause: () => _pause(context, ref, i),
              onRemove: () => _remove(context, ref, i),
            ),
        ],
      );
    }

    return PageBody(
      wide: wide,
      onRefresh: () async {
        ref.invalidate(queueProvider);
        await ref.read(queueProvider.future);
      },
      children: [
        PageTitle(
          'Queue',
          subtitle: wide ? null : summary,
          trailing: wide
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RefreshIcon(onTap: () => ref.invalidate(queueProvider)),
                    const SizedBox(width: 8),
                    Btn(
                      'Pause all',
                      compact: true,
                      onTap: () async {
                        for (final i in active.where(
                          (i) => i.downloaderLink != null,
                        )) {
                          await ref
                              .read(backendProvider)
                              .pause(i)
                              .catchError((_) {});
                        }
                        ref.invalidate(queueProvider);
                      },
                    ),
                  ],
                )
              : null,
        ),
        const SizedBox(height: 16),
        if (wide)
          Row(
            children: [
              SizedBox(width: 360, child: seg),
              const Spacer(),
              Text('$speed down', style: T.sec),
            ],
          )
        else
          seg,
        const SizedBox(height: 16),
        body,
      ],
    );
  }
}

class _Table extends StatelessWidget {
  const _Table({
    required this.items,
    required this.onPause,
    required this.onRemove,
  });
  final List<QueueItem> items;
  final void Function(QueueItem) onPause;
  final void Function(QueueItem) onRemove;

  @override
  Widget build(BuildContext context) {
    Widget cell(Widget child, int flex) => Expanded(flex: flex, child: child);
    final head = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          cell(Text('Name', style: T.meta), 5),
          cell(Text('Progress', style: T.meta), 3),
          cell(Text('Size', style: T.meta), 2),
          cell(Text('Speed', style: T.meta), 2),
          cell(Text('Time left', style: T.meta), 2),
          const SizedBox(width: 32),
        ],
      ),
    );
    return Panel(
      child: Column(
        children: [
          head,
          for (final i in items) ...[
            const Divider(height: 1, thickness: 1, color: C.line),
            _TableRow(item: i, onPause: onPause, onRemove: onRemove),
          ],
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.item,
    required this.onPause,
    required this.onRemove,
  });
  final QueueItem item;
  final void Function(QueueItem) onPause;
  final void Function(QueueItem) onRemove;

  @override
  Widget build(BuildContext context) {
    final (statusText, statusColor) = queueStatusLine(item);
    final moving =
        item.status == QueueStatus.downloading ||
        item.status == QueueStatus.stalled;
    final progressCell = moving
        ? Row(
            children: [
              Expanded(child: Bar2(item.progress)),
              const SizedBox(width: 8),
              Text('${(item.progress * 100).round()}%', style: T.tab(T.meta)),
            ],
          )
        : Text(
            switch (item.status) {
              QueueStatus.queued => 'Queued',
              QueueStatus.paused => 'Paused',
              QueueStatus.failed => 'Import failed',
              QueueStatus.warning => 'Warning',
              QueueStatus.importing => 'Importing',
              _ => statusText,
            },
            style: T.sec.copyWith(
              color:
                  item.status == QueueStatus.queued ||
                      item.status == QueueStatus.paused
                  ? C.secondary
                  : statusColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 5,
                child: Row(
                  children: [
                    Poster(
                      url: item.posterUrl,
                      seed: item.title,
                      width: 32,
                      height: 46,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: T.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            prettySub(item.mediaKind, item.subtitle),
                            style: T.meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: progressCell,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  fmtSize(item.sizeBytes.toInt()),
                  style: T.tab(T.secText),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  moving && item.speedBps != null
                      ? fmtSpeed(item.speedBps!.toInt())
                      : '',
                  style: T.tab(T.secText),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  moving && item.etaSeconds != null
                      ? fmtEta(item.etaSeconds!.toInt())
                      : '',
                  style: T.tab(T.secText),
                ),
              ),
              SizedBox(
                width: 32,
                child: PopupMenuButton<String>(
                  tooltip: 'Actions',
                  color: C.raised,
                  icon: const Icon(
                    Icons.more_horiz,
                    size: 20,
                    color: C.secondary,
                  ),
                  onSelected: (v) =>
                      v == 'remove' ? onRemove(item) : onPause(item),
                  itemBuilder: (_) => [
                    if (item.downloaderLink != null)
                      PopupMenuItem(
                        value: 'pause',
                        child: Text(
                          item.status == QueueStatus.paused
                              ? 'Resume'
                              : 'Pause',
                          style: T.secText,
                        ),
                      ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(
                        'Remove',
                        style: T.secText.copyWith(color: C.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (item.status == QueueStatus.failed ||
              item.status == QueueStatus.warning)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 44, top: 4),
                child: StatusText(statusText, statusColor),
              ),
            ),
        ],
      ),
    );
  }
}
