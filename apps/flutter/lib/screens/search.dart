import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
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

/// Opens the search-and-add screen, starting on [kind] when it's configured.
void openAddTitle(BuildContext context, MediaKind kind) =>
    openPage(context, SearchPage(kind: kind));

/// The "+" entry point: a square icon button for top bars.
class AddTitleButton extends ConsumerWidget {
  const AddTitleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Tooltip(
    message: 'Add a title',
    child: Semantics(
      button: true,
      label: 'Add a title',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openAddTitle(context, ref.read(libKindProvider)),
        child: const Padding(
          key: Key('add-title'),
          padding: EdgeInsets.all(8),
          child: Icon(Icons.add, size: 24, color: C.accent),
        ),
      ),
    ),
  );
}

/// The phone floating "+" button.
class AddTitleFab extends ConsumerWidget {
  const AddTitleFab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => FloatingActionButton(
    key: const Key('add-title'),
    tooltip: 'Add a title',
    backgroundColor: C.accent,
    foregroundColor: C.onAccent,
    elevation: 0,
    focusElevation: 0,
    hoverElevation: 0,
    highlightElevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    onPressed: () => openAddTitle(context, ref.read(libKindProvider)),
    child: const Icon(Icons.add, size: 28),
  );
}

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
  List<SearchResult>? remote;
  String? error;
  bool loading = false;
  MediaKind? picked;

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
      remote = null;
      error = null;
    });
    if (term.isNotEmpty) _run();
  }

  void _changed(String v) {
    setState(() => term = v.trim());
    _debounce?.cancel();
    if (term.isEmpty) {
      setState(() => remote = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), _run);
  }

  Future<void> _run() async {
    final services = ref.read(servicesProvider).value ?? const [];
    final svc = services.where((s) => s.kind == _serviceFor(kind)).firstOrNull;
    if (svc == null) {
      setState(
        () => error =
            'Add ${_serviceFor(kind).name[0].toUpperCase()}${_serviceFor(kind).name.substring(1)} in Services to search for new ${kindNoun(kind)}s.',
      );
      return;
    }
    final asked = term;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await ref.read(backendProvider).search(svc.id, asked);
      if (mounted && asked == term) setState(() => remote = r);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _add(SearchResult r) async {
    final added = await openOverlay<MediaItem>(
      context,
      (_) => AddSheet(result: r),
    );
    if (added != null && mounted) {
      ref.invalidate(libraryProvider(kind));
      toast(context, 'Added ${added.title}');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final svcName =
        _serviceFor(kind).name[0].toUpperCase() +
        _serviceFor(kind).name.substring(1);
    final lib =
        ref.watch(libraryProvider(kind)).value?.items ?? const <MediaItem>[];
    final mine = term.isEmpty
        ? const <MediaItem>[]
        : lib
              .where((i) => i.title.toLowerCase().contains(term.toLowerCase()))
              .toList();
    final results = remote ?? const <SearchResult>[];
    final kinds = _kinds;
    final noServices = (ref.watch(servicesProvider).value ?? const []).every(
      (s) => !_kindOrder.any((k) => _serviceFor(k) == s.kind),
    );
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
          if (loading)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: C.secondary,
              ),
            ),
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
                  [
                    if (r.year != null) '${r.year}',
                    if (r.overview != null) r.overview!,
                  ].join(', '),
                  style: T.sec,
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
            if (results.isNotEmpty) ...[
              SectionHeader('Add to $svcName'),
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
                results.isEmpty &&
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

  @override
  void initState() {
    super.initState();
    ref
        .read(backendProvider)
        .addContext(widget.result.serviceId)
        .then((c) {
          if (!mounted) return;
          setState(() {
            ctx = c;
            quality = c.qualityProfiles.firstOrNull?.id;
            metadata = c.metadataProfiles.firstOrNull?.id;
            folder = c.rootFolders.firstOrNull?.path;
          });
        })
        .catchError((Object e) {
          if (mounted) setState(() => error = errorText(e));
        });
  }

  Future<void> _submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final m = await ref
          .read(backendProvider)
          .add(
            widget.result,
            AddRequest(
              qualityProfileId: quality!,
              metadataProfileId: metadata,
              rootFolderPath: folder!,
              monitored: monitored,
              searchNow: searchNow,
            ),
          );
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
                      Text(
                        [
                          if (r.year != null) '${r.year}',
                          if (r.overview != null) r.overview!,
                        ].join(', '),
                        style: T.sec,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (c == null && error == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: C.secondary,
                  ),
                ),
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
              Select<bool>(
                label: 'Monitor',
                value: monitored,
                items: {
                  true: r.kind == MediaKind.series
                      ? 'All episodes'
                      : r.kind == MediaKind.artist
                      ? 'All albums'
                      : 'Movie',
                  false: 'Nothing',
                },
                onChanged: (v) => setState(() => monitored = v),
              ),
              const SizedBox(height: 16),
              Panel(
                child: ToggleRow(
                  title: 'Search now',
                  subtitle:
                      'Look for ${r.kind == MediaKind.series
                          ? 'all episodes'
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
