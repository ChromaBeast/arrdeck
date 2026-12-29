import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_rating.dart';
import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/filter_panel.dart';
import '../ui/screen_filters.dart';
import '../ui/widgets.dart';
import 'detail.dart';
import 'library.dart';
import 'services.dart';

ServiceKind _serviceFor(MediaKind k) => switch (k) {
  MediaKind.series => ServiceKind.sonarr,
  MediaKind.movie => ServiceKind.radarr,
  MediaKind.artist => ServiceKind.lidarr,
};

/// Media kinds the user can add to, in display order.
const _kindOrder = [MediaKind.series, MediaKind.movie, MediaKind.artist];

String _kindLabel(MediaKind k) => switch (k) {
  MediaKind.series => 'TV',
  MediaKind.movie => 'Movies',
  MediaKind.artist => 'Music',
};

/// "2024 · 7.9/10 · PG-13 · 1 h 52 min · Drama · Released", to judge a title by before adding it.
String searchFacts(SearchResult r) {
  final mins = r.runtimeMins ?? 0;
  final status = switch (r.status) {
    'inCinemas' => 'In cinemas',
    null || '' => null,
    final s => '${s[0].toUpperCase()}${s.substring(1)}',
  };
  return [
    if (r.year != null) '${r.year}',
    if (r.rating != null) '${r.rating!.toStringAsFixed(1)}/10',
    ?r.certification,
    if (mins >= 60 && mins % 60 > 0)
      '${mins ~/ 60} h ${mins % 60} min'
    else if (mins >= 60)
      '${mins ~/ 60} h'
    else if (mins > 0)
      '$mins min',
    if (r.genres.isNotEmpty) r.genres.take(2).join(', '),
    ?status,
  ].join(' · ');
}

