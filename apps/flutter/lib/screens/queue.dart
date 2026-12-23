import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/queue_state.dart';
import '../ui/filter_panel.dart';
import '../ui/screen_filters.dart';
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

final _queueActivityProvider = FutureProvider.autoDispose<ActivityResponse>(
  (ref) => ref
      .watch(backendProvider)
      .activity(DateTime.now().subtract(const Duration(hours: 24))),
);

final queueServiceProvider = NotifierProvider<QueueServiceFilter, String>(
  QueueServiceFilter.new,
);

class QueueServiceFilter extends Notifier<String> {
  @override
  String build() => '';
  void set(String id) => state = id;
}

class QueuePage extends ConsumerStatefulWidget {
  const QueuePage({super.key});

  @override
  ConsumerState<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends ConsumerState<QueuePage> {
  String? _selected;
  Map<String, String> _picks = const {};
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final split = MediaQuery.sizeOf(context).width >= 1480;
    final showCompleted = _picks['completed'] != null;
    final q = ref.watch(showCompleted ? completedQueueProvider : queueProvider);
    final filter = ref.watch(queueFilterProvider);
    final services = [
      for (final service
          in ref.watch(servicesProvider).value ?? const <ServiceConfig>[])
        if (switch (service.kind) {
          ServiceKind.sonarr ||
          ServiceKind.radarr ||
          ServiceKind.lidarr ||
          ServiceKind.qbittorrent ||
          ServiceKind.sabnzbd => true,
          _ => false,
        })
          service,
    ];
    final selectedService = ref.watch(queueServiceProvider);
    final serviceId = services.any((s) => s.id == selectedService)
        ? selectedService
        : '';
    final all = sortQueue([
      for (final item in q.value?.items ?? const <QueueItem>[])
        if (serviceId.isEmpty ||
            item.serviceId == serviceId ||
            item.arrLink?.serviceId == serviceId ||
            item.downloaderLink?.serviceId == serviceId)
          item,
    ]);
    final active = all.where(isActive).toList();
    final problems = all.where(isProblem).toList();
    final shown = filterQueue(
      switch (filter) {
        QueueFilter.all => all,
        QueueFilter.active => active,
        QueueFilter.problems => problems,
      },
      _picks,
      _search.text,
    );
    final speed = q.value == null
        ? ''
        : fmtSpeed(q.value!.totalSpeedBps.toInt());
    final summary = q.value == null
        ? null
        : serviceId.isEmpty
        ? '${pluralize(all.length, 'download')}, $speed'
        : pluralize(all.length, 'download');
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
    } else if (shown.isEmpty &&
        (_picks.isNotEmpty || _search.text.trim().isNotEmpty)) {
      body = const Padding(
        padding: EdgeInsets.only(top: 48),
        child: CenterMessage('No downloads match these filters'),
      );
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
      body = _Table(
        items: shown,
        actions: actions,
        selectedId: split ? _selected : null,
        inspect: split
            ? (item) => setState(() => _selected = item.id)
            : actions.sheet,
      );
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
    final activity = Btn(
      'Activity',
      compact: true,
      onTap: () => openPage(context, const _QueueActivityPage()),
    );
    final page = PageBody(
      key: const PageStorageKey('queue'),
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
                    activity,
                    const SizedBox(width: 8),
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
              : activity,
        ),
        if (q.hasValue && q.hasError)
          CenterMessage(
            'Showing the last loaded queue',
            body: 'A refresh failed. Retry for the current download status.',
            action: Btn('Retry', onTap: () => ref.invalidate(queueProvider)),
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
              if (speed.isNotEmpty && serviceId.isEmpty)
                Text('$speed down', style: T.sec),
            ],
          )
        else
          seg,
        const SizedBox(height: 12),
        FilterPanel(
          picks: _picks,
          search: _search,
          onChanged: (v) => setState(() => _picks = v),
          choices: [
            const FilterChoice('kind', 'Type', {
              '': 'Any type',
              'series': 'TV',
              'movie': 'Movies',
              'artist': 'Music',
            }),
            const FilterChoice('protocol', 'Protocol', {
              '': 'Any protocol',
              'torrent': 'Torrent',
              'usenet': 'Usenet',
            }),
            FilterChoice(
              'client',
              'Client',
              anyOption('Any client', all.map((i) => i.clientName)),
            ),
            FilterChoice('status', 'Status', {
              '': 'Any status',
              for (final s in QueueStatus.values) s.name: queueStatusName(s),
            }),
            const FilterChoice('sort', 'Sort by', {
              '': 'Status',
              'progress': 'Progress',
              'speed': 'Speed',
              'eta': 'Time left',
              'size': 'Size',
              'title': 'Title',
            }),
            const FilterChoice('completed', 'Finished', {
              '': 'Hidden',
              'show': 'Show completed',
            }),
          ],
        ),
        if (services.length > 1) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: wide ? 320 : double.infinity,
            child: Select<String>(
              label: 'Filter by service',
              value: serviceId,
              items: {
                '': 'All services',
                for (final s in services) s.id: s.name,
              },
              onChanged: ref.read(queueServiceProvider.notifier).set,
            ),
          ),
        ],
        const SizedBox(height: 16),
        body,
      ],
    );
    final selected = shown.where((item) => item.id == _selected).firstOrNull;
    return Row(
      children: [
        Expanded(child: page),
        if (split) ...[
          const VerticalDivider(width: 1, thickness: 1, color: C.line),
          SizedBox(
            width: 340,
            child: selected == null
                ? const CenterMessage(
                    'Select a download',
                    body: 'See its progress and available actions.',
                  )
                : _QueueSheet(
                    key: ValueKey(selected.id),
                    item: selected,
                    actions: actions,
                    onAction: (action) => action(selected),
                  ),
          ),
        ],
      ],
    );
  }
}

