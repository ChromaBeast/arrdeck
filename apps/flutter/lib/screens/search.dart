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

ServiceKind _serviceFor(MediaKind k) => switch (k) {
  MediaKind.series => ServiceKind.sonarr,
  MediaKind.movie => ServiceKind.radarr,
  MediaKind.artist => ServiceKind.lidarr,
};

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

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    focus.dispose();
    super.dispose();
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
    final svc = services
        .where((s) => s.kind == _serviceFor(widget.kind))
        .firstOrNull;
    if (svc == null) {
      setState(
        () => error =
            'Add ${_serviceFor(widget.kind).name[0].toUpperCase()}${_serviceFor(widget.kind).name.substring(1)} in Services to search for new ${kindNoun(widget.kind)}s.',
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
      ref.invalidate(libraryProvider(widget.kind));
      toast(context, 'Added ${added.title}');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final svcName =
        _serviceFor(widget.kind).name[0].toUpperCase() +
        _serviceFor(widget.kind).name.substring(1);
    final lib =
        ref.watch(libraryProvider(widget.kind)).value?.items ??
        const <MediaItem>[];
    final mine = term.isEmpty
        ? const <MediaItem>[]
        : lib
              .where((i) => i.title.toLowerCase().contains(term.toLowerCase()))
              .toList();
    final results = (remote ?? const <SearchResult>[])
        .where((r) => !r.alreadyAdded)
        .toList();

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
                hintText: 'Search the library or add something new',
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
                'Add ${kindNoun(widget.kind)}',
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
