import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/continue_watching.dart';
import '../ui/queue_state.dart';
import '../ui/rows.dart';
import '../ui/update_panel.dart';
import '../ui/widgets.dart';
import 'calendar.dart';
import 'indexers.dart';
import 'library.dart';
import 'queue.dart';
import 'discover.dart';
import 'remote.dart';
import 'requests.dart';
import 'services.dart';

class OverviewPage extends ConsumerWidget {
  const OverviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = isWide(context);
    final dash = ref.watch(dashboardProvider);
    final queue = ref.watch(queueProvider);
    final services = ref.watch(servicesProvider).value ?? const [];
    final d = dash.value;
    final items = queue.value?.items ?? const <QueueItem>[];
    final now = DateTime.now();

    final problems = [
      for (final f in d?.errors ?? const <ServiceFailure>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ProblemPanel(
            failure: f,
            onFix: () => openPage(context, ServicesPage(selectId: f.serviceId)),
          ),
        ),
    ];

    void openQueue([QueueFilter filter = QueueFilter.all]) {
      ref.read(queueServiceProvider.notifier).set('');
      ref.read(queueFilterProvider.notifier).set(filter);
      ref.read(tabProvider.notifier).set(1);
    }

    Widget downloads() {
      final sorted = sortQueue(items);
      final shown = sorted.take(wide ? 5 : 3).toList();
      final more = sorted.length - shown.length;
      final problemCount = sorted.where(isProblem).length;
      final speed = d != null && d.totalSpeedBps > BigInt.zero
          ? fmtSpeed(d.totalSpeedBps.toInt())
          : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (wide)
            SectionHeader(
              speed == null ? 'Downloading' : 'Downloading · $speed',
              trailing: 'Open queue',
              onTrailing: openQueue,
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 24, bottom: 8),
              child: Row(
                children: [
                  Expanded(child: Text('Downloading', style: T.section)),
                  if (speed != null) StatusPill('↓ $speed', C.accent),
                ],
              ),
            ),
          if (queue.hasError && queue.value == null)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Couldn’t load downloads. ${errorText(queue.error!)}',
                  style: T.sec,
                ),
              ),
            )
          else if (queue.value == null)
            const SkeletonList(count: 3)
          else if (items.isEmpty)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Nothing downloading.', style: T.sec),
              ),
            )
          else
            RowList(
              children: [
                for (final i in shown)
                  QueueRow(
                    item: i,
                    onTap: () => QueueActions(context, ref).sheet(i),
                  ),
                if (more > 0 || !wide)
                  Semantics(
                    button: true,
                    child: Tappable(
                      onTap: openQueue,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                more > 0
                                    ? 'See all ${pluralize(sorted.length, 'download')}'
                                    : 'Open queue',
                                style: T.sec.copyWith(color: C.accent),
                              ),
                            ),
                            if (problemCount > 0)
                              Text(
                                '$problemCount need${problemCount == 1 ? 's' : ''} attention',
                                style: T.meta.copyWith(color: C.error),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );
    }

    // Only when someone is watching: an empty "Nobody is watching" panel is just noise.
    final watching = d?.nowPlaying ?? const <NowPlaying>[];
    Widget nowPlaying() => watching.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Now playing'),
              RowList(children: [for (final n in watching) _NowPlayingRow(n)]),
            ],
          );

    Widget upcoming() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Upcoming',
          trailing: 'Calendar',
          onTrailing: () => ref.read(tabProvider.notifier).set(3),
        ),
        if (d == null || d.upcoming.isEmpty)
          Panel(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Nothing scheduled in the next two weeks.',
                style: T.sec,
              ),
            ),
          )
        else
          RowList(
            children: [
              for (final e in d.upcoming.take(wide ? 4 : 5))
                UpcomingRow(
                  entry: e,
                  showDay: wide,
                  onTap: () => openCalendarEntry(context, ref, e),
                ),
            ],
          ),
      ],
    );

    final hasJellyfin = ref.watch(hasKindProvider(ServiceKind.jellyfin));
    final hasSeerr = ref.watch(hasKindProvider(ServiceKind.jellyseerr));
    final hasProwlarr = ref.watch(hasKindProvider(ServiceKind.prowlarr));

    Widget requests() {
      final res = ref.watch(requestsProvider);
      final pending = (res.value?.requests ?? const <MediaRequest>[])
          .where((r) => r.status == RequestStatus.pending)
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            'Requests',
            trailing: 'All requests',
            onTrailing: () => openPage(context, const RequestsPage()),
          ),
          if (res.isLoading && !res.hasValue)
            const SkeletonList(count: 1)
          else if (pending.isEmpty)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Nothing waiting for approval.', style: T.sec),
              ),
            )
          else
            RowList(
              children: [
                for (final r in pending.take(3))
                  RequestRow(
                    request: r,
                    onApprove: () =>
                        actOnRequest(context, ref, r, approve: true),
                    onDecline: () =>
                        actOnRequest(context, ref, r, approve: false),
                  ),
              ],
            ),
        ],
      );
    }

    Widget indexers() {
      final list = ref.watch(indexersProvider).value?.indexers;
      final on = list?.where((i) => i.enabled).length ?? 0;
      final failing = list?.where((i) => i.disabledUntil != null).length ?? 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('Indexers'),
          RowList(
            children: [
              Tappable(
                onTap: () => openPage(context, const IndexersPage()),
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            list == null
                                ? 'Prowlarr'
                                : '$on of ${list.length} indexers enabled',
                            style: T.row,
                          ),
                          if (list != null)
                            failing > 0
                                ? StatusText(
                                    '${pluralize(failing, 'indexer')} paused after failures',
                                    C.warning,
                                  )
                                : const StatusText('All working', C.success),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: C.secondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    }

    Future<void> refresh() async {
      if (hasJellyfin) ref.invalidate(continueWatchingProvider);
      if (hasSeerr) ref.invalidate(requestsProvider);
      if (hasProwlarr) ref.invalidate(indexersProvider);
      ref.invalidate(discoverProvider);
      await Future.wait([
        ref.refresh(dashboardProvider.future),
        ref.refresh(queueProvider.future),
      ]);
    }

    // Search and add lives in the tab bar and sidebar, so the header stays quiet.
    final header = PageTitle(
      'Home',
      trailing: wide
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(longDayFull(now), style: T.sec),
                const SizedBox(width: 8),
                RefreshIcon(onTap: refresh),
              ],
            )
          : RoundButton(
              icon: Icons.tune,
              tooltip: 'Services',
              onTap: () => openPage(context, const ServicesPage()),
            ),
    );

    if (dash.hasError && d == null) {
      return PageBody(
        wide: wide,
        onRefresh: refresh,
        children: [
          header,
          const SizedBox(height: 24),
          CenterMessage(
            'Couldn’t load your home screen',
            body: errorText(dash.error!),
          ),
        ],
      );
    }
    if (d == null && queue.value == null && !queue.hasError) {
      return PageBody(
        wide: wide,
        onRefresh: refresh,
        children: [header, const SizedBox(height: 16), const SkeletonHome()],
      );
    }
    if (services.isEmpty && !wide) {
      return PageBody(onRefresh: refresh, children: [header]);
    }
    return PageBody(
      wide: wide,
      onRefresh: refresh,
      children: [
        header,
        const SizedBox(height: 16),
        const UpdatePanel(),
        ...problems,
        if (services.length == 1 &&
            [
              ServiceKind.sonarr,
              ServiceKind.radarr,
              ServiceKind.lidarr,
            ].contains(services.single.kind))
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Browse ${services.single.name} library',
              kind: BtnKind.primary,
              onTap: () {
                ref.read(libKindProvider.notifier).set(
                  switch (services.single.kind) {
                    ServiceKind.radarr => MediaKind.movie,
                    ServiceKind.lidarr => MediaKind.artist,
                    _ => MediaKind.series,
                  },
                );
                ref.read(tabProvider.notifier).set(2);
              },
            ),
          ),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasJellyfin) const ContinueWatchingSection(),
                    downloads(),
                    if (hasSeerr) requests(),
                  ],
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    nowPlaying(),
                    upcoming(),
                    if (hasProwlarr) indexers(),
                  ],
                ),
              ),
            ],
          )
        else ...[
          if (hasJellyfin) const ContinueWatchingSection(),
          downloads(),
          nowPlaying(),
          if (hasSeerr) requests(),
          upcoming(),
          if (hasProwlarr) indexers(),
        ],
        if (hasJellyfin) const RecentlyAddedSection(),
        // Discover lives here too, so everything is on one screen.
        const DiscoverSection(),
      ],
    );
  }
}

String longDayFull(DateTime d) =>
    '${weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';

class _NowPlayingRow extends StatelessWidget {
  const _NowPlayingRow(this.n);
  final NowPlaying n;

  @override
  Widget build(BuildContext context) {
    final pos = n.positionSecs.toInt();
    final run = n.runtimeSecs?.toInt();
    return Tappable(
      onTap: () => openPage(
        context,
        RemotePage(sessionId: n.sessionId, serviceId: n.serviceId),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Poster(url: n.imageUrl, seed: n.title, width: 40, height: 58),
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
                        n.title,
                        style: T.row,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(fmtClock(pos), style: T.secText),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        prettySub(null, n.subtitle),
                        style: T.sec,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (run != null) Text('of ${fmtClock(run)}', style: T.meta),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${n.user} on ${n.device}${n.paused ? ', paused' : ''}',
                  style: T.meta,
                ),
                if (run != null && run > 0) ...[
                  const SizedBox(height: 6),
                  Bar2(pos / run),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