/// Opens the search-and-add screen, starting on [kind] when it's configured.
void openAddTitle(BuildContext context, MediaKind kind) =>
    openPage(context, SearchPage(kind: kind));

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, required this.kind});
  final MediaKind kind;
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final ctrl = TextEditingController();
  final focus = FocusNode();
  Timer? _debounce;
  String term = '';
  Map<String, String> picks = const {};
  List<SearchResult>? remote;
  String? error;
  bool loading = false;
  MediaKind? picked;
  String? pickedServiceId;
  int _searchRevision = 0;

  List<ServiceConfig> get _instances =>
      (ref.read(servicesProvider).value ?? const <ServiceConfig>[])
          .where((s) => s.kind == _serviceFor(kind))
          .toList();

  ServiceConfig? get _instance {
    final instances = _instances;
    return instances.where((s) => s.id == pickedServiceId).firstOrNull ??
        instances.firstOrNull;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  List<MediaKind> get _kinds {
    final services = ref.read(servicesProvider).value ?? const [];
    return [
      for (final k in _kindOrder)
        if (services.any((s) => s.kind == _serviceFor(k))) k,
    ];
  }

  MediaKind get kind {
    final ks = _kinds;
    final want = picked ?? widget.kind;
    return ks.contains(want) || ks.isEmpty ? want : ks.first;
  }

  void _pick(MediaKind k) {
    if (k == kind) return;
    setState(() {
      picked = k;
      pickedServiceId = null;
    });
    _scheduleSearch();
  }

  void _changed(String v) {
    setState(() => term = v.trim());
    _scheduleSearch();
  }

  void _scheduleSearch() {
    _debounce?.cancel();
    final revision = ++_searchRevision;
    final instance = _instance;
    final query = term;
    setState(() {
      // Genre and language choices come from the results, so they start over.
      picks = {...picks}
        ..remove('genre')
        ..remove('certification')
        ..remove('language');
      remote = null;
      error = null;
      loading = query.isNotEmpty && instance != null;
    });
    if (query.isEmpty || instance == null) return;
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _run(instance.id, query, revision),
    );
  }

  Future<void> _run(String serviceId, String query, int revision) async {
    try {
      final results = await ref.read(backendProvider).search(serviceId, query);
      if (mounted && revision == _searchRevision) {
        setState(() => remote = results);
      }
    } catch (e) {
      if (mounted && revision == _searchRevision) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted && revision == _searchRevision) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> _add(SearchResult r) async {
    if (r.serviceId != _instance?.id || r.alreadyAdded) return;
    final added = await openOverlay<MediaItem>(
      context,
      (_) => AddSheet(result: r),
    );
    if (added != null && mounted) {
      ref.invalidate(libraryProvider(added.kind));
      toast(context, 'Added ${added.title}');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final instance = _instance;
    final svcName = instance?.name;
    final instances = _instances;
    String serverLabel(ServiceConfig server) {
      if (!instances.any(
        (other) => other.id != server.id && other.name == server.name,
      )) {
        return server.name;
      }
      final uri = Uri.tryParse(server.baseUrl);
      if (uri == null || uri.host.isEmpty)
        return '${server.name} (${server.id})';
      final port = uri.hasPort ? ':${uri.port}' : '';
      return '${server.name} (${uri.host}$port${uri.path})';
    }

    // Every kind, so a film turns up even while adding shows.
    final lib = [
      for (final k in [kind, ..._kinds.where((k) => k != kind)])
        ...?ref.watch(libraryProvider(k)).value?.items,
    ];
    final mine = term.isEmpty
        ? const <MediaItem>[]
        : lib
              .where(
                (i) =>
                    withinRating(i.certification, ref.watch(maxRatingProvider)),
              )
              .where((i) => i.title.toLowerCase().contains(term.toLowerCase()))
              .toList();
    final found = [
      for (final item in remote ?? const <SearchResult>[])
        if (item.serviceId == instance?.id &&
            withinRating(item.certification, ref.watch(maxRatingProvider)))
          item,
    ];
    final results = filterSearch(found, picks);
    final kinds = _kinds;
    final noServices = instances.isEmpty;
    final switcher = kinds.length > 1
        ? Segmented<MediaKind>(
            value: kind,
            onChanged: _pick,
            options: [for (final k in kinds) (k, _kindLabel(k), null)],
          )
        : null;

    final field = Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: C.accent, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18, color: C.secondary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: ctrl,
              focusNode: focus,
              autofocus: true,
              autocorrect: false,
              onChanged: _changed,
              style: T.body,
              decoration: InputDecoration(
                border: InputBorder.none,
                isCollapsed: true,
                hintText: 'Search or add a title',
                hintStyle: T.body.copyWith(color: C.meta),
              ),
            ),
          ),
          if (loading) const BrandLoader(size: 18),
        ],
      ),
    );

    Widget resultRow(SearchResult r) => Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Poster(url: r.posterUrl, seed: r.title, width: 40, height: 58),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.title,
                  style: T.row,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  searchFacts(r),
                  style: T.sec,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (r.overview != null)
                  Text(
                    r.overview!,
                    style: T.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (r.alreadyAdded)
            const StatusText('In library', C.success)
          else
            Btn('Add', compact: true, onTap: () => _add(r)),
        ],
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: PageBody(
          wide: wide,
          children: [
            if (wide) ...[
              Text(
                'Add ${kindNoun(kind)}',
                style: T.title.copyWith(color: C.secondary),
              ),
              const SizedBox(height: 16),
              field,
            ] else
              Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Text(
                      'Cancel',
                      style: T.secText.copyWith(color: C.accent),
                    ),
                  ),
                ],
              ),
            if (wide)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: BackLink('Library'),
                ),
              ),
            if (switcher != null) ...[const SizedBox(height: 12), switcher],
            if (instances.length > 1) ...[
              const SizedBox(height: 12),
              Select<String>(
                label: 'Target server',
                value: _instance?.id,
                items: {
                  for (final server in instances)
                    server.id: serverLabel(server),
                },
                onChanged: (id) {
                  setState(() => pickedServiceId = id);
                  _scheduleSearch();
                },
              ),
            ],
            if (noServices)
              CenterMessage(
                'No services to add to',
                body: 'Connect Sonarr, Radarr or Lidarr to search for shows, movies and music.',
                action: Btn(
                  'Add a service',
                  kind: BtnKind.primary,
                  compact: true,
                  onTap: () => openPage(context, const ServicesPage()),
                ),
              ),
            if (mine.isNotEmpty) ...[
              const SectionHeader('In your library'),
              RowList(
                children: [
                  for (final m in mine)
                    Tappable(
                      onTap: () => openPage(context, DetailPage(item: m)),
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Poster(
                            url: m.posterUrl,
                            seed: m.title,
                            width: 40,
                            height: 58,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.title, style: T.row),
                                Text(
                                  '${m.kind == MediaKind.series
                                      ? 'TV'
                                      : m.kind == MediaKind.movie
                                      ? 'Movie'
                                      : 'Music'}${m.year != null ? ', ${m.year}' : ''}${m.totalCount > 0 && m.kind != MediaKind.movie ? ', ${m.haveCount} of ${m.totalCount} ${m.kind == MediaKind.series ? 'episodes' : 'tracks'}' : ''}',
                                  style: T.sec,
                                ),
                                if (instances.length > 1)
                                  Text(
                                    services
                                            .where((s) => s.id == m.serviceId)
                                            .firstOrNull
                                            ?.name ??
                                        m.serviceId,
                                    style: T.meta,
                                  ),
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
            if (found.isNotEmpty && svcName != null) ...[
              SectionHeader('Add to $svcName'),
              FilterPanel(
                picks: picks,
                onChanged: (v) => setState(() => picks = v),
                choices: [
                  const FilterChoice('added', 'Already added', {
                    '': 'Show',
                    'hide': 'Hide',
                  }),
                  FilterChoice(
                    'genre',
                    'Genre',
                    anyOption('Any genre', found.expand((r) => r.genres)),
                  ),
                  FilterChoice(
                    'language',
                    'Language',
                    anyOption(
                      'Any language',
                      found.map((r) => r.originalLanguage),
                    ),
                  ),
                  FilterChoice(
                    'certification',
                    'Age rating',
                    anyOption('Any rating', found.map((r) => r.certification)),
                  ),
                  FilterChoice('since', 'Released since', sinceYears()),
                  const FilterChoice('sort', 'Sort by', {
                    '': 'Relevance',
                    'year': 'Year',
                    'rating': 'Rating',
                    'title': 'Title',
                  }),
                ],
              ),
              const SizedBox(height: 8),
              if (results.isEmpty)
                const CenterMessage('No titles match these filters'),
              RowList(children: [for (final r in results) resultRow(r)]),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Text(error!, style: T.sec.copyWith(color: C.error)),
              ),
            if (term.isNotEmpty &&
                !loading &&
                error == null &&
                mine.isEmpty &&
                found.isEmpty &&
                remote != null)
              CenterMessage(
                'No matches for “$term”',
                body: 'Check the spelling or try a shorter name.',
              ),
          ],
        ),
      ),
    );
  }
}

