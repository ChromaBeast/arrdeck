import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api/models.dart';
import '../data/content_rating.dart';
import '../data/providers.dart';
import '../theme.dart';
import '../ui/library_filters.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/screen_filters.dart';
import '../ui/widgets.dart';
import 'detail.dart';
import 'search.dart';
import 'wanted.dart';

class KindNotifier extends Notifier<MediaKind> {
  @override
  MediaKind build() => MediaKind.series;
  void set(MediaKind k) => state = k;
}

final libKindProvider = NotifierProvider<KindNotifier, MediaKind>(
  KindNotifier.new,
);

class LibraryServiceFilter extends Notifier<String> {
  @override
  String build() => '';
  void set(String id) => state = id;
}

final libraryServiceProvider = NotifierProvider<LibraryServiceFilter, String>(
  LibraryServiceFilter.new,
);

String kindNoun(MediaKind k) => switch (k) {
  MediaKind.series => 'series',
  MediaKind.movie => 'movie',
  MediaKind.artist => 'artist',
};

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});
  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  LibSort sort = LibSort.title;
  bool compactTiles = false;
  bool _editedView = false;
  LibStatus _availability = LibStatus.all;
  bool _reversed = false;
  LibTags _tags = const LibTags();
  LibWatch _watch = LibWatch.any;
  final _search = TextEditingController();
  String? _selectedId;

  /// Sort, artwork and filter controls stay folded away until asked for.
  bool _showOptions = false;

  @override
  void initState() {
    super.initState();
    _loadView();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadView() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted || _editedView) return;
      final savedSort = preferences.getString('library.sort');
      final savedAvailability = preferences.getString('library.availability');
      setState(() {
        sort =
            LibSort.values
                .where((value) => value.name == savedSort)
                .firstOrNull ??
            LibSort.title;
        compactTiles = preferences.getBool('library.compactTiles') ?? false;
        _reversed = preferences.getBool('library.reversed') ?? false;
        _availability =
            LibStatus.values
                .where((value) => value.name == savedAvailability)
                .firstOrNull ??
            LibStatus.all;
      });
    } catch (_) {
      // Defaults stay available while preferences are unavailable.
    }
  }

  Future<void> _setView({
    LibSort? sortBy,
    bool? compact,
    LibStatus? availability,
    bool? reversed,
  }) async {
    _editedView = true;
    setState(() {
      sort = sortBy ?? sort;
      compactTiles = compact ?? compactTiles;
      _availability = availability ?? _availability;
      _reversed = reversed ?? _reversed;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      if (sortBy != null)
        await preferences.setString('library.sort', sortBy.name);
      if (compact != null)
        await preferences.setBool('library.compactTiles', compact);
      if (reversed != null) {
        await preferences.setBool('library.reversed', reversed);
      }
      if (availability != null) {
        await preferences.setString('library.availability', availability.name);
      }
    } catch (_) {
      if (mounted)
        toast(context, 'Couldn’t save the library view on this device.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final split = MediaQuery.sizeOf(context).width >= 1480;
    final kind = ref.watch(libKindProvider);
    final tv = ref.watch(libraryProvider(MediaKind.series)).value?.items.length;
    final mv = ref.watch(libraryProvider(MediaKind.movie)).value?.items.length;
    final mu = ref.watch(libraryProvider(MediaKind.artist)).value?.items.length;
    final lib = ref.watch(libraryProvider(kind));
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final serviceFilter = ref.watch(libraryServiceProvider);
    final instances = services
        .where((service) => service.kind == _svc(kind))
        .toList();
    final selected = instances.any((service) => service.id == serviceFilter)
        ? serviceFilter
        : '';
    // The Downloading filter follows the queue closely; tile labels can lag a bit.
    final downloads = _availability == LibStatus.downloading
        ? ref.watch(queueProvider)
        : null;
    final queue =
        (downloads ?? ref.watch(tileQueueProvider))?.value?.items ??
        const <QueueItem>[];
    // Until the queue is in, an empty list wouldn't mean "nothing downloading".
    final queuePending = downloads != null && !downloads.hasValue;

    final library = lib.value?.items ?? const <MediaItem>[];
    List<String> values(Iterable<String?> all) =>
        all.whereType<String>().toSet().toList()..sort();
    final genres = values(library.expand((i) => i.genres));
    final certifications = values(library.map((i) => i.certification));
    final languages = values(library.map((i) => i.originalLanguage));
    final profiles = values(library.map((i) => i.qualityProfile));
    final folders = values(library.map((i) => i.rootFolder));
    final labels = values(library.expand((i) => i.tags));
    final runs = kind == MediaKind.movie
        ? const <String>[]
        : [
            for (final r in const ['continuing', 'ended'])
              if (library.any((i) => i.status.toLowerCase() == r)) r,
          ];
    // A choice made under another tab or server may not exist here.
    String here(List<String> all, String v) => all.contains(v) ? v : '';
    final tags = LibTags(
      genre: here(genres, _tags.genre),
      certification: here(certifications, _tags.certification),
      language: here(languages, _tags.language),
      profile: here(profiles, _tags.profile),
      folder: here(folders, _tags.folder),
      tag: here(labels, _tags.tag),
      run: here(runs, _tags.run),
      since: _tags.since,
    );

    // Like the queue, Jellyfin is only asked while its filter is on.
    final canWatch =
        kind != MediaKind.artist &&
        ref.watch(hasKindProvider(ServiceKind.jellyfin));
    final watch = canWatch ? _watch : LibWatch.any;
    final jellyfinSource = jellyfinLibraryProvider(kind == MediaKind.series);
    final jellyfin = watch == LibWatch.any ? null : ref.watch(jellyfinSource);
    final jellyfinPending = jellyfin != null && !jellyfin.hasValue;
    final index = JellyfinIndex(
      jellyfin?.value?.items ?? const <JellyfinItem>[],
    );
    final pending = queuePending || jellyfinPending;

    final limit = ref.watch(maxRatingProvider);
    final items = [
      for (final item in library)
        if ((selected.isEmpty || item.serviceId == selected) &&
            matchesStatus(item, _availability, queue) &&
            matchesSearch(item, _search.text) &&
            tags.matches(item) &&
            !jellyfinPending &&
            index.matches(item, watch) &&
            withinRating(item.certification, limit))
          item,
    ];
    sortLibrary(items, sort, reversed: _reversed);
    final filtered =
        _availability != LibStatus.all ||
        selected.isNotEmpty ||
        !tags.isEmpty ||
        watch != LibWatch.any;
    // Also when the age limit alone is hiding everything.
    final narrowed =
        filtered ||
        _search.text.trim().isNotEmpty ||
        (items.isEmpty && library.isNotEmpty);
    void clearFilters() {
      _search.clear();
      _tags = const LibTags();
      _watch = LibWatch.any;
      ref.read(libraryServiceProvider.notifier).set('');
      _setView(availability: LibStatus.all);
    }

    final optionsButton = Tooltip(
      message: _showOptions ? 'Hide view options' : 'Sort and filter',
      child: Semantics(
        button: true,
        toggled: _showOptions,
        label: 'Sort and filter',
        excludeSemantics: true,
        child: GestureDetector(
          key: const Key('library-options'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _showOptions = !_showOptions),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Badge(
              isLabelVisible: filtered && !_showOptions,
              smallSize: 8,
              backgroundColor: C.accent,
              child: Icon(
                Icons.filter_list,
                size: 22,
                color: _showOptions || filtered ? C.accent : C.secondary,
              ),
            ),
          ),
        ),
      ),
    );

    final seg = Segmented<MediaKind>(
      value: kind,
      onChanged: ref.read(libKindProvider.notifier).set,
      options: [
        (MediaKind.series, 'TV', tv),
        (MediaKind.movie, 'Movies', mv),
        (MediaKind.artist, 'Music', mu),
      ],
    );
    Future<void> refresh() async {
      ref.invalidate(libraryProvider(kind));
      ref.invalidate(jellyfinSource);
      await ref.read(libraryProvider(kind).future);
    }

    final page = Refreshable(
      onRefresh: refresh,
      child: CustomScrollView(
        key: PageStorageKey(('library', kind)),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: wide
                ? const EdgeInsets.fromLTRB(32, 28, 32, 0)
                : const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverList.list(
              children: [
                PageTitle(
                  'Library',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Btn(
                        'Wanted',
                        compact: true,
                        onTap: () => openPage(context, const WantedPage()),
                      ),
                      const SizedBox(width: 4),
                      optionsButton,
                      if (wide) RefreshIcon(onTap: refresh),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (wide) SizedBox(width: 360, child: seg) else seg,
                const SizedBox(height: 16),
                SizedBox(
                  width: wide ? 360 : double.infinity,
                  child: SearchField(
                    controller: _search,
                    hint: 'Filter by title',
                    autofocus: false,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 12),
                if (narrowed && lib.hasValue) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${pluralize(items.length, 'title')} shown',
                          style: T.meta,
                        ),
                      ),
                      Btn(
                        'Clear filters',
                        compact: true,
                        kind: BtnKind.text,
                        onTap: clearFilters,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (_showOptions) ...[
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: wide ? 210 : 150,
                        child: Select<LibSort>(
                          label: 'Sort by',
                          value: sort,
                          items: {for (final s in LibSort.values) s: s.label},
                          onChanged: (sortBy) => _setView(sortBy: sortBy),
                        ),
                      ),
                      SizedBox(
                        width: wide ? 210 : 150,
                        child: Select<bool>(
                          label: 'Order',
                          value: _reversed,
                          items: const {false: 'Default', true: 'Reversed'},
                          onChanged: (v) => _setView(reversed: v),
                        ),
                      ),
                      SizedBox(
                        width: wide ? 210 : 150,
                        child: Select<bool>(
                          label: 'Artwork size',
                          value: compactTiles,
                          items: const {false: 'Comfortable', true: 'Compact'},
                          onChanged: (compact) => _setView(compact: compact),
                        ),
                      ),
                      SizedBox(
                        width: wide ? 210 : 150,
                        child: Select<LibStatus>(
                          label: 'Availability',
                          value: _availability,
                          items: {for (final s in LibStatus.values) s: s.label},
                          onChanged: (availability) =>
                              _setView(availability: availability),
                        ),
                      ),
                      if (canWatch)
                        SizedBox(
                          width: wide ? 210 : 150,
                          child: Select<LibWatch>(
                            label: 'Jellyfin',
                            value: watch,
                            items: {
                              for (final w in LibWatch.values) w: w.label,
                            },
                            onChanged: (v) => setState(() => _watch = v),
                          ),
                        ),
                      SizedBox(
                        width: wide ? 210 : 150,
                        child: Select<String>(
                          label: 'Since',
                          value: tags.since,
                          items: sinceYears(),
                          onChanged: (v) =>
                              setState(() => _tags = _tags.copyWith(since: v)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final (label, any, choices, value, apply) in [
                        (
                          'Genre',
                          'Any genre',
                          genres,
                          tags.genre,
                          (String v) => _tags.copyWith(genre: v),
                        ),
                        (
                          'Age rating',
                          'Any rating',
                          certifications,
                          tags.certification,
                          (String v) => _tags.copyWith(certification: v),
                        ),
                        (
                          'Language',
                          'Any language',
                          languages,
                          tags.language,
                          (String v) => _tags.copyWith(language: v),
                        ),
                        (
                          'Status',
                          'Any status',
                          runs,
                          tags.run,
                          (String v) => _tags.copyWith(run: v),
                        ),
                        (
                          'Quality profile',
                          'Any profile',
                          profiles,
                          tags.profile,
                          (String v) => _tags.copyWith(profile: v),
                        ),
                        (
                          'Folder',
                          'Any folder',
                          folders,
                          tags.folder,
                          (String v) => _tags.copyWith(folder: v),
                        ),
                        (
                          'Tag',
                          'Any tag',
                          labels,
                          tags.tag,
                          (String v) => _tags.copyWith(tag: v),
                        ),
                      ])
                        if (choices.isNotEmpty)
                          SizedBox(
                            width: wide ? 210 : 150,
                            child: Select<String>(
                              label: label,
                              value: value,
                              items: {
                                '': any,
                                for (final c in choices)
                                  c: label == 'Status'
                                      ? '${c[0].toUpperCase()}${c.substring(1)}'
                                      : c,
                              },
                              onChanged: (v) =>
                                  setState(() => _tags = apply(v)),
                            ),
                          ),
                    ],
                  ),
                  if (instances.length > 1)
                    SizedBox(
                      width: wide ? 320 : double.infinity,
                      child: Select<String>(
                        label: 'Filter by service',
                        value: selected,
                        items: {
                          '': 'All servers',
                          for (final s in instances) s.id: s.name,
                        },
                        onChanged: ref
                            .read(libraryServiceProvider.notifier)
                            .set,
                      ),
                    ),
                  const SizedBox(height: 12),
                ],
                if (lib.hasError)
                  CenterMessage(
                    'Couldn’t load the library',
                    body: errorText(lib.error!),
                    action: Btn('Try again', compact: true, onTap: refresh),
                  ),
                if (queuePending && downloads.hasError)
                  CenterMessage(
                    'Couldn’t load the queue',
                    body: errorText(downloads.error!),
                    action: Btn(
                      'Try again',
                      compact: true,
                      onTap: () => ref.invalidate(queueProvider),
                    ),
                  ),
                if (jellyfinPending && jellyfin.hasError)
                  CenterMessage(
                    'Couldn’t load Jellyfin',
                    body: errorText(jellyfin.error!),
                    action: Btn(
                      'Try again',
                      compact: true,
                      onTap: () => ref.invalidate(jellyfinSource),
                    ),
                  ),
                if ((lib.isLoading && items.isEmpty) ||
                    (queuePending && !downloads.hasError) ||
                    (jellyfinPending && !jellyfin.hasError))
                  const SkeletonGrid(),
                if (!pending &&
                    lib.hasValue &&
                    items.isEmpty &&
                    (lib.value?.errors.isEmpty ?? true))
                  CenterMessage(
                    services.any((s) => s.kind == _svc(kind))
                        ? 'Nothing here yet'
                        : 'No ${_svcName(kind)} connected',
                    body: services.any((s) => s.kind == _svc(kind))
                        ? !narrowed
                              ? 'Find your first ${kindNoun(kind)} with Search.'
                              : 'No titles match the current filters or age limit.'
                        : 'Add ${_svcName(kind)} in Services to see your ${kind == MediaKind.artist
                              ? 'music'
                              : kind == MediaKind.movie
                              ? 'movies'
                              : 'shows'} here.',
                    action:
                        services.any((s) => s.kind == _svc(kind)) && !narrowed
                        ? Btn(
                            'Search and add',
                            kind: BtnKind.primary,
                            compact: true,
                            onTap: () => openAddTitle(context, kind),
                          )
                        : null,
                  ),
                for (final f
                    in downloads?.value?.errors ?? const <ServiceFailure>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ProblemPanel(
                      failure: f,
                      onFix: () => ref.invalidate(queueProvider),
                    ),
                  ),
                for (final f
                    in jellyfin?.value?.errors ?? const <ServiceFailure>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ProblemPanel(
                      failure: f,
                      onFix: () => ref.invalidate(jellyfinSource),
                    ),
                  ),
                for (final f in lib.value?.errors ?? const <ServiceFailure>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ProblemPanel(failure: f, onFix: refresh),
                  ),
              ],
            ),
          ),
          SliverPadding(
            padding: wide
                ? const EdgeInsets.fromLTRB(32, 0, 32, 32)
                : const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverLayoutBuilder(
              builder: (context, c) {
                final maxExtent = compactTiles
                    ? 104.0
                    : wide
                    ? 168.0
                    : 128.0;
                final cols = (c.crossAxisExtent / (maxExtent + 12))
                    .ceil()
                    .clamp(1, 12);
                final tileW = (c.crossAxisExtent - 12 * (cols - 1)) / cols;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 12,
                    mainAxisExtent:
                        tileW * 1.5 +
                        8 +
                        MediaQuery.textScalerOf(context).scale(20),
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final item = items[i];
                    return _Tile(
                      item,
                      state: libraryState(item, queue),
                      key: ValueKey(item.id),
                      selected: split && item.id == _selectedId,
                      onTap: split
                          ? () => setState(() => _selectedId = item.id)
                          : () => openPage(context, DetailPage(item: item)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
    final selectedItem = items
        .where((item) => item.id == _selectedId)
        .firstOrNull;
    return Row(
      children: [
        Expanded(child: page),
        if (split) ...[
          const VerticalDivider(width: 1, thickness: 1, color: C.line),
          SizedBox(
            width: 420,
            child: selectedItem == null
                ? const CenterMessage(
                    'Select a title',
                    body: 'See details and available actions.',
                  )
                : DetailPage(
                    key: ValueKey(selectedItem.id),
                    item: selectedItem,
                    onClose: () => setState(() => _selectedId = null),
                  ),
          ),
        ],
      ],
    );
  }
}

ServiceKind _svc(MediaKind k) => switch (k) {
  MediaKind.series => ServiceKind.sonarr,
  MediaKind.movie => ServiceKind.radarr,
  MediaKind.artist => ServiceKind.lidarr,
};
String _svcName(MediaKind k) => switch (k) {
  MediaKind.series => 'Sonarr',
  MediaKind.movie => 'Radarr',
  MediaKind.artist => 'Lidarr',
};

class _Tile extends StatelessWidget {
  const _Tile(
    this.item, {
    super.key,
    required this.state,
    required this.onTap,
    required this.selected,
  });
  final MediaItem item;
  final LibState state;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final movie = item.kind == MediaKind.movie;
    final count = '${item.haveCount}/${item.totalCount}';
    final status = switch (state) {
      LibState.complete => (movie ? 'On disk' : 'Complete', C.success),
      LibState.downloading => ('Downloading', C.accent),
      LibState.partial => (count, item.monitored ? C.warning : C.meta),
      LibState.missing => (movie ? 'Missing' : count, C.warning),
      LibState.unreleased => (movie ? 'Unreleased' : 'Not aired', C.meta),
      LibState.unmonitored => ('Not monitored', C.meta),
    };
    return Semantics(
      button: true,
      selected: selected,
      child: Tappable(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, c) => Stack(
                  children: [
                    Poster(
                      url: item.posterUrl,
                      seed: item.title,
                      width: c.maxWidth,
                      height: c.maxHeight,
                      radius: R.poster,
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      right: 8,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: StatusPill(status.$1, status.$2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              style: T.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
