import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/release_filters.dart';
import '../ui/rows.dart';
import '../ui/filter_panel.dart';
import '../ui/screen_filters.dart';
import '../ui/widgets.dart';
import 'releases.dart';
import 'services.dart';

String _n(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Prowlarr indexers: health, stats, on/off and a test of every indexer.
class IndexersPage extends ConsumerStatefulWidget {
  const IndexersPage({super.key});
  @override
  ConsumerState<IndexersPage> createState() => _IndexersPageState();
}

class _IndexersPageState extends ConsumerState<IndexersPage> {
  Map<String, String> picks = const {};

  /// Switch positions the user just changed, shown until the reload arrives.
  final pending = <String, bool>{};
  Map<String, IndexerTest>? tests;
  bool testing = false;

  Future<void> _toggle(Indexer i, bool on) async {
    setState(() => pending[i.id] = on);
    try {
      await ref.read(backendProvider).setIndexerEnabled(i, on);
      ref.invalidate(indexersProvider);
      await ref.read(indexersProvider.future);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => pending.remove(i.id));
    }
  }

  Future<void> _testAll() async {
    final ids = {
      for (final s in ref.read(servicesProvider).value ?? <ServiceConfig>[])
        if (s.kind == ServiceKind.prowlarr) s.id,
    };
    setState(() => testing = true);
    final out = <String, IndexerTest>{};
    try {
      for (final id in ids) {
        for (final t in await ref.read(backendProvider).testIndexers(id)) {
          out[t.indexerId] = t;
        }
      }
      if (!mounted) return;
      final failed = out.values.where((t) => !t.ok).length;
      toast(
        context,
        failed == 0
            ? 'All ${pluralize(out.length, 'indexer')} passed'
            : '${pluralize(failed, 'indexer')} failed the test',
        error: failed > 0,
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) {
        setState(() {
          testing = false;
          tests = out;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final res = ref.watch(indexersProvider);
    final list = res.value?.indexers ?? const <Indexer>[];
    final on = list.where((i) => pending[i.id] ?? i.enabled).length;
    final failing = list
        .where((i) => i.disabledUntil != null || (tests?[i.id]?.ok == false))
        .length;

    final shown = filterIndexers(
      list,
      picks,
      (i) => i.disabledUntil != null || tests?[i.id]?.ok == false,
    );

    Future<void> refresh() async {
      ref.invalidate(indexersProvider);
      await ref.read(indexersProvider.future);
    }

    final header = PageTitle(
      'Indexers',
      subtitle: list.isEmpty
          ? null
          : '$on of ${list.length} enabled${failing > 0 ? ', $failing failing' : ''}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: 'Search indexers',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => openPage(context, const IndexerSearchPage()),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.search, size: 22, color: C.secondary),
              ),
            ),
          ),
          if (wide) RefreshIcon(onTap: refresh),
          const SizedBox(width: 4),
          Btn(
            'Test all',
            compact: true,
            loading: testing,
            onTap: list.isEmpty ? null : _testAll,
          ),
        ],
      ),
    );

    final children = <Widget>[
      if (!wide) ...[
        const Align(alignment: Alignment.centerLeft, child: BackLink('Back')),
        const SizedBox(height: 16),
      ],
      header,
      const SizedBox(height: 16),
      for (final f in res.value?.errors ?? const <ServiceFailure>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ProblemPanel(
            failure: f,
            onFix: () => openPage(context, ServicesPage(selectId: f.serviceId)),
          ),
        ),
      if (list.isNotEmpty) ...[
        FilterPanel(
          picks: picks,
          onChanged: (v) => setState(() => picks = v),
          choices: const [
            FilterChoice('state', 'State', {
              '': 'All',
              'enabled': 'Enabled',
              'disabled': 'Disabled',
              'failing': 'Failing',
            }),
            FilterChoice('protocol', 'Protocol', {
              '': 'Any protocol',
              'torrent': 'Torrent',
              'usenet': 'Usenet',
            }),
            FilterChoice('privacy', 'Privacy', {
              '': 'Any',
              'public': 'Public',
              'semiPrivate': 'Semi-private',
              'private': 'Private',
            }),
            FilterChoice('sort', 'Sort by', {
              '': 'Default',
              'priority': 'Priority',
              'response': 'Response time',
              'failed': 'Failed queries',
              'grabs': 'Grabs',
              'name': 'Name',
            }),
          ],
        ),
        const SizedBox(height: 12),
      ],
      if (res.isLoading && list.isEmpty)
        const SkeletonList()
      else if (res.hasError)
        CenterMessage('Couldn’t load indexers', body: errorText(res.error!))
      else if (list.isEmpty && (res.value?.errors.isEmpty ?? true))
        const CenterMessage(
          'No indexers yet',
          body: 'Add indexers in Prowlarr and they show up here.',
        )
      else if (shown.isEmpty && list.isNotEmpty)
        const CenterMessage('No indexers match these filters')
      else
        RowList(
          children: [
            for (final i in shown)
              _IndexerRow(
                indexer: i,
                enabled: pending[i.id] ?? i.enabled,
                test: tests?[i.id],
                onToggle: pending.containsKey(i.id)
                    ? null
                    : (v) => _toggle(i, v),
              ),
          ],
        ),
    ];

    final body = PageBody(wide: wide, onRefresh: refresh, children: children);
    return Scaffold(body: wide ? body : SafeArea(child: body));
  }
}