class AddSheet extends ConsumerStatefulWidget {
  const AddSheet({super.key, required this.result});
  final SearchResult result;
  @override
  ConsumerState<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends ConsumerState<AddSheet> {
  AddContext? ctx;
  String? error;
  int? quality, metadata;
  String? folder;
  bool monitored = true, searchNow = true, busy = false;
  String monitor = 'all';
  String minimumAvailability = 'released';

  @override
  void initState() {
    super.initState();
    _loadAddContext();
  }

  String get _preferencesKey => 'add.${widget.result.serviceId}';

  Future<void> _loadAddContext() async {
    final demo = ref.read(demoProvider);
    try {
      final options = await ref
          .read(backendProvider)
          .addContext(widget.result.serviceId);
      String? savedFolder;
      int? savedQuality;
      int? savedMetadata;
      try {
        if (!demo) {
          final settings = await SharedPreferences.getInstance();
          savedFolder = settings.getString('$_preferencesKey.folder');
          savedQuality = settings.getInt('$_preferencesKey.quality');
          savedMetadata = settings.getInt('$_preferencesKey.metadata');
        }
      } catch (_) {
        // Current server choices are available without local preferences.
      }
      if (!mounted) return;
      setState(() {
        ctx = options;
        quality =
            options.qualityProfiles
                .where((p) => p.id == savedQuality)
                .firstOrNull
                ?.id ??
            options.qualityProfiles.firstOrNull?.id;
        metadata =
            options.metadataProfiles
                .where((p) => p.id == savedMetadata)
                .firstOrNull
                ?.id ??
            options.metadataProfiles.firstOrNull?.id;
        folder =
            options.rootFolders
                .where((f) => f.path == savedFolder)
                .firstOrNull
                ?.path ??
            options.rootFolders.firstOrNull?.path;
      });
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Couldn’t load this server’s profiles and folders.',
        );
    }
  }

  Future<void> _remember(AddRequest request) async {
    try {
      final settings = await SharedPreferences.getInstance();
      await settings.setString(
        '$_preferencesKey.folder',
        request.rootFolderPath,
      );
      await settings.setInt(
        '$_preferencesKey.quality',
        request.qualityProfileId,
      );
      if (request.metadataProfileId case final id?) {
        await settings.setInt('$_preferencesKey.metadata', id);
      }
    } catch (_) {
      // A preference write must not turn a successful add into a failed one.
    }
  }