class _QueueActivityPage extends ConsumerWidget {
  const _QueueActivityPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(_queueActivityProvider);
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final events = [...?activity.value?.events]
      ..sort((a, b) => b.at.compareTo(a.at));
    void refresh() => ref.invalidate(_queueActivityProvider);
    return Scaffold(
      body: SafeArea(
        child: PageBody(
          wide: isWide(context),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: BackLink('Queue'),
            ),
            const SizedBox(height: 12),
            PageTitle(
              'Download activity',
              subtitle: 'Last 24 hours',
              trailing: RefreshIcon(onTap: refresh),
            ),
            if (activity.isLoading && events.isEmpty)
              const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading activity',
                ),
              ),
            if (activity.hasError)
              CenterMessage(
                'Couldn’t refresh activity',
                action: Btn('Try again', onTap: refresh),
              ),
            for (final failure
                in activity.value?.errors ?? const <ServiceFailure>[])
              ProblemPanel(failure: failure, onFix: refresh),
            if (activity.hasValue && events.isEmpty)
              const CenterMessage(
                'No recent download activity',
                body: 'Grabs, imports, and failures from your connected media services appear here.',
              ),
            for (final event in events)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event.title, style: T.row),
                    Text(
                      [
                        switch (event.kind) {
                          ActivityKind.grabbed => 'Release grabbed',
                          ActivityKind.imported => 'Imported',
                          ActivityKind.failed => 'Download failed',
                        },
                        services
                                .where((s) => s.id == event.serviceId)
                                .firstOrNull
                                ?.name ??
                            event.serviceId,
                        prettySub(event.mediaKind, event.subtitle),
                        MaterialLocalizations.of(context).formatTimeOfDay(
                          TimeOfDay.fromDateTime(
                            DateTime.fromMillisecondsSinceEpoch(
                              event.at * 1000,
                            ),
                          ),
                          alwaysUse24HourFormat:
                              MediaQuery.alwaysUse24HourFormatOf(context),
                        ),
                      ].where((part) => part.isNotEmpty).join(' · '),
                      style: T.sec,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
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
      if (!context.mounted) return;
      ref.invalidate(queueProvider);
      if (done != null) toast(context, done);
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
    if (i.arrLink == null && i.downloaderLink == null) return;
    var blocklist = false;
    var deleteFiles = false;
    final services =
        ref.read(servicesProvider).value ?? const <ServiceConfig>[];
    final serviceId = i.arrLink?.serviceId ?? i.downloaderLink!.serviceId;
    final service =
        services.where((s) => s.id == serviceId).firstOrNull?.name ??
        (i.arrLink != null ? _arrName(i.mediaKind) : i.clientName ?? serviceId);
    final managesFiles = i.arrLink != null;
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
                    managesFiles
                        ? '$service will remove the download from its client and may delete its files. This can’t be undone.'
                        : 'Remove the download from $service. Choose whether to also delete its files.',
                    style: T.sec,
                  ),
                ),
                if (!managesFiles) ...[
                  const SizedBox(height: 16),
                  ToggleRow(
                    title: 'Delete downloaded files',
                    subtitle: 'File deletion can’t be undone.',
                    value: deleteFiles,
                    onChanged: (v) => set(() => deleteFiles = v),
                  ),
                ],
                if (managesFiles) ...[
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
                                '$service can then pick a different one.',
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
    if (ok != true || !context.mounted) return;
    final backend = ref.read(backendProvider);
    await _run(() async {
      final live = await backend.queue();
      final current = live.items
          .where(
            (item) =>
                item.id == i.id &&
                item.serviceId == i.serviceId &&
                item.arrLink?.queueId == i.arrLink?.queueId &&
                item.arrLink?.serviceId == i.arrLink?.serviceId &&
                item.downloaderLink == i.downloaderLink,
          )
          .firstOrNull;
      if (current == null) {
        throw Exception(
          'This download changed. Refresh Queue and review it again.',
        );
      }
      await backend.remove(
        current,
        blocklist: blocklist,
        deleteFiles: managesFiles || deleteFiles,
      );
    }, done: 'Removed ${i.title}');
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
    super.key,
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
  const _Table({
    required this.items,
    required this.actions,
    required this.inspect,
    this.selectedId,
  });
  final List<QueueItem> items;
  final QueueActions actions;
  final ValueChanged<QueueItem> inspect;
  final String? selectedId;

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
            _TableRow(
              key: ValueKey(i.id),
              item: i,
              actions: actions,
              inspect: () => inspect(i),
              selected: i.id == selectedId,
            ),
          ],
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    super.key,
    required this.item,
    required this.actions,
    required this.inspect,
    required this.selected,
  });
  final QueueItem item;
  final QueueActions actions;
  final VoidCallback inspect;
  final bool selected;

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
      selected: selected,
      child: Container(
        color: selected ? C.raised : null,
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
                            Tappable(
                              onTap: inspect,
                              child: Text(
                                item.title,
                                style: T.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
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

String queueStatusName(QueueStatus s) =>
    '${s.name[0].toUpperCase()}${s.name.substring(1)}';