class _IndexerRow extends StatelessWidget {
  const _IndexerRow({
    required this.indexer,
    required this.enabled,
    required this.test,
    required this.onToggle,
  });
  final Indexer indexer;
  final bool enabled;
  final IndexerTest? test;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    final i = indexer;
    final proto = switch (i.protocol) {
      TransferProtocol.usenet => 'Usenet',
      TransferProtocol.torrent => 'Torrent',
      null => 'Indexer',
    };
    final privacy = switch (i.privacy) {
      'semiPrivate' => 'semi-private',
      final p => p,
    };
    final paused = i.disabledUntil == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(i.disabledUntil! * 1000);
    final (status, color) = test != null
        ? (test!.ok
              ? ('Test passed', C.success)
              : (test!.message ?? 'Test failed', C.error))
        : paused != null
        ? (
            'Paused after failures until ${timeOfDay(context, paused)}',
            C.warning,
          )
        : !enabled
        ? ('Off', C.meta)
        : ('Working', C.success);
    final stats = [
      if (i.queries > 0) '${_n(i.queries)} queries',
      if (i.grabs > 0) '${_n(i.grabs)} grabs',
      if (i.failedQueries > 0) '${_n(i.failedQueries)} failed',
      if (i.avgResponseMs != null && i.avgResponseMs! > 0)
        '${_n(i.avgResponseMs!)} ms',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.name, style: T.row),
                Text('$proto, $privacy', style: T.sec),
                StatusText(status, color),
                if (stats.isNotEmpty) Text(stats, style: T.meta),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Opacity(
            opacity: onToggle == null ? 0.5 : 1,
            child: Switch2(value: enabled, onChanged: onToggle ?? (_) {}),
          ),
        ],
      ),
    );
  }
}

/// Manual search across every enabled Prowlarr indexer.
class IndexerSearchPage extends ConsumerStatefulWidget {
  const IndexerSearchPage({super.key});
  @override
  ConsumerState<IndexerSearchPage> createState() => _IndexerSearchPageState();
}

class _IndexerSearchPageState extends ConsumerState<IndexerSearchPage> {
  final ctrl = TextEditingController();
  List<Release>? results;
  String? error;
  bool loading = false;
  String filter = 'All';
  ReleaseCategory? category;
  ReleaseSort sort = ReleaseSort.newest;
  bool showAdult = false;
  bool loadingMore = false, more = false;
  Map<String, String> picks = const {};
  final nameFilter = TextEditingController();
  final grabbing = <String>{};

