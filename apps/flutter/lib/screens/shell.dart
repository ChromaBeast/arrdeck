import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    as flutter
    show CallbackShortcuts, NavigatorPopHandler, SingleActivator;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/widgets.dart';
import '../src/rust/api/models.dart';
import 'calendar.dart';
import 'discover.dart';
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
  ('Discover', Icons.explore_outlined),
];

Widget _page(int i) => switch (i) {
  0 => const OverviewPage(),
  1 => const QueuePage(),
  2 => const LibraryPage(),
  3 => const CalendarPage(),
  _ => const DiscoverHomePage(),
};

class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    final wide = isWide(context);
    final compact = MediaQuery.sizeOf(context).width < 1080;
    final isMac = Theme.of(context).platform == TargetPlatform.macOS;

    void search() => openAddTitle(context, ref.read(libKindProvider));
    void refresh() {
      switch (ref.read(tabProvider)) {
        case 0:
          ref.invalidate(dashboardProvider);
          ref.invalidate(queueProvider);
        case 1:
          ref.invalidate(queueProvider);
        case 2:
          ref.invalidate(libraryProvider(ref.read(libKindProvider)));
        case 3:
          ref.invalidate(calendarProvider);
        case 4:
          ref.invalidate(discoverProvider);
      }
    }

    return flutter.CallbackShortcuts(
      bindings: {
        if (wide) ...{
          flutter.SingleActivator(
            LogicalKeyboardKey.keyK,
            meta: isMac,
            control: !isMac,
          ): search,
          flutter.SingleActivator(
            LogicalKeyboardKey.keyR,
            meta: isMac,
            control: !isMac,
          ): refresh,
        },
      },
      child: Scaffold(
        body: Row(
          children: [
            if (wide) ...[
              _Sidebar(compact: compact),
              const VerticalDivider(width: 1, thickness: 1, color: C.line),
            ],
            Expanded(
              key: const ValueKey('shell-content'),
              child: flutter.NavigatorPopHandler<void>(
                onPopWithResult: (_) => shellNavKey.currentState?.maybePop(),
                child: Navigator(
                  key: shellNavKey,
                  onGenerateRoute: (_) => MaterialPageRoute(
                    builder: (_) => Consumer(
                      builder: (context, ref, _) {
                        final wide = isWide(context);
                        return SafeArea(
                          top: !wide,
                          bottom: false,
                          child: _page(ref.watch(tabProvider)),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        floatingActionButton: !wide && tab == 2 ? const AddTitleFab() : null,
        bottomNavigationBar: wide
            ? null
            : _TabBar(
                index: tab,
                onTap: (index) {
                  shellNavKey.currentState?.popUntil((route) => route.isFirst);
                  ref.read(tabProvider.notifier).set(index);
                },
              ),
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
            child: Semantics(
              button: true,
              selected: i == index,
              child: Tappable(
                onTap: () => onTap(i),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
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
          ),
      ],
    ),
  );
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.compact});
  final bool compact;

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
    }) => Tooltip(
      message: label,
      child: Semantics(
        selected: selected,
        button: true,
        label: compact ? label : null,
        child: Tappable(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            margin: const EdgeInsets.symmetric(vertical: 1),
            padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
            decoration: BoxDecoration(
              color: selected ? C.raised : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: selected ? C.accent : C.secondary),
                if (!compact) ...[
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
              ],
            ),
          ),
        ),
      ),
    );
    return Container(
      width: compact ? 68 : kSidebar,
      color: C.surface,
      padding: const EdgeInsets.all(12),
      child: SafeArea(
        child: ListView(
          children: [
            if (!compact)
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
            const SizedBox(height: 12),
            item(
              Theme.of(context).platform == TargetPlatform.macOS
                  ? 'Search and add title (⌘K)'
                  : 'Search and add title (Ctrl+K)',
              Icons.search,
              false,
              () => openAddTitle(context, ref.read(libKindProvider)),
            ),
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
