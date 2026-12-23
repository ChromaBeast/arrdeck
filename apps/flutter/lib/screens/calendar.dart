import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/open_media.dart';
import '../ui/rows.dart';
import '../ui/filter_panel.dart';
import '../ui/screen_filters.dart';
import '../ui/widgets.dart';

/// Opens the title page behind a calendar entry, where it can be searched for.
Future<void> openCalendarEntry(
  BuildContext context,
  WidgetRef ref,
  CalendarEntry e,
) async {
  if (e.mediaId == null) return;
  await openLibraryItem(
    context,
    ref,
    kind: e.kind,
    serviceId: e.serviceId,
    mediaId: e.mediaId!,
    title: e.title,
  );
}

DateTime _sunday(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday % 7));
}

DateTime _localDay(CalendarEntry e) {
  final l = DateTime.fromMillisecondsSinceEpoch(e.airDate * 1000, isUtc: true);
  final allDay = e.airDate % 86400 == 0 && e.kind != MediaKind.series;
  final d = allDay ? l : l.toLocal();
  return DateTime(d.year, d.month, d.day);
}

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});
  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime week = _sunday(DateTime.now());
  late DateTime selected = DateTime.now();
  Map<String, String> picks = const {};

  Widget _filters(List<CalendarEntry> all) => FilterPanel(
    picks: picks,
    onChanged: (v) {
      ref
          .read(calendarUnmonitoredProvider.notifier)
          .set(v['unmonitored'] != null);
      setState(() => picks = v);
    },
    choices: [
      const FilterChoice('status', 'Status', {
        '': 'Any status',
        'missing': 'Not on disk',
        'ondisk': 'On disk',
      }),
      const FilterChoice('kind', 'Type', {
        '': 'Any type',
        'series': 'TV',
        'movie': 'Movies',
        'artist': 'Music',
      }),
      const FilterChoice('release', 'Movie release', {
        '': 'Any release',
        'In cinemas': 'In cinemas',
        'Digital release': 'Digital',
        'Physical release': 'Physical',
      }),
      FilterChoice('service', 'Service', {
        '': 'All services',
        for (final s
            in ref.watch(servicesProvider).value ?? const <ServiceConfig>[])
          if (all.any((e) => e.serviceId == s.id)) s.id: s.name,
      }),
      const FilterChoice('unmonitored', 'Unmonitored', {
        '': 'Hidden',
        'show': 'Shown',
      }),
    ],
  );

  DateTime get today =>
      DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

  void shift(int weeks) => setState(() {
    week = week.add(Duration(days: 7 * weeks));
    selected = week;
  });

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final cal = ref.watch(calendarProvider(week));
    final all = cal.value?.entries ?? const <CalendarEntry>[];
    final entries = filterCalendar(all, picks);
    final byDay = <DateTime, List<CalendarEntry>>{};
    for (final e in entries) {
      byDay.putIfAbsent(_localDay(e), () => []).add(e);
    }
    final days = [for (var i = 0; i < 7; i++) week.add(Duration(days: i))];

    final filters = _filters(all);
    return wide
        ? _wide(days, byDay, cal, filters)
        : _phone(days, byDay, cal, filters);
  }

  Widget _phone(
    List<DateTime> days,
    Map<DateTime, List<CalendarEntry>> byDay,
    AsyncValue<CalendarResponse> cal,
    Widget filters,
  ) {
    final sel = DateTime(selected.year, selected.month, selected.day);
    final shownDays = days
        .where((d) => !d.isBefore(sel) && (byDay[d]?.isNotEmpty ?? false))
        .toList();
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 200) shift(v < 0 ? 1 : -1);
      },
      child: PageBody(
        onRefresh: () async {
          ref.invalidate(calendarProvider(week));
          await ref.read(calendarProvider(week).future);
        },
        children: [
          const PageTitle('Calendar'),
          const SizedBox(height: 16),
          filters,
          const SizedBox(height: 12),
          Row(
            children: [
              for (final d in days)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => selected = d),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 72),
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: d == sel ? C.accent : null,
                        borderRadius: BorderRadius.circular(R.pill),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            weekday(d),
                            style: T.meta.copyWith(
                              color: d == sel ? C.onAccent : C.meta,
                            ),
                          ),
                          Text(
                            '${d.day}',
                            style: T.row.copyWith(
                              color: d == sel ? C.onAccent : C.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (byDay[d]?.isNotEmpty ?? false)
                                  ? (d == sel ? C.onAccent : C.accent)
                                  : Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (cal.hasError)
            CenterMessage(
              'Couldn’t load the calendar',
              body: errorText(cal.error!),
            ),
          if (!cal.hasError && !cal.hasValue)
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child: SkeletonCalendar(),
            ),
          if (!cal.hasError && cal.hasValue && shownDays.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: CenterMessage(
                'Nothing scheduled',
                body: 'Swipe to look at another week.',
              ),
            ),
          for (final d in shownDays) ...[
            Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 8),
              child: Text(d == today ? 'Today' : longDay(d), style: T.section),
            ),
            RowList(
              children: [
                for (final e in byDay[d]!)
                  UpcomingRow(
                    entry: e,
                    showUpcoming: true,
                    onTap: () => openCalendarEntry(context, ref, e),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _wide(
    List<DateTime> days,
    Map<DateTime, List<CalendarEntry>> byDay,
    AsyncValue<CalendarResponse> cal,
    Widget filters,
  ) {
    final end = days.last;
    String md(DateTime d) => '${d.day} ${months[d.month - 1].substring(0, 3)}';
    return PageBody(
      wide: true,
      children: [
        PageTitle(
          'Calendar',
          trailing: Row(
            children: [
              RefreshIcon(onTap: () => ref.invalidate(calendarProvider(week))),
              Btn(
                'Today',
                compact: true,
                onTap: () => setState(() {
                  week = _sunday(DateTime.now());
                  selected = DateTime.now();
                }),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: () => shift(-1),
                child: const Icon(Icons.chevron_left, color: C.secondary),
              ),
              Text('${md(week)} to ${md(end)}', style: T.sec),
              GestureDetector(
                onTap: () => shift(1),
                child: const Icon(Icons.chevron_right, color: C.secondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Panel(
          child: SizedBox(
            height: 560,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 7; i++) ...[
                  if (i > 0)
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: C.line,
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                          child: Text(
                            '${weekday(days[i])} ${days[i].day}',
                            style: T.sec.copyWith(
                              color: days[i] == today ? C.accent : C.secondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                            children: [
                              if (cal.hasValue &&
                                  (byDay[days[i]]?.isEmpty ?? true))
                                Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Text('Nothing', style: T.meta),
                                ),
                              for (final e
                                  in byDay[days[i]] ?? const <CalendarEntry>[])
                                Tappable(
                                  onTap: () =>
                                      openCalendarEntry(context, ref, e),
                                  child: _Card(e),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.e);
  final CalendarEntry e;

  @override
  Widget build(BuildContext context) {
    final allDay = e.airDate % 86400 == 0 && e.kind != MediaKind.series;
    final l = DateTime.fromMillisecondsSinceEpoch(
      e.airDate * 1000,
      isUtc: true,
    ).toLocal();
    final time = allDay ? 'All day' : timeOfDay(context, l);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: C.raised,
        borderRadius: BorderRadius.circular(R.tile),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(time, style: T.meta),
          Text(
            e.title,
            style: T.label.copyWith(fontSize: 13),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            prettySub(e.kind, e.subtitle),
            style: T.meta,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (e.hasFile) const StatusText('On disk', C.success),
        ],
      ),
    );
  }
}
