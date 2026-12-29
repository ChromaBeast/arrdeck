import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/content_rating.dart';
import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/discover_filters.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/season_choice.dart';
import '../ui/widgets.dart';
import 'detail.dart';
import 'requests.dart';
import 'search.dart';
import 'services.dart';

/// Status line for a title the user already has, has asked for, or is downloading.
(String, Color, IconData)? discoverStateLabel(DiscoverState s) => switch (s) {
  DiscoverState.available => (
    'In your library',
    C.success,
    Icons.check_circle_outline,
  ),
  DiscoverState.downloading => ('Downloading', C.accent, Icons.downloading),
  DiscoverState.wanted => (
    'Added, waiting for a release',
    C.accent,
    Icons.schedule,
  ),
  DiscoverState.requested => ('Requested', C.warning, Icons.inbox_outlined),
  DiscoverState.missing => null,
};

ServiceKind _arrFor(MediaKind k) =>
    k == MediaKind.series ? ServiceKind.sonarr : ServiceKind.radarr;

/// Sonarr (shows) or Radarr (movies) servers a title can be added to directly.
List<ServiceConfig> _arrTargets(List<ServiceConfig> services, MediaKind k) => [
  for (final s in services)
    if (s.kind == _arrFor(k)) s,
];

/// The Jellyseerr that listed [t], or any Jellyseerr.
ServiceConfig? _seerrFor(List<ServiceConfig> services, DiscoverTitle t) {
  final all = services.where((s) => s.kind == ServiceKind.jellyseerr);
  return all.where((s) => s.id == t.seerrId).firstOrNull ?? all.firstOrNull;
}

/// The server's name, plus its address when another server has the same name.
String _serverLabel(ServiceConfig server, List<ServiceConfig> all) {
  if (!all.any((o) => o.id != server.id && o.name == server.name)) {
    return server.name;
  }
  final uri = Uri.tryParse(server.baseUrl);
  if (uri == null || uri.host.isEmpty) return '${server.name} (${server.id})';
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${server.name} (${uri.host}$port${uri.path})';
}

String _kindLabel(MediaKind k) => k == MediaKind.movie ? 'Movie' : 'TV show';

String _meta(DiscoverTitle t) => [
  if (t.year != null) '${t.year}',
  _kindLabel(t.kind),
  if (t.rating != null) '${t.rating!.toStringAsFixed(1)} / 10',
].join(' · ');

/// Adds [t] to Sonarr / Radarr ([serviceId], or the first one) with the add sheet's
/// profile and folder defaults, monitoring and search on. Without Sonarr / Radarr for
/// its kind, requests it in Jellyseerr instead. Returns the title's new state, or null
/// when nothing was sent.
Future<DiscoverState?> sendForDownload(
  BuildContext context,
  WidgetRef ref,
  DiscoverTitle t, {
  String? serviceId,
}) async {
  final services = ref.read(servicesProvider).value ?? const <ServiceConfig>[];
  final arrs = _arrTargets(services, t.kind);
  final target =
      arrs.where((s) => s.id == serviceId).firstOrNull ?? arrs.firstOrNull;
  final backend = ref.read(backendProvider);
  if (target != null) {
    final SearchResult result;
    try {
      result = await backend.discoverLookup(target.id, t);
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
      return null;
    }
    if (result.alreadyAdded) {
      // Refreshing Discover picks up its real status (waiting, downloading, ...).
      ref.invalidate(discoverProvider);
      if (context.mounted) {
        toast(context, '${t.title} is already in ${target.name}');
      }
      return null;
    }
    if (!context.mounted) return null;
    final added = await openOverlay<MediaItem>(
      context,
      (_) => AddSheet(result: result),
    );
    if (added == null) return null;
    ref.invalidate(libraryProvider(added.kind));
    ref.invalidate(discoverProvider);
    if (context.mounted) toast(context, 'Added ${t.title} to ${target.name}');
    return DiscoverState.wanted;
  }
  final seerr = _seerrFor(services, t);
  if (seerr == null) return null;
  if (!context.mounted) return null;
  final choice = await askRequest(
    context,
    ref,
    serviceId: seerr.id,
    kind: t.kind,
    title: t.title,
  );
  // The page may have closed while the dialog was up.
  if (choice == null || !context.mounted) return null;
  try {
    await backend.requestMedia(
      DiscoverItem(
        serviceId: seerr.id,
        kind: t.kind,
        tmdbId: t.tmdbId,
        title: t.title,
        year: t.year,
        overview: t.overview,
        posterUrl: t.posterUrl,
        availability: Availability.unknown,
        genres: t.genres,
      ),
      seasons: choice.seasons,
      is4K: choice.is4K,
    );
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
    return null;
  }
  ref.invalidate(requestsProvider);
  ref.invalidate(discoverProvider);
  if (context.mounted) toast(context, 'Requested ${t.title}');
  return DiscoverState.requested;
}

