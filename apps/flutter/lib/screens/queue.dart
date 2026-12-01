import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/queue_state.dart';
import '../ui/widgets.dart';
import 'detail.dart';
import 'services.dart';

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = isWide(context);
    final q = ref.watch(queueProvider);
    final filter = ref.watch(queueFilterProvider);
    final all = sortQueue(q.value?.items ?? const <QueueItem>[]);
    final active = all.where(isActive).toList();
    final problems = all.where(isProblem).toList();
    final shown = switch (filter) {
      QueueFilter.all => all,
      QueueFilter.active => active,
      QueueFilter.problems => problems,
    };
    final speed = q.value == null
        ? ''
        : fmtSpeed(q.value!.totalSpeedBps.toInt());
    final summary = q.value == null
        ? null
        : '${pluralize(all.length, 'download')}, $speed';
    final failures = q.value?.errors ?? const <ServiceFailure>[];
    final actions = QueueActions(context, ref);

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
    if (q.hasError && q.value == null) {
      body = Padding(
        padding: const EdgeInsets.only(top: 48),
        child: CenterMessage(
          'Couldn’t load the queue',
          body: errorText(q.error!),
          action: Btn(
            'Try again',
            compact: true,
            onTap: () => ref.invalidate(queueProvider),
          ),
        ),
      );
    } else if (q.value == null) {
      body = _Skeleton(wide: wide);
    } else if (shown.isEmpty) {
      final (title, text) = switch (filter) {
        QueueFilter.problems => (
          'No problems',
          'Failed imports and downloads that need attention show up here.',
        ),
        QueueFilter.active when all.isNotEmpty => (
          'Nothing downloading right now',
          'Queued and paused downloads are under All.',
        ),
        _ => (
          'Nothing in the queue',
          'New downloads appear here as soon as they start.',
        ),
      };
      body = Padding(
        padding: const EdgeInsets.only(top: 48),
        child: CenterMessage(
          title,
          body: text,
          action: filter == QueueFilter.all
              ? null
              : Btn(
                  'Show all downloads',
                  kind: BtnKind.text,
                  compact: true,
                  onTap: () => ref
                      .read(queueFilterProvider.notifier)
                      .set(QueueFilter.all),
                ),
        ),
      );
    } else if (wide) {
      body = _Table(items: shown, actions: actions);
    } else {
      body = RowList(
        children: [
          for (final i in shown)
            SwipeQueueRow(
              item: i,
              onTap: () => actions.sheet(i),
              onPause: () => actions.pause(i),
              onRemove: () => actions.remove(i),
            ),
        ],
      );
    }

    final pausable = active.where(canPause).toList();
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
                      onTap: pausable.isEmpty
                          ? null
                          : () async {
                              for (final i in pausable) {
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
        for (final f in failures) ...[
          const SizedBox(height: 8),
          ProblemPanel(
            failure: f,
            onFix: () => openPage(context, ServicesPage(selectId: f.serviceId)),
          ),
        ],
        const SizedBox(height: 16),
        if (wide)
          Row(
            children: [
              SizedBox(width: 360, child: seg),
              const Spacer(),
              if (speed.isNotEmpty) Text('$speed down', style: T.sec),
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

/// Pause, resume, remove, retry import and open the item, with toasts on failure.
class QueueActions {
  QueueActions(this.context, this.ref);
  final BuildContext context;
  final WidgetRef ref;

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    try {
      await action();
      ref.invalidate(queueProvider);
      if (done != null && context.mounted) toast(context, done);
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
    }
  }

  Future<void> pause(QueueItem i) {
    final b = ref.read(backendProvider);
    return i.status == QueueStatus.paused
        ? _run(() => b.resume(i), done: 'Resumed ${i.title}')
        : _run(() => b.pause(i), done: 'Paused ${i.title}');
  }

  Future<void> retryImport(QueueItem i) => _run(
    () => ref.read(backendProvider).retryImport(i),
    done: 'Asked to import ${i.title} again',
  );

  Future<void> openMedia(QueueItem i) async {
    final link = i.arrLink;
    final kind = i.mediaKind;
    if (link?.mediaId == null || kind == null) return;
    try {
      final lib = await ref.read(libraryProvider(kind).future);
      final item = lib.items
          .where(
            (m) => m.serviceId == link!.serviceId && m.nativeId == link.mediaId,
          )
          .firstOrNull;
      if (!context.mounted) return;
      if (item == null) {
        toast(
          context,
          '${i.title} isn’t in your library any more',
          error: true,
        );
        return;
      }
      openPage(context, DetailPage(item: item));
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
    }
  }

  Future<void> remove(QueueItem i) async {
    // A failed release would only fail again, so suggest blocklisting it.
    var blocklist = i.status == QueueStatus.failed;
    final arr = i.arrLink == null ? null : _arrName(i.mediaKind);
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
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Text(
                    'The download and its files are deleted. This can’t be undone.',
                    style: T.sec,
                  ),
                ),
                if (arr != null) ...[
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Don’t grab this release again',
                                style: T.secText,
                              ),
                              Text(
                                '$arr can then pick a different one.',
                                style: T.meta,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Switch2(
                          value: blocklist,
                          onChanged: (v) => set(() => blocklist = v),
                        ),
                      ],
                    ),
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
                      'Remove download',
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
    await _run(
      () => ref.read(backendProvider).remove(i, blocklist: blocklist),
      done: 'Removed ${i.title}',
    );
  }

  /// Phone: everything about one download, with its actions as big buttons.
  Future<void> sheet(QueueItem i) => openOverlay<void>(
    context,
    (ctx) => _QueueSheet(
      item: i,
      onAction: (a) {
        Navigator.pop(ctx);
        a(i);
      },
      actions: this,
    ),
  );
}

String _arrName(MediaKind? k) => switch (k) {
  MediaKind.movie => 'Radarr',
  MediaKind.artist => 'Lidarr',
  _ => 'Sonarr',
};

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({
    required this.item,
    required this.onAction,
    required this.actions,
  });
  final QueueItem item;
  final void Function(Future<void> Function(QueueItem)) onAction;
  final QueueActions actions;

  @override
  Widget build(BuildContext context) {
    final state = queueState(item);
    final sub = prettySub(item.mediaKind, item.subtitle);
    final size = item.sizeBytes.toInt();
    final facts = [
      if (size > 0) ('Size', fmtSize(size)),
      if (item.status == QueueStatus.downloading && item.speedBps != null)
        ('Speed', fmtSpeed(item.speedBps!.toInt())),
      if (isActive(item) && item.etaSeconds != null)
        ('Time left', fmtEta(item.etaSeconds!.toInt())),
      if (item.clientName != null) ('Client', item.clientName!),
    ];
    Widget action(
      String label,
      IconData icon,
      Future<void> Function(QueueItem) run, {
      Color color = C.text,
    }) => Tappable(
      onTap: () => onAction(run),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 16),
              Text(label, style: T.body.copyWith(color: color)),
            ],
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Poster(
                  url: item.posterUrl,
                  seed: item.title,
                  width: 48,
                  height: 70,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title, style: T.section),
                      if (sub.isNotEmpty) Text(sub, style: T.sec),
                      const SizedBox(height: 8),
                      Text(
                        state.label,
                        style: T.label.copyWith(color: state.color),
                      ),
                      if (state.reason != null)
                        Text(state.reason!, style: T.sec),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showsProgress(item))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Bar2(item.progress, color: barColor(item)),
                  const SizedBox(height: 6),
                  Text(queueDetail(item), style: T.tab(T.meta)),
                ],
              ),
            ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Wrap(
                spacing: 24,
                runSpacing: 8,
                children: [
                  for (final (k, v) in facts)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(k, style: T.meta),
                        Text(v, style: T.tab(T.secText)),
                      ],
                    ),
                ],
              ),
            ),
          const Divider(height: 17, thickness: 1, color: C.line),
          if (canRetryImport(item))
            action('Retry import', Icons.refresh, actions.retryImport),
          if (canPause(item))
            item.status == QueueStatus.paused
                ? action('Resume', Icons.play_arrow, actions.pause)
                : action('Pause', Icons.pause, actions.pause),
          if (canOpenMedia(item))
            action(
              'Go to ${mediaNoun(item.mediaKind)}',
              Icons.open_in_new,
              actions.openMedia,
            ),
          action(
            'Remove download',
            Icons.delete_outline,
            actions.remove,
            color: C.error,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    Widget block(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: C.raised,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return Semantics(
      label: 'Loading the queue',
      child: RowList(
        children: [
          for (var n = 0; n < 3; n++)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  block(wide ? 32 : 40, wide ? 46 : 58),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(160, 12),
                      const SizedBox(height: 8),
                      block(100, 10),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Table extends StatelessWidget {
  const _Table({required this.items, required this.actions});
  final List<QueueItem> items;
  final QueueActions actions;

  static const actionsWidth = 4 * 40.0;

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
          const SizedBox(width: actionsWidth),
        ],
      ),
    );
    return Panel(
      child: Column(
        children: [
          head,
          for (final i in items) ...[
            const Divider(height: 1, thickness: 1, color: C.line),
            _TableRow(item: i, actions: actions),
          ],
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.item, required this.actions});
  final QueueItem item;
  final QueueActions actions;

  @override
  Widget build(BuildContext context) {
    final state = queueState(item);
    final moving = item.status == QueueStatus.downloading;
    final progressCell = showsProgress(item)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: Bar2(item.progress, color: barColor(item))),
                  const SizedBox(width: 8),
                  Text(
                    '${(item.progress * 100).floor()}%',
                    style: T.tab(T.meta),
                  ),
                ],
              ),
              if (!moving) ...[
                const SizedBox(height: 4),
                Text(
                  state.label,
                  style: T.meta.copyWith(
                    color: item.status == QueueStatus.stalled
                        ? state.color
                        : C.secondary,
                  ),
                ),
              ],
            ],
          )
        : Text(
            state.label,
            style: T.sec.copyWith(color: state.color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    final reason = switch (item.status) {
      QueueStatus.failed ||
      QueueStatus.warning ||
      QueueStatus.stalled => state.reason,
      _ => null,
    };
    Widget icon(
      String tip,
      IconData glyph,
      VoidCallback onTap, {
      Color? color,
    }) => SizedBox(
      width: 40,
      height: 40,
      child: IconButton(
        tooltip: tip,
        onPressed: onTap,
        padding: EdgeInsets.zero,
        icon: Icon(glyph, size: 20, color: color ?? C.secondary),
      ),
    );
    final noun = mediaNoun(item.mediaKind);
    return Semantics(
      container: true,
      label: queueSemantics(item),
      child: Padding(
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
                  width: _Table.actionsWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (canRetryImport(item))
                        icon(
                          'Retry import',
                          Icons.refresh,
                          () => actions.retryImport(item),
                        ),
                      if (canPause(item))
                        item.status == QueueStatus.paused
                            ? icon(
                                'Resume',
                                Icons.play_arrow,
                                () => actions.pause(item),
                              )
                            : icon(
                                'Pause',
                                Icons.pause,
                                () => actions.pause(item),
                              ),
                      if (canOpenMedia(item))
                        icon(
                          'Go to $noun',
                          Icons.open_in_new,
                          () => actions.openMedia(item),
                        ),
                      icon(
                        'Remove download',
                        Icons.delete_outline,
                        () => actions.remove(item),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (reason != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 44, top: 4),
                  child: StatusText(reason, state.color),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
