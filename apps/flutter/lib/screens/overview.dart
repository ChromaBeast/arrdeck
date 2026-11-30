import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/update_panel.dart';
import '../ui/widgets.dart';
import 'remote.dart';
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

    Widget downloads() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Downloads',
          trailing: wide
              ? 'Open queue'
              : (d != null && d.totalSpeedBps > BigInt.zero
                    ? fmtSpeed(d.totalSpeedBps.toInt())
                    : null),
          onTrailing: wide ? () => ref.read(tabProvider.notifier).set(1) : null,
        ),
        if (queue.isLoading && items.isEmpty)
          const SizedBox(height: 80)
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
              for (final i in items.take(wide ? 5 : 3)) QueueRow(item: i),
            ],
          ),
      ],
    );

    Widget nowPlaying() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Now playing'),
        if (d == null || d.nowPlaying.isEmpty)
          Panel(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Nobody is watching.', style: T.sec),
            ),
          )
        else
          RowList(children: [for (final n in d.nowPlaying) _NowPlayingRow(n)]),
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
                UpcomingRow(entry: e, showDay: wide),
            ],
          ),
      ],
    );

    Future<void> refresh() async {
      await Future.wait([
        ref.refresh(dashboardProvider.future),
        ref.refresh(queueProvider.future),
      ]);
    }

    final header = PageTitle(
      'Overview',
      trailing: wide
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(longDayFull(now), style: T.sec),
                const SizedBox(width: 8),
                RefreshIcon(onTap: refresh),
              ],
            )
          : GestureDetector(
              onTap: () => openPage(context, const ServicesPage()),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.tune, size: 22, color: C.secondary),
              ),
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
            'Couldn’t load the overview',
            body: errorText(dash.error!),
          ),
        ],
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
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: downloads()),
              const SizedBox(width: 32),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [nowPlaying(), upcoming()],
                ),
              ),
            ],
          )
        else ...[
          downloads(),
          nowPlaying(),
          upcoming(),
        ],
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