/// "Download" with Sonarr / Radarr, "Request" with only Jellyseerr.
String? _actionLabel(List<ServiceConfig> services, DiscoverTitle t) =>
    _arrTargets(services, t.kind).isNotEmpty
    ? 'Download'
    : _seerrFor(services, t) != null
    ? 'Request'
    : null;

Future<void> _openInLibrary(
  BuildContext context,
  WidgetRef ref,
  DiscoverTitle t,
) async {
  final id = t.libraryId;
  if (id == null) return;
  try {
    final lib = await ref.read(libraryProvider(t.kind).future);
    final item = lib.items.where((i) => i.id == id).firstOrNull;
    if (!context.mounted) return;
    if (item == null) {
      toast(context, 'Couldn’t find ${t.title} in your library', error: true);
      return;
    }
    openPage(context, DetailPage(item: item));
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
  }
}

void openDiscoverTitle(BuildContext context, DiscoverTitle t) =>
    openPage(context, DiscoverTitlePage(title: t));

/// Whether two listings are the same title. Shows from TVmaze have no TMDB id,
/// so shows match on TVDB id when both have one.
bool sameDiscoverTitle(DiscoverTitle a, DiscoverTitle b) {
  if (a.kind != b.kind) return false;
  if (a.tvdbId != null && b.tvdbId != null) return a.tvdbId == b.tvdbId;
  return a.tmdbId > 0 && a.tmdbId == b.tmdbId;
}

/// Something to browse: Jellyseerr or Radarr lists, or Sonarr (TV from TVmaze).
bool canDiscover(List<ServiceConfig> services) => services.any(
  (s) =>
      s.kind == ServiceKind.jellyseerr ||
      s.kind == ServiceKind.radarr ||
      s.kind == ServiceKind.sonarr,
);

/// Every title of [kind] across [rows], once each, the ones the user doesn't have first.
List<DiscoverTitle> discoverPicks(
  List<DiscoverRow> rows,
  MediaKind kind, {
  int max = 20,
}) {
  final all = <DiscoverTitle>[];
  for (final r in rows) {
    for (final t in r.items) {
      if (t.kind == kind && !all.any((x) => sameDiscoverTitle(x, t))) {
        all.add(t);
      }
    }
  }
  final fresh = all.where((t) => t.state == DiscoverState.missing);
  final rest = all.where((t) => t.state != DiscoverState.missing);
  return [...fresh, ...rest].take(max).toList();
}

// ---------------------------------------------------------------------------
// Home screen section: a movie row and a TV row, with the full page one tap away
// ---------------------------------------------------------------------------