  Future<void> _submit() async {
    if (busy ||
        quality == null ||
        folder == null ||
        widget.result.alreadyAdded) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final demo = ref.read(demoProvider);
    try {
      final request = AddRequest(
        qualityProfileId: quality!,
        metadataProfileId: metadata,
        rootFolderPath: folder!,
        monitored: monitored,
        searchNow: searchNow,
        monitor: widget.result.kind == MediaKind.series ? monitor : null,
        minimumAvailability: widget.result.kind == MediaKind.movie
            ? minimumAvailability
            : null,
      );
      final m = await ref.read(backendProvider).add(widget.result, request);
      if (!demo) unawaited(_remember(request));
      if (mounted) Navigator.pop(context, m);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final serverName =
        (ref.watch(servicesProvider).value ?? const <ServiceConfig>[])
            .where((s) => s.id == r.serviceId)
            .firstOrNull
            ?.name ??
        r.serviceId;
    final c = ctx;
    final noun = kindNoun(r.kind);
    String free(RootFolder f) => f.freeSpace == null
        ? f.path
        : '${f.path}  (${fmtSize(f.freeSpace!.toInt())} free)';
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Poster(url: r.posterUrl, seed: r.title, width: 48, height: 70),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        style: T.section,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(searchFacts(r), style: T.sec),
                      if (r.overview != null)
                        Text(
                          r.overview!,
                          style: T.meta,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Add to $serverName', style: T.row),
            const SizedBox(height: 12),
            if (c == null && error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: BrandLoader()),
              ),
            if (c != null) ...[
              Select<int>(
                label: 'Quality profile',
                value: quality,
                items: {for (final p in c.qualityProfiles) p.id: p.name},
                onChanged: (v) => setState(() => quality = v),
              ),
              if (c.metadataProfiles.isNotEmpty) ...[
                const SizedBox(height: 16),
                Select<int>(
                  label: 'Metadata profile',
                  value: metadata,
                  items: {for (final p in c.metadataProfiles) p.id: p.name},
                  onChanged: (v) => setState(() => metadata = v),
                ),
              ],
              const SizedBox(height: 16),
              Select<String>(
                label: 'Folder',
                value: folder,
                items: {for (final f in c.rootFolders) f.path: free(f)},
                onChanged: (v) => setState(() => folder = v),
              ),
              const SizedBox(height: 16),
              if (r.kind == MediaKind.series)
                Select<String>(
                  label: 'Monitor',
                  value: monitored ? monitor : 'none',
                  items: const {
                    'all': 'All episodes',
                    'missing': 'Missing episodes',
                    'future': 'Future episodes',
                    'latestSeason': 'Latest season',
                    'firstSeason': 'First season',
                    'pilot': 'Pilot only',
                    'none': 'Nothing',
                  },
                  onChanged: (v) => setState(() {
                    monitored = v != 'none';
                    if (monitored) monitor = v;
                  }),
                )
              else
                Select<bool>(
                  label: 'Monitor',
                  value: monitored,
                  items: {
                    true: r.kind == MediaKind.artist ? 'All albums' : 'Movie',
                    false: 'Nothing',
                  },
                  onChanged: (v) => setState(() => monitored = v),
                ),
              if (r.kind == MediaKind.movie) ...[
                const SizedBox(height: 16),
                Select<String>(
                  label: 'Minimum availability',
                  value: minimumAvailability,
                  items: const {
                    'released': 'Released',
                    'inCinemas': 'In cinemas',
                    'announced': 'Announced',
                  },
                  onChanged: (v) => setState(() => minimumAvailability = v),
                ),
              ],
              const SizedBox(height: 16),
              Panel(
                child: ToggleRow(
                  title: 'Search now',
                  subtitle:
                      'Look for ${r.kind == MediaKind.series
                          ? 'the monitored episodes'
                          : r.kind == MediaKind.artist
                          ? 'all albums'
                          : 'the movie'} right after adding',
                  value: searchNow,
                  onChanged: (v) => setState(() => searchNow = v),
                ),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!, style: T.sec.copyWith(color: C.error)),
              ),
            const SizedBox(height: 20),
            if (isWide(context))
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Btn(
                    'Cancel',
                    kind: BtnKind.text,
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 8),
                  Btn(
                    'Add $noun',
                    kind: BtnKind.primary,
                    loading: busy,
                    onTap: c == null || quality == null || folder == null
                        ? null
                        : _submit,
                  ),
                ],
              )
            else
              Btn(
                'Add $noun',
                kind: BtnKind.primary,
                expand: true,
                loading: busy,
                onTap: c == null || quality == null || folder == null
                    ? null
                    : _submit,
              ),
          ],
        ),
      ),
    );
  }
}
