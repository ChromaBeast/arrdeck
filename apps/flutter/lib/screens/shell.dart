import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/widgets.dart';
import '../src/rust/api/models.dart';
import 'calendar.dart';
import 'indexers.dart';
import 'library.dart';
import 'overview.dart';
import 'queue.dart';
import 'requests.dart';
import 'search.dart';
import 'services.dart';

const _tabs = [
  ('Overview', Icons.grid_view_outlined),
  ('Queue', Icons.file_download_outlined),
  ('Library', Icons.library_books_outlined),
  ('Calendar', Icons.calendar_today_outlined),
];

Widget _page(int i) => switch (i) {
  0 => const OverviewPage(),
  1 => const QueuePage(),
  2 => const LibraryPage(),
  _ => const CalendarPage(),
};

class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    if (isWide(context)) {
      return Scaffold(
        body: Row(
          children: [
            const _Sidebar(),
            const VerticalDivider(width: 1, thickness: 1, color: C.line),
            Expanded(
              child: Navigator(
                key: shellNavKey,
                onGenerateRoute: (_) => MaterialPageRoute(
                  builder: (_) => Consumer(
                    builder: (_, ref, _) => _page(ref.watch(tabProvider)),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(bottom: false, child: _page(tab)),
      floatingActionButton: tab == 2 ? const AddTitleFab() : null,
      bottomNavigationBar: _TabBar(
        index: tab,
        onTap: ref.read(tabProvider.notifier).set,
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: C.surface,
      border: Border(top: BorderSide(color: C.line)),
    ),
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    child: Row(
      children: [
        for (var i = 0; i < _tabs.length; i++)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(i),
              child: SizedBox(
                height: 56,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _tabs[i].$2,
                      size: 24,
                      color: i == index ? C.accent : C.meta,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _tabs[i].$1,
                      style: T.meta.copyWith(
                        color: i == index ? C.accent : C.meta,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    final active = ref.watch(dashboardProvider).value?.activeDownloads;
    final problems = ref.watch(problemCountProvider);
    Widget item(
      String label,
      IconData icon,
      bool selected,
      VoidCallback onTap, {
      Widget? trailing,
    }) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 36,
        margin: const EdgeInsets.symmetric(vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? C.raised : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: selected ? C.accent : C.secondary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: T.secText.copyWith(
                  color: selected ? C.text : C.secondary,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    return Container(
      width: kSidebar,
      color: C.surface,
      padding: const EdgeInsets.all(12),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 20),
              child: ArrDeckBrand(),
            ),
            for (var i = 0; i < _tabs.length; i++)
              item(
                _tabs[i].$1,
                _tabs[i].$2,
                i == tab,
                () {
                  shellNavKey.currentState?.popUntil((r) => r.isFirst);
                  ref.read(tabProvider.notifier).set(i);
                },
                trailing: i == 1 && (active ?? 0) > 0
                    ? Text('$active', style: T.meta)
                    : null,
              ),
            if (ref.watch(hasKindProvider(ServiceKind.jellyseerr)))
              item(
                'Requests',
                Icons.inbox_outlined,
                false,
                () => openPage(context, const RequestsPage()),
                trailing: Consumer(
                  builder: (_, ref, _) {
                    final n =
                        (ref.watch(requestsProvider).value?.requests ??
                                const <MediaRequest>[])
                            .where((r) => r.status == RequestStatus.pending)
                            .length;
                    return n > 0 ? Text('$n', style: T.meta) : const SizedBox();
                  },
                ),
              ),
            if (ref.watch(hasKindProvider(ServiceKind.prowlarr)))
              item(
                'Indexers',
                Icons.travel_explore_outlined,
                false,
                () => openPage(context, const IndexersPage()),
              ),
            const Spacer(),
            item(
              'Services',
              Icons.tune,
              false,
              () => openPage(context, const ServicesPage()),
              trailing: problems > 0
                  ? StatusText(pluralize(problems, 'problem'), C.error)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