class DiscoverSection extends ConsumerWidget {
  const DiscoverSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = isWide(context);
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    if (!canDiscover(services)) return const SizedBox.shrink();
    final res = ref.watch(discoverProvider);
    final limit = ref.watch(maxRatingProvider);
    final rows = [
      for (final r in res.value?.rows ?? const <DiscoverRow>[])
        DiscoverRow(
          id: r.id,
          title: r.title,
          items: const DiscoverFilters().apply(r.items, limit),
        ),
    ];
    final movies = discoverPicks(rows, MediaKind.movie);
    final shows = discoverPicks(rows, MediaKind.series);
    final header = SectionHeader(
      'Recommended',
      trailing: rows.isEmpty ? null : 'See all',
      onTrailing: () => openPage(context, const DiscoverHomePage()),
    );
    if (res.value == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          if (res.hasError)
            Panel(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Couldn’t load recommendations. ${errorText(res.error!)}',
                  style: T.sec,
                ),
              ),
            )
          else
            _Skeleton(pad: 0, wide: wide, hero: false, rows: 1),
        ],
      );
    }
    if (movies.isEmpty && shows.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('home-discover'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        if (movies.isNotEmpty)
          _PosterRow(
            id: 'home-movies',
            title: 'Movies',
            items: movies,
            pad: 0,
            wide: wide,
            first: true,
          ),
        if (shows.isNotEmpty)
          _PosterRow(
            id: 'home-shows',
            title: 'TV shows',
            items: shows,
            pad: 0,
            wide: wide,
            first: movies.isEmpty,
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Home: hero plus themed rows
// ---------------------------------------------------------------------------

class DiscoverHomePage extends ConsumerStatefulWidget {
  const DiscoverHomePage({super.key});

  @override
  ConsumerState<DiscoverHomePage> createState() => _DiscoverHomePageState();
}

class _DiscoverHomePageState extends ConsumerState<DiscoverHomePage> {
  DiscoverFilters filters = const DiscoverFilters();
  bool showFilters = false;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final pad = wide ? 32.0 : 16.0;
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final canBrowse = canDiscover(services);
    final pushed = Navigator.of(context).canPop();
    final res = ref.watch(discoverProvider);
    final data = res.value;

    Future<void> refresh() async {
      ref.invalidate(discoverProvider);
      await ref.read(discoverProvider.future);
    }

    final children = <Widget>[
      if (pushed)
        Padding(
          padding: EdgeInsets.fromLTRB(pad - 8, wide ? 12 : 4, pad, 0),
          child: const Align(
            alignment: Alignment.centerLeft,
            child: BackLink('Home'),
          ),
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(
          pad,
          pushed ? 4 : (wide ? 28 : 16),
          pad,
          16,
        ),
        child: PageTitle(
          'Discover',
          trailing: !canBrowse
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Search',
                      icon: const Icon(
                        Icons.search,
                        size: 22,
                        color: C.secondary,
                      ),
                      onPressed: () =>
                          services.any((s) => s.kind == ServiceKind.jellyseerr)
                          ? openPage(context, const DiscoverPage())
                          : openAddTitle(context, MediaKind.movie),
                    ),
                    Btn(
                      showFilters ? 'Hide filters' : 'Filters',
                      compact: true,
                      onTap: () => setState(() => showFilters = !showFilters),
                    ),
                    if (wide) RefreshIcon(onTap: refresh),
                  ],
                ),
        ),
      ),
    ];

    if (!canBrowse) {
      children.add(
        CenterMessage(
          'Nothing to browse yet',
          body: 'Connect Jellyseerr, Overseerr, Radarr or Sonarr to see trending and popular titles.',
          action: Btn(
            'Add a service',
            kind: BtnKind.primary,
            compact: true,
            onTap: () => openPage(context, const ServicesPage()),
          ),
        ),
      );
    } else if (data == null && res.hasError) {
      children.add(
        CenterMessage(
          'Couldn’t load Discover',
          body: errorText(res.error!),
          action: Btn('Try again', compact: true, onTap: refresh),
        ),
      );
    } else if (data == null) {
      children.add(_Skeleton(pad: pad, wide: wide));
    } else {
      for (final e in data.errors) {
        children.add(
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 12),
            child: ProblemPanel(failure: e),
          ),
        );
      }
      final limit = ref.watch(maxRatingProvider);
      final everything = [for (final r in data.rows) ...r.items];
      // A row with more pages stays, even if nothing on the first one matches.
      final rows =
          [for (final r in data.rows) (r, filters.apply(r.items, limit))]
              .where(
                (e) =>
                    e.$2.isNotEmpty || e.$1.items.firstOrNull?.seerrId != null,
              )
              .toList();
      if (showFilters) {
        children.add(
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 16),
            child: _FilterPanel(
              filters: filters,
              titles: everything,
              whole: everything.any((t) => t.seerrId != null),
              wide: wide,
              onChanged: (f) => setState(() => filters = f),
            ),
          ),
        );
      }
      final hero = _pickHero([
        for (final (r, items) in rows)
          DiscoverRow(id: r.id, title: r.title, items: items),
      ]);
      if (rows.isEmpty && everything.isNotEmpty) {
        children.add(
          CenterMessage(
            'No titles match',
            body: 'Loosen the filters or the age limit in Services.',
            action: filters.isDefault
                ? null
                : Btn(
                    'Clear filters',
                    compact: true,
                    onTap: () =>
                        setState(() => filters = const DiscoverFilters()),
                  ),
          ),
        );
      } else if (everything.isEmpty) {
        children.add(
          const CenterMessage(
            'Nothing to show right now',
            body: 'Your servers didn’t return any titles. Pull to refresh.',
          ),
        );
      } else {
        if (hero != null) {
          children.add(
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: _Hero(title: hero, wide: wide),
            ),
          );
        }
        // Jellyseerr can search everything it knows, not just the rows below.
        final seerrId = everything
            .map((t) => t.seerrId)
            .whereType<String>()
            .firstOrNull;
        if (filters.isSearch && seerrId != null) {
          for (final kind in const [MediaKind.movie, MediaKind.series]) {
            if (filters.kind != null && filters.kind != kind) continue;
            final query = filters.queryFor(kind);
            children.add(
              _BrowseRow(
                key: ValueKey((seerrId, query)),
                serviceId: seerrId,
                query: query,
                narrow: (found) => filters.apply(found, limit),
                pad: pad,
                wide: wide,
              ),
            );
          }
        }
        for (final (row, _) in rows) {
          final source = row.items.firstOrNull?.seerrId;
          children.add(
            _PosterRow(
              key: ValueKey('row-${row.id}'),
              id: row.id,
              title: row.title,
              items: row.items,
              // Only Jellyseerr's lists have further pages.
              more: source == null
                  ? null
                  : (page) => ref
                        .read(backendProvider)
                        .discoverMore(
                          source,
                          row.id,
                          page,
                          ratings: ref.read(needsRatingsProvider),
                        ),
              narrow: (more) => filters.apply(more, limit),
              pad: pad,
              wide: wide,
            ),
          );
        }
      }
    }

    final list = Refreshable(
      onRefresh: canBrowse ? refresh : null,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: children,
      ),
    );
    return pushed ? Scaffold(body: SafeArea(bottom: false, child: list)) : list;
  }
}