  /// Newznab category to search in; 0 is all of them.
  int scope = 0;

  /// The last search sent, so a change of [scope] can repeat it.
  String requested = '';

  /// What [results] are for, and how many a further page skips.
  String searched = '';
  int searchedScope = 0;
  int offset = 0;
  int _revision = 0;

  static const _pageSize = 100;

  @override
  void dispose() {
    ctrl.dispose();
    nameFilter.dispose();
    super.dispose();
  }

  ServiceConfig? get _svc =>
      (ref.read(servicesProvider).value ?? const <ServiceConfig>[])
          .where((s) => s.kind == ServiceKind.prowlarr)
          .firstOrNull;

  Future<List<Release>> _page(
    String serviceId,
    String term,
    int scope,
    int offset,
  ) => ref
      .read(backendProvider)
      .indexerSearch(
        serviceId,
        term,
        categories: [if (scope != 0) scope],
        offset: offset,
      );

  Future<void> _more() async {
    final svc = _svc;
    if (svc == null || loadingMore || loading) return;
    final revision = _revision;
    setState(() => loadingMore = true);
    try {
      final next = await _page(
        svc.id,
        searched,
        searchedScope,
        offset + _pageSize,
      );
      if (!mounted || revision != _revision) return;
      // Indexers that can't page send the same results again.
      final known = {for (final r in results!) (r.indexerId, r.guid)};
      final fresh = [
        for (final r in next)
          if (known.add((r.indexerId, r.guid))) r,
      ];
      setState(() {
        offset += _pageSize;
        more = fresh.isNotEmpty;
        results = [...results!, ...fresh];
      });
      if (fresh.isEmpty) toast(context, 'No more results');
    } catch (e) {
      if (mounted && revision == _revision) {
        toast(context, errorText(e), error: true);
      }
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  Future<void> _search(String term) async {
    term = term.trim();
    if (term.isEmpty) return;
    final svc = _svc;
    if (svc == null) {
      setState(() => error = 'Add Prowlarr in Services to search indexers.');
      return;
    }
    final revision = ++_revision;
    final within = scope;
    requested = term;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await _page(svc.id, term, within, 0);
      if (mounted && revision == _revision) {
        nameFilter.clear();
        setState(() {
          results = r;
          searched = term;
          searchedScope = within;
          offset = 0;
          more = r.length >= _pageSize;
          picks = const {};
          filter = 'All';
          category = null;
          showAdult = false;
        });
      }
    } catch (e) {
      if (mounted && revision == _revision) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted && revision == _revision) setState(() => loading = false);
    }
  }

