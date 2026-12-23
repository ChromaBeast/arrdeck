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
import 'wanted.dart';

/// Home holds the overview and Discover; search and add opens from the bar's last button.
const _tabs = [
  ('Home', Icons.home_outlined),
  ('Queue', Icons.file_download_outlined),
  ('Library', Icons.library_books_outlined),
  ('Calendar', Icons.calendar_today_outlined),
];

Widget _page(int i) => switch (i) {
  1 => const QueuePage(),
  2 => const LibraryPage(),
  3 => const CalendarPage(),
  _ => const OverviewPage(),
};

/// The one search entry point: Sonarr / Radarr / Lidarr search adds titles
/// directly; with only Jellyseerr, its search requests them.
void openSearch(BuildContext context, WidgetRef ref) {
  final services = ref.read(servicesProvider).value ?? const <ServiceConfig>[];
  final hasArr = services.any(
    (s) =>
        s.kind == ServiceKind.sonarr ||
        s.kind == ServiceKind.radarr ||
        s.kind == ServiceKind.lidarr,
  );
  if (!hasArr && services.any((s) => s.kind == ServiceKind.jellyseerr)) {
    openPage(context, const DiscoverPage());
  } else {
    openAddTitle(context, ref.read(libKindProvider));
  }
}

class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    final wide = isWide(context);
    final compact = MediaQuery.sizeOf(context).width < 1080;
    final isMac = Theme.of(context).platform == TargetPlatform.macOS;

    void search() => openSearch(context, ref);
    void refresh() {
      switch (ref.read(tabProvider)) {
        case 0:
          ref.invalidate(dashboardProvider);
          ref.invalidate(queueProvider);
          ref.invalidate(discoverProvider);
        case 1:
          ref.invalidate(queueProvider);
        case 2:
          ref.invalidate(libraryProvider(ref.read(libKindProvider)));
        case 3:
          ref.invalidate(calendarProvider);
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
            if (wide) ...[_Sidebar(compact: compact)],
            Expanded(
              key: const ValueKey('shell-content'),
              child: Column(
                children: [
                  const _DemoBanner(),
                  Expanded(
                    child: Consumer(
                      builder: (context, ref, child) => _DemoBanner.visible(ref)
                          ? MediaQuery.removePadding(
                              context: context,
                              removeTop: true,
                              child: child!,
                            )
                          : child!,
                      child: _content(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : _TabBar(
                index: tab,
                onTap: (index) {
                  shellNavKey.currentState?.popUntil((route) => route.isFirst);
                  ref.read(tabProvider.notifier).set(index);
                },
                onSearch: search,
              ),
      ),
    );
  }

  Widget _content() => flutter.NavigatorPopHandler<void>(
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
  );
}

/// Shown while the user explores demo data, so there's always a way back to
/// connecting their own server.
class _DemoBanner extends ConsumerWidget {
  const _DemoBanner();

  static bool visible(WidgetRef ref) =>
      ref.watch(demoProvider) && ref.read(demoProvider.notifier).chosenByUser;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!visible(ref)) return const SizedBox.shrink();
    final notifier = ref.read(demoProvider.notifier);
    return Material(
      color: C.raised,
      child: SafeArea(
        bottom: false,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: C.line)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(
            children: [
              Expanded(child: Text('You’re exploring demo data', style: T.sec)),
              Btn(
                'Connect my server',
                kind: BtnKind.text,
                compact: true,
                onTap: () {
                  shellNavKey.currentState?.popUntil((r) => r.isFirst);
                  notifier.disable();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The floating pill bar on phones.
class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.onTap,
    required this.onSearch,
  });
  final int index;
  final ValueChanged<int> onTap;
  final VoidCallback onSearch;

  Widget _item({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
    Key? key,
  }) {
    final color = selected ? C.accent : C.meta;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? C.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(R.hero),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: key,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: color),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.meta.copyWith(
                      color: color,
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(34),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            for (var i = 0; i < _tabs.length; i++)
              _item(
                label: _tabs[i].$1,
                icon: _tabs[i].$2,
                selected: i == index,
                onTap: () => onTap(i),
              ),
            // Opens search and add over the current tab rather than switching.
            _item(
              key: const Key('add-title'),
              label: 'Search',
              icon: Icons.search,
              selected: false,
              onTap: onSearch,
            ),
          ],
        ),
      ),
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
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Material(
            color: selected ? C.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(R.input),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 46),
                padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 14),
                child: Row(
                  mainAxisAlignment: compact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: selected ? C.accent : C.secondary,
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          style: selected
                              ? T.label
                              : T.secText.copyWith(color: C.secondary),
                        ),
                      ),
                      ?trailing,
                    ],
                  ],
                ),
              ),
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
                padding: EdgeInsets.fromLTRB(14, 8, 12, 20),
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
            item(
              'Discover',
              Icons.explore_outlined,
              false,
              () => openPage(context, const DiscoverHomePage()),
            ),
            item(
              'Wanted',
              Icons.playlist_add_check,
              false,
              () => openPage(context, const WantedPage()),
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
              () => openSearch(context, ref),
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