/// The first title the user doesn't have yet, preferring one with a backdrop.
DiscoverTitle? _pickHero(List<DiscoverRow> rows) {
  final all = [for (final r in rows) ...r.items];
  bool fresh(DiscoverTitle t) => t.state == DiscoverState.missing;
  return all.where((t) => fresh(t) && t.backdropUrl != null).firstOrNull ??
      all.where(fresh).firstOrNull ??
      all.firstOrNull;
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.title});
  final DiscoverTitle title;

  @override
  Widget build(BuildContext context) {
    final url = title.backdropUrl ?? title.posterUrl;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [posterColor(title.title), C.surface],
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (url == null)
          fallback
        else
          CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            placeholder: (_, _) => fallback,
            errorWidget: (_, _, _) => fallback,
            fadeInDuration: const Duration(milliseconds: 120),
          ),
        // Keeps the text readable over any image.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.25, 1],
              colors: [Color(0x00101114), Color(0xF2101114)],
            ),
          ),
        ),
      ],
    );
  }
}

class _Hero extends ConsumerStatefulWidget {
  const _Hero({required this.title, required this.wide});
  final DiscoverTitle title;
  final bool wide;
  @override
  ConsumerState<_Hero> createState() => _HeroState();
}

class _HeroState extends ConsumerState<_Hero> {
  bool busy = false;