  Future<void> _grab(Release r) async {
    setState(() => grabbing.add(r.guid));
    try {
      await ref.read(backendProvider).grab(r);
      if (mounted) toast(context, 'Sent to your download client');
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => grabbing.remove(r.guid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final all = results ?? const <Release>[];
    String proto(Release r) =>
        r.protocol == TransferProtocol.usenet ? 'Usenet' : 'Torrent';
    final categories = {for (final r in all) r: categoryOf(r)};
    final hasAdult = categories.containsValue(ReleaseCategory.adult);
    final visible = [
      for (final r in all)
        if (showAdult || categories[r] != ReleaseCategory.adult) r,
    ];
    final present = [
      for (final c in ReleaseCategory.values)
        if (visible.any((r) => categories[r] == c)) c,
    ];
    final selected = present.contains(category) ? category : null;
    final counts = {
      for (final p in ['Torrent', 'Usenet'])
        p: visible.where((r) => proto(r) == p).length,
    };
    // A protocol with nothing left to show has no tab, so don't filter by it.
    final protocol = counts.values.every((c) => c > 0) ? filter : 'All';
    final shown = sortReleases([
      for (final r in filterReleases(visible, picks, nameFilter.text))
        if ((protocol == 'All' || proto(r) == protocol) &&
            (selected == null || categories[r] == selected))
          r,
    ], sort);

    final body = PageBody(
      wide: wide,
      children: [
        if (!wide) ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: BackLink('Indexers'),
          ),
          const SizedBox(height: 16),
        ],
        const PageTitle('Search indexers'),
        const SizedBox(height: 16),
        SearchField(
          controller: ctrl,
          hint: 'Release name, then press Enter',
          loading: loading,
          onChanged: (_) {},
          onSubmitted: _search,
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: wide ? 210 : double.infinity,
          child: Select<int>(
            label: 'Search in',
            value: scope,
            items: const {
              0: 'Everything',
              2000: 'Movies',
              5000: 'TV',
              3000: 'Music',
              7000: 'Books',
            },
            onChanged: (v) {
              setState(() => scope = v);
              if (requested.isNotEmpty) _search(requested);
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Searches every enabled indexer in Prowlarr. Grabbed releases go '
          'to the download client set up in Prowlarr.',
          style: T.meta,
        ),
        const SizedBox(height: 16),
        if (error != null)
          CenterMessage('Couldn’t search', body: error)
        else if (results != null && all.isEmpty)
          const CenterMessage(
            'Nothing found',
            body: 'Try fewer words, or check that your indexers are on.',
          )
        else if (all.isNotEmpty) ...[
          if (counts.values.every((c) => c > 0)) ...[
            Segmented<String>(
              value: protocol,
              onChanged: (v) => setState(() => filter = v),
              options: [
                ('All', 'All', visible.length),
                for (final e in counts.entries) (e.key, e.key, e.value),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (present.length > 1) ...[
            ChipScroller<ReleaseCategory?>(
              value: selected,
              onChanged: (v) => setState(() => category = v),
              options: [
                (null, 'Any category', null),
                for (final c in present) (c, c.label, null),
              ],
            ),
            const SizedBox(height: 8),
          ],
          ChipScroller<ReleaseSort>(
            value: sort,
            onChanged: (v) => setState(() => sort = v),
            options: [
              for (final s in const [
                ReleaseSort.newest,
                ReleaseSort.seeders,
                ReleaseSort.largest,
                ReleaseSort.smallest,
                ReleaseSort.indexer,
                ReleaseSort.title,
              ])
                (s, s.label, null),
            ],
          ),
          const SizedBox(height: 8),
          FilterPanel(
            picks: picks,
            search: nameFilter,
            onChanged: (v) => setState(() => picks = v),
            choices: [
              FilterChoice('resolution', 'Resolution', {
                '': 'Any resolution',
                for (final x in resolutionOrder)
                  if (all.any((r) => resolutionOf(r) == x)) x: x,
              }),
              FilterChoice(
                'indexer',
                'Indexer',
                anyOption('Any indexer', all.map((r) => r.indexer)),
              ),
              seedersChoice,
              ...releaseNameChoices(),
            ],
          ),
          const SizedBox(height: 12),
          if (hasAdult) ...[
            Panel(
              child: ToggleRow(
                title: 'Show adult results',
                subtitle: 'Hidden unless you turn this on.',
                value: showAdult,
                onChanged: (v) => setState(() => showAdult = v),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (shown.isEmpty)
            const CenterMessage(
              'No results match',
              body: 'Change the filters, or show adult results.',
            ),
          RowList(
            children: [
              for (final r in shown)
                ReleaseRow(
                  r: r,
                  primary: false,
                  busy: grabbing.contains(r.guid),
                  onGrab: () => _grab(r),
                ),
            ],
          ),
          if (more) ...[
            const SizedBox(height: 12),
            Center(
              child: Btn(
                'Load more',
                compact: true,
                loading: loadingMore,
                onTap: _more,
              ),
            ),
          ],
        ],
      ],
    );
    return Scaffold(body: wide ? body : SafeArea(child: body));
  }
}
