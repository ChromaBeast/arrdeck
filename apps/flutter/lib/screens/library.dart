import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../src/rust/api/models.dart';
import '../data/providers.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/widgets.dart';
import 'detail.dart';
import 'search.dart';

class KindNotifier extends Notifier<MediaKind> {
  @override
  MediaKind build() => MediaKind.series;
  void set(MediaKind k) => state = k;
}

final libKindProvider = NotifierProvider<KindNotifier, MediaKind>(
  KindNotifier.new,
);

enum LibSort { title, added, completion }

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

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final kind = ref.watch(libKindProvider);
    final tv = ref.watch(libraryProvider(MediaKind.series)).value?.items.length;
    final mv = ref.watch(libraryProvider(MediaKind.movie)).value?.items.length;
    final mu = ref.watch(libraryProvider(MediaKind.artist)).value?.items.length;
    final lib = ref.watch(libraryProvider(kind));
    final services =
        ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
    final items = [...?lib.value?.items];
    switch (sort) {
      case LibSort.title:
        break;
      case LibSort.added:
        items.sort((a, b) => (b.addedAt ?? 0).compareTo(a.addedAt ?? 0));
      case LibSort.completion:
        items.sort((a, b) => a.completion.compareTo(b.completion));
    }
    void search() => openPage(context, SearchPage(kind: kind));

    final searchBox = GestureDetector(
      onTap: search,
      child: Container(
        height: 44,
        width: wide ? 320 : double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: C.line),
        ),
        child: Row(
          children: [
            const Icon(Icons.search, size: 18, color: C.meta),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Search the library or add something new',
                style: T.sec.copyWith(color: C.meta),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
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
    final sortLabel = switch (sort) {
      LibSort.title => 'Sorted by title',
      LibSort.added => 'Sorted by date added',
      LibSort.completion => 'Sorted by completion',
    };
    final sortLink = GestureDetector(
      onTap: () => setState(() => sort = LibSort.values[(sort.index + 1) % 3]),
      child: Text('Sort', style: T.sec.copyWith(color: C.accent)),
    );

    Future<void> refresh() async {
      ref.invalidate(libraryProvider(kind));
      await ref.read(libraryProvider(kind).future);
    }

    return Refreshable(
      onRefresh: refresh,
      child: CustomScrollView(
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
                  trailing: wide
                      ? Row(
                          children: [
                            const AddTitleButton(),
                            RefreshIcon(onTap: refresh),
                            const SizedBox(width: 8),
                            searchBox,
                          ],
                        )
                      : null,
                ),
                const SizedBox(height: 16),
                if (!wide) ...[searchBox, const SizedBox(height: 16)],
                if (wide)
                  Row(
                    children: [
                      SizedBox(width: 360, child: seg),
                      const Spacer(),
                      Text(sortLabel, style: T.sec),
                      const SizedBox(width: 16),
                      Btn(
                        'Add ${kindNoun(kind)}',
                        kind: BtnKind.primary,
                        compact: true,
                        onTap: search,
                      ),
                    ],
                  )
                else
                  seg,
                const SizedBox(height: 16),
                if (!wide)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(sortLabel, style: T.meta),
                      sortLink,
                    ],
                  ),
                const SizedBox(height: 12),
                if (lib.hasError)
                  CenterMessage(
                    'Couldn’t load the library',
                    body: errorText(lib.error!),
                    action: Btn('Try again', compact: true, onTap: refresh),
                  ),
                if (lib.isLoading && items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: C.secondary,
                      ),
                    ),
                  ),
                if (lib.hasValue &&
                    items.isEmpty &&
                    (lib.value?.errors.isEmpty ?? true))
                  CenterMessage(
                    services.any((s) => s.kind == _svc(kind))
                        ? 'Nothing here yet'
                        : 'No ${_svcName(kind)} connected',
                    body: services.any((s) => s.kind == _svc(kind))
                        ? 'Search above to add your first ${kindNoun(kind)}.'
                        : 'Add ${_svcName(kind)} in Services to see your ${kind == MediaKind.artist
                              ? 'music'
                              : kind == MediaKind.movie
                              ? 'movies'
                              : 'shows'} here.',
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
                final maxExtent = wide ? 168.0 : 128.0;
                final cols = (c.crossAxisExtent / (maxExtent + 12))
                    .ceil()
                    .clamp(1, 12);
                final tileW = (c.crossAxisExtent - 12 * (cols - 1)) / cols;
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 12,
                    mainAxisExtent: tileW * 1.5 + 48,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _Tile(items[i]),
                );
              },
            ),
          ),
        ],
      ),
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
  const _Tile(this.item);
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final complete = item.totalCount > 0 && item.haveCount >= item.totalCount;
    final status = item.kind == MediaKind.movie
        ? (item.haveCount > 0 ? ('On disk', C.success) : ('Missing', C.warning))
        : (complete
              ? ('Complete', C.success)
              : ('${item.haveCount} of ${item.totalCount}', C.meta));
    return GestureDetector(
      onTap: () => openPage(context, DetailPage(item: item)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) => Poster(
                url: item.posterUrl,
                seed: item.title,
                width: c.maxWidth,
                height: c.maxHeight,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            item.title,
            style: T.secText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          StatusText(status.$1, status.$2),
        ],
      ),
    );
  }
}