  Future<void> _send() async {
    final services =
        ref.read(servicesProvider).value ?? const <ServiceConfig>[];
    // With several servers to choose from, the title page has the picker.
    if (_arrTargets(services, widget.title.kind).length > 1) {
      openDiscoverTitle(context, widget.title);
      return;
    }
    setState(() => busy = true);
    await sendForDownload(context, ref, widget.title);
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.title;
    final wide = widget.wide;
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final label = discoverStateLabel(t.state);
    final action = t.state == DiscoverState.missing
        ? _actionLabel(services, t)
        : null;
    final buttons = [
      if (action != null)
        Btn(
          action,
          kind: BtnKind.primary,
          compact: !wide,
          loading: busy,
          onTap: _send,
        ),
      Btn(
        'More info',
        compact: !wide,
        onTap: () => openDiscoverTitle(context, t),
      ),
    ];
    return Semantics(
      container: true,
      label: 'Featured: ${t.title}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 400,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Backdrop(title: t),
              Positioned(
                left: wide ? 32 : 16,
                right: wide ? null : 16,
                bottom: wide ? 32 : 16,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: wide ? 560 : double.infinity,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_meta(t), style: T.sec.copyWith(color: C.text)),
                      const SizedBox(height: 4),
                      Text(
                        t.title,
                        style: wide ? T.title.copyWith(fontSize: 36) : T.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (t.overview != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          t.overview!,
                          style: T.secText,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      if (label != null) ...[
                        const SizedBox(height: 8),
                        _StateLine(label: label),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          for (final (i, b) in buttons.indexed) ...[
                            if (i > 0) const SizedBox(width: 8),
                            wide ? b : Expanded(child: b),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StateLine extends StatelessWidget {
  const _StateLine({required this.label});
  final (String, Color, IconData) label;

  @override
  Widget build(BuildContext context) {
    final (text, color, icon) = label;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(child: StatusText(text, color, size: 14)),
      ],
    );
  }
}

/// Lets mouse users drag rows sideways, as on touch screens.
class _DragAnything extends ScrollBehavior {
  const _DragAnything();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

class _FilterPanel extends StatelessWidget {
  const _FilterPanel({
    required this.filters,
    required this.titles,
    required this.whole,
    required this.wide,
    required this.onChanged,
  });
  final DiscoverFilters filters;
  final List<DiscoverTitle> titles;

  /// Whether filters search a whole catalogue, not only [titles].
  final bool whole;
  final bool wide;
  final ValueChanged<DiscoverFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    List<String> values(Iterable<String?> all, String chosen) =>
        {...all.whereType<String>(), if (chosen.isNotEmpty) chosen}.toList()
          ..sort();
    final genres = values([
      ...titles.expand((t) => t.genres),
      if (whole) ...discoverGenres,
    ], filters.genre);
    final languages = values([
      ...titles.map((t) => t.originalLanguage),
      if (whole) ...discoverLanguages,
    ], filters.language);
    final year = DateTime.now().year;
    Widget box<V>(
      String label,
      V value,
      Map<V, String> items,
      DiscoverFilters Function(V) apply,
    ) => SizedBox(
      width: wide ? 210 : 150,
      child: Select<V>(
        label: label,
        value: value,
        items: items,
        onChanged: (v) => onChanged(apply(v)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            box<String>(
              'Type',
              filters.kind?.name ?? '',
              const {'': 'Movies and TV', 'movie': 'Movies', 'series': 'TV'},
              (v) => filters.copyWith(
                kind: (MediaKind.values.where((k) => k.name == v).firstOrNull,),
              ),
            ),
            if (genres.isNotEmpty)
              box<String>('Genre', filters.genre, {
                '': 'Any genre',
                for (final g in genres) g: g,
              }, (v) => filters.copyWith(genre: v)),
            if (languages.isNotEmpty)
              box<String>('Language', filters.language, {
                '': 'Any language',
                for (final l in languages) l: l,
              }, (v) => filters.copyWith(language: v)),
            box<int>('Minimum score', filters.minRating, const {
              0: 'Any score',
              6: '6 and up',
              7: '7 and up',
              8: '8 and up',
            }, (v) => filters.copyWith(minRating: v)),
            box<int>('Released since', filters.sinceYear, {
              0: 'Any year',
              year: '$year',
              year - 4: '${year - 4}',
              year - 9: '${year - 9}',
              year - 26: '${year - 26}',
            }, (v) => filters.copyWith(sinceYear: v)),
            box<DiscoverSort>('Sort by', filters.sort, {
              for (final s in DiscoverSort.values) s: s.label,
            }, (v) => filters.copyWith(sort: v)),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          child: ToggleRow(
            title: 'Hide what I already have',
            subtitle:
                'Leaves out titles in the library, requested or downloading.',
            value: filters.hideOwned,
            onChanged: (v) => onChanged(filters.copyWith(hideOwned: v)),
          ),
        ),
      ],
    );
  }
}

typedef _Browse = ({String serviceId, DiscoverQuery query, bool ratings});

final _browseProvider = FutureProvider.autoDispose
    .family<List<DiscoverTitle>, _Browse>((ref, b) {
      ref.watch(servicesProvider);
      return ref
          .watch(backendProvider)
          .discoverBrowse(b.serviceId, b.query, 1, ratings: b.ratings);
    });

/// Everything of one kind that matches the filters.
class _BrowseRow extends ConsumerWidget {
  const _BrowseRow({
    super.key,
    required this.serviceId,
    required this.query,
    required this.narrow,
    required this.pad,
    required this.wide,
  });
  final String serviceId;
  final DiscoverQuery query;
  final List<DiscoverTitle> Function(List<DiscoverTitle>) narrow;
  final double pad;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratings = ref.watch(needsRatingsProvider);
    final found = ref.watch(
      _browseProvider((serviceId: serviceId, query: query, ratings: ratings)),
    );
    final movies = query.kind == MediaKind.movie;
    final title = movies ? 'All matching movies' : 'All matching TV shows';
    if (found.hasError) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, 24, pad, 0),
        child: Text(
          'Couldn’t search ${movies ? 'movies' : 'TV shows'}. ${errorText(found.error!)}',
          style: T.sec,
        ),
      );
    }
    final items = found.value;
    if (items == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 24),
        child: _Skeleton(pad: pad, wide: wide, hero: false, rows: 1),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return _PosterRow(
      id: 'browse-${query.kind.name}',
      title: title,
      items: items,
      more: (page) => ref
          .read(backendProvider)
          .discoverBrowse(serviceId, query, page, ratings: ratings),
      narrow: narrow,
      pad: pad,
      wide: wide,
    );
  }
}

class _PosterRow extends ConsumerStatefulWidget {
  const _PosterRow({
    super.key,
    this.more,
    this.narrow,
    required this.id,
    required this.title,
    required this.items,
    required this.pad,
    required this.wide,
    this.first = false,
  });

  /// Loads a further page of this row, if there are any.
  final Future<List<DiscoverTitle>> Function(int page)? more;

  /// Applies the page's filters to titles loaded later.
  final List<DiscoverTitle> Function(List<DiscoverTitle>)? narrow;
  final String id;
  final String title;
  final List<DiscoverTitle> items;
  final double pad;
  final bool wide;

  /// Sits right under a section header, so it needs less space above it.
  final bool first;

  @override
  ConsumerState<_PosterRow> createState() => _PosterRowState();
}

class _PosterRowState extends ConsumerState<_PosterRow> {
  List<DiscoverTitle> extra = const [];
  int page = 1;
  bool loading = false, done = false;

  Future<void> _more() async {
    setState(() => loading = true);
    try {
      final next = await widget.more!(page + 1);
      if (!mounted) return;
      setState(() {
        page++;
        done = next.isEmpty;
        extra = [...extra, ...next];
      });
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id, title = widget.title;
    final pad = widget.pad;
    final wide = widget.wide, first = widget.first;
    // TVmaze titles have no TMDB id, so compare the way the rest of Discover does.
    final all = <DiscoverTitle>[];
    for (final t in [...widget.items, ...extra]) {
      if (!all.any((x) => sameDiscoverTitle(x, t))) all.add(t);
    }
    // Filtered and sorted as one list, so later pages fall into place.
    final items = widget.narrow?.call(all) ?? all;
    final paged = widget.more != null && !done;
    final w = wide ? 144.0 : 112.0;
    final small = pad == 0;
    return Column(
      key: ValueKey('discover-row-$id'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            pad,
            first ? 0 : (small ? 12 : 24),
            pad,
            8,
          ),
          child: Semantics(
            header: true,
            child: Text(title, style: small ? T.label : T.section),
          ),
        ),
        SizedBox(
          height: w * 1.5 + 44,
          child: ScrollConfiguration(
            behavior: const _DragAnything().copyWith(scrollbars: false),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: items.length + (paged ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => i < items.length
                  ? _PosterTile(title: items[i], width: w)
                  : SizedBox(
                      width: w,
                      child: Center(
                        child: Btn(
                          'See more',
                          compact: true,
                          loading: loading,
                          onTap: _more,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PosterTile extends StatelessWidget {
  const _PosterTile({required this.title, required this.width});
  final DiscoverTitle title;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = title;
    final label = discoverStateLabel(t.state);
    return Semantics(
      button: true,
      label: [t.title, if (t.year != null) '${t.year}', ?label?.$1].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Tappable(
          onTap: () => openDiscoverTitle(context, t),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  Poster(url: t.posterUrl, seed: t.title, width: width),
                  if (label != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Tooltip(
                        message: label.$1,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: C.canvas.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Icon(label.$3, size: 16, color: label.$2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                t.title,
                style: T.label.copyWith(fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                [
                  if (t.year != null) '${t.year}',
                  _kindLabel(t.kind),
                ].join(' · '),
                style: T.meta,
                maxLines: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({
    required this.pad,
    required this.wide,
    this.hero = true,
    this.rows = 2,
  });
  final double pad;
  final bool wide;
  final bool hero;
  final int rows;

  @override
  Widget build(BuildContext context) {
    final w = wide ? 144.0 : 112.0;
    Widget box(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(R.poster),
      ),
    );
    return Shimmer(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hero) box(double.infinity, 400),
            for (var r = 0; r < rows; r++) ...[
              if (hero || r > 0) const SizedBox(height: 24),
              box(160, 22),
              const SizedBox(height: 12),
              SizedBox(
                height: w * 1.5,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    maxWidth: double.infinity,
                    child: Row(
                      children: [
                        for (var i = 0; i < 8; i++) ...[
                          box(w, w * 1.5),
                          const SizedBox(width: 12),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Title page
// ---------------------------------------------------------------------------

class DiscoverTitlePage extends ConsumerStatefulWidget {
  const DiscoverTitlePage({super.key, required this.title});
  final DiscoverTitle title;
  @override
  ConsumerState<DiscoverTitlePage> createState() => _DiscoverTitlePageState();
}

class _DiscoverTitlePageState extends ConsumerState<DiscoverTitlePage> {
  DiscoverState? state;
  String? serverId;
  bool busy = false;

  Future<void> _send() async {
    if (busy) return;
    setState(() => busy = true);
    final next = await sendForDownload(
      context,
      ref,
      widget.title,
      serviceId: serverId,
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      if (next != null) state = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.title;
    // After a refresh (an add elsewhere, "already in Radarr"), show the latest status.
    final latest = [
      for (final r
          in ref.watch(discoverProvider).value?.rows ?? const <DiscoverRow>[])
        ...r.items,
    ].where((x) => sameDiscoverTitle(x, t)).firstOrNull;
    final st =
        state ??
        (latest?.state == DiscoverState.missing ? null : latest?.state) ??
        t.state;
    final wide = isWide(context);
    final pad = wide ? 32.0 : 16.0;
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final arrs = _arrTargets(services, t.kind);
    final target =
        arrs.where((s) => s.id == serverId).firstOrNull ?? arrs.firstOrNull;
    final seerr = _seerrFor(services, t);
    final action = _actionLabel(services, t);
    final label = discoverStateLabel(st);
    final about = [
      ?t.certification,
      if (t.genres.isNotEmpty) t.genres.take(3).join(', '),
      ?t.originalLanguage,
    ].join(' · ');

    final Widget actions;
    if (st == DiscoverState.missing) {
      final note = target != null
          ? 'Adds it to ${target.name}, monitored, and starts searching for a release.'
          : seerr != null
          ? 'Sends a request to ${seerr.name}.'
          : 'Connect Sonarr, Radarr or Jellyseerr in Services to download this.';
      final button = Btn(
        action ?? 'Download',
        kind: BtnKind.primary,
        expand: !wide,
        loading: busy,
        onTap: action == null ? null : _send,
      );
      actions = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (arrs.length > 1) ...[
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: wide ? 360 : double.infinity,
              ),
              child: Select<String>(
                label: 'Download to',
                value: target?.id,
                items: {for (final s in arrs) s.id: _serverLabel(s, arrs)},
                onChanged: (id) => setState(() => serverId = id),
              ),
            ),
            const SizedBox(height: 16),
          ],
          button,
          const SizedBox(height: 8),
          Text(note, style: T.meta),
        ],
      );
    } else {
      final (text, color, icon) = label!;
      final detail = switch (st) {
        DiscoverState.available => 'It’s already on your server.',
        DiscoverState.downloading => 'It’s in your download queue.',
        DiscoverState.wanted => 'It’s in Sonarr or Radarr, which will grab it when a release turns up.',
        _ => 'Someone has already asked for it.',
      };
      actions = Panel(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, style: T.row.copyWith(color: color)),
                    Text(detail, style: T.sec),
                  ],
                ),
              ),
              if (t.libraryId != null) ...[
                const SizedBox(width: 12),
                Btn(
                  'Open in library',
                  compact: true,
                  onTap: () => _openInLibrary(context, ref, t),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final body = ListView(
      padding: EdgeInsets.zero,
      children: [
        SizedBox(
          height: wide ? 320 : 240,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Backdrop(title: t),
              Positioned(
                top: 0,
                left: wide ? 24 : 8,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: const BackLink('Back'),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Poster(
                      url: t.posterUrl,
                      seed: t.title,
                      width: wide ? 140 : 96,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title,
                            style: wide
                                ? T.title
                                : T.section.copyWith(fontSize: 24),
                          ),
                          const SizedBox(height: 4),
                          Text(_meta(t), style: T.sec),
                          if (about.isNotEmpty) Text(about, style: T.sec),
                          if (label != null) ...[
                            const SizedBox(height: 6),
                            _StateLine(label: label),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (t.overview != null) ...[
                  const SizedBox(height: 20),
                  Text(t.overview!, style: T.body),
                ],
                const SizedBox(height: 24),
                actions,
              ],
            ),
          ),
        ),
      ],
    );
    return Scaffold(body: body);
  }
}
