import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/episode_state.dart';
import '../ui/filter_panel.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/widgets.dart';
import 'player.dart';
import 'releases.dart';

final episodesProvider = FutureProvider.autoDispose
    .family<List<Episode>, MediaItem>((ref, item) {
      return ref.watch(backendProvider).episodes(item.serviceId, item.nativeId);
    });

/// The title as the Jellyfin user sees it (played, favourite, resume point), if it's there.
final jellyfinTitleProvider = FutureProvider.autoDispose
    .family<JellyfinItem?, MediaItem>((ref, item) async {
      if (item.kind == MediaKind.artist ||
          !ref.watch(hasKindProvider(ServiceKind.jellyfin))) {
        return null;
      }
      return ref
          .watch(backendProvider)
          .jellyfinTitle(
            item.title,
            item.year,
            series: item.kind == MediaKind.series,
          );
    });

class DetailPage extends ConsumerStatefulWidget {
  const DetailPage({super.key, required this.item, this.onClose});
  final MediaItem item;
  final VoidCallback? onClose;
  @override
  ConsumerState<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends ConsumerState<DetailPage> {
  int? season;
  Map<String, String> picks = const {};

  Future<void> _searchMissing() async {
    try {
      await ref.read(backendProvider).searchMissing(widget.item);
      if (mounted) {
        toast(
          context,
          'Searching for missing ${widget.item.kind == MediaKind.series ? 'episodes' : 'items'}',
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    }
  }

  Future<void> _toggle(JellyfinItem jf, {bool? played, bool? favorite}) async {
    final b = ref.read(backendProvider);
    try {
      if (played != null) {
        await b.setPlayed(jf.serviceId, jf.itemId, played);
      }
      if (favorite != null) {
        await b.setFavorite(jf.serviceId, jf.itemId, favorite);
      }
      ref.invalidate(jellyfinTitleProvider(widget.item));
      if (mounted) {
        toast(
          context,
          played != null
              ? (played ? 'Marked as watched' : 'Marked as unwatched')
              : (favorite! ? 'Added to favourites' : 'Removed from favourites'),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    }
  }

  Future<void> _play({int? season, int? number}) async {
    await openPlayer(
      context,
      title: widget.item.title,
      year: widget.item.year,
      season: season,
      number: number,
    );
    ref.invalidate(jellyfinTitleProvider(widget.item));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final embedded = widget.onClose != null;
    final wide = !embedded && isWide(context);
    final jf = ref.watch(jellyfinTitleProvider(item)).value;
    final resume = item.kind == MediaKind.movie && jf != null && !jf.played
        ? jf.positionSecs.toInt()
        : 0;
    final isSeries = item.kind == MediaKind.series;
    final eps = isSeries ? ref.watch(episodesProvider(item)) : null;
    final queue = ref.watch(queueProvider).value?.items ?? const <QueueItem>[];
    final unit = switch (item.kind) {
      MediaKind.series => 'episodes',
      MediaKind.movie => 'movie',
      MediaKind.artist => 'tracks',
    };
    final status = switch (item.status.toLowerCase()) {
      'continuing' => 'Continuing',
      'ended' => 'Ended',
      '' => '',
      final s => '${s[0].toUpperCase()}${s.substring(1)}',
    };

    final about = [
      ?item.certification,
      if (item.genres.isNotEmpty) item.genres.take(3).join(', '),
      ?item.originalLanguage,
      if (item.rating != null) '${item.rating!.toStringAsFixed(1)}/10',
    ].join(' · ');

    Future<void> refresh() async {
      final downloads = ref.refresh(queueProvider.future);
      if (!isSeries) {
        await downloads;
        return;
      }
      ref.invalidate(episodesProvider(item));
      await ref.read(episodesProvider(item).future);
      await downloads;
    }

    final meta = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.title,
          style: wide ? T.title : T.heading.copyWith(fontSize: 26),
        ),
        const SizedBox(height: 4),
        Text(
          [if (item.year != null) '${item.year}', ?item.network].join(', '),
          style: T.sec,
        ),
        if (status.isNotEmpty) Text(status, style: T.sec),
        if (about.isNotEmpty) Text(about, style: T.sec),
        if (item.kind != MediaKind.movie)
          Text(
            '${item.haveCount} of ${item.totalCount} $unit, ${fmtSize(item.sizeOnDisk.toInt())}',
            style: T.sec,
          ),
        if (item.kind == MediaKind.movie)
          Text(
            item.haveCount > 0
                ? 'On disk, ${fmtSize(item.sizeOnDisk.toInt())}'
                : 'Not downloaded',
            style: T.sec.copyWith(
              color: item.haveCount > 0 ? C.success : C.warning,
            ),
          ),
      ],
    );

    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn('Search missing', compact: true, onTap: _searchMissing),
            if (item.kind == MediaKind.movie)
              Btn(
                'Choose release',
                compact: true,
                onTap: () => openRelease(
                  context,
                  serviceId: item.serviceId,
                  targetId: item.nativeId,
                  label: item.title,
                ),
              ),
            if (item.kind == MediaKind.movie && item.haveCount > 0)
              Btn(
                resume > 0 ? 'Resume ${fmtClock(resume)}' : 'Play',
                kind: BtnKind.primary,
                compact: true,
                onTap: _play,
              ),
            if (jf != null)
              Btn(
                jf.played ? 'Mark unwatched' : 'Mark watched',
                compact: true,
                onTap: () => _toggle(jf, played: !jf.played),
              ),
            if (jf != null)
              Tooltip(
                message: jf.favorite
                    ? 'Remove from favourites'
                    : 'Add to favourites',
                child: Tappable(
                  onTap: () => _toggle(jf, favorite: !jf.favorite),
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    jf.favorite ? Icons.favorite : Icons.favorite_border,
                    size: 22,
                    color: jf.favorite ? C.accent : C.secondary,
                  ),
                ),
              ),
          ],
        ),
        if (jf?.unplayedCount != null && jf!.unplayedCount! > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${pluralize(jf.unplayedCount!, 'episode')} not watched yet',
            style: T.meta,
          ),
        ],
      ],
    );

    final seasons = {
      for (final e in eps?.value ?? const <Episode>[]) e.season,
    }.toList()..sort();
    final sel =
        season ?? _defaultSeason(eps?.value ?? const <Episode>[], seasons);
    final shown = [
      ...?eps?.value?.where(
        (e) => e.season == sel && matchesEpisode(e, picks['show']),
      ),
    ]..sort((a, b) => a.number.compareTo(b.number));

    final top = wide ? 0.0 : MediaQuery.paddingOf(context).top;
    final body = <Widget>[
      if (item.overview != null && item.overview!.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(item.overview!, style: T.sec),
      ],
      const SizedBox(height: 16),
      if (isSeries) ...[
        if (seasons.length > 1) ...[
          ChipScroller<int>(
            value: sel!,
            onChanged: (v) => setState(() => season = v),
            options: [
              for (final s in [
                ...seasons.where((x) => x != 0),
                ...seasons.where((x) => x == 0),
              ])
                (s, s == 0 ? 'Specials' : 'Season $s', _have(eps!.value!, s)),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (eps!.hasError)
          CenterMessage('Couldn’t load episodes', body: errorText(eps.error!)),
        if (eps.isLoading) const SkeletonList(count: 4),
        if (seasons.isNotEmpty) ...[
          FilterPanel(
            picks: picks,
            onChanged: (v) => setState(() => picks = v),
            choices: const [
              FilterChoice('show', 'Episodes', {
                '': 'All episodes',
                'missing': 'Missing',
                'ondisk': 'On disk',
                'unaired': 'Not aired',
                'unmonitored': 'Not monitored',
              }),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (shown.isEmpty && picks.isNotEmpty)
          const CenterMessage('No episodes in this season match'),
        if (shown.isNotEmpty)
          RowList(
            children: [
              for (final e in shown)
                _EpisodeRow(
                  item: item,
                  e: e,
                  queue: queue,
                  onPlay: () => _play(season: e.season, number: e.number),
                ),
            ],
          ),
      ],
    ];
    return Scaffold(
      body: SafeArea(
        top: false,
        bottom: false,
        child: Refreshable(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _Header(
                item: item,
                meta: meta,
                wide: wide,
                top: top,
                back: BackLink(
                  embedded ? 'Close details' : 'Library',
                  onTap: widget.onClose,
                ),
                refresh: RefreshIcon(onTap: refresh),
              ),
              for (final w in [actions, ...body])
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 32 : 16),
                  child: w,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Artwork behind the poster and title, fading into the page.
class _Header extends StatelessWidget {
  const _Header({
    required this.item,
    required this.meta,
    required this.back,
    required this.refresh,
    required this.wide,
    required this.top,
  });
  final MediaItem item;
  final Widget meta, back, refresh;
  final bool wide;
  final double top;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xCC000000), Color(0x00000000)],
            stops: [.35, 1],
          ).createShader(r),
          child: ArtPlaceholder(item.title),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(
          wide ? 32 : 16,
          top + 12,
          wide ? 32 : 16,
          16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [back, refresh],
            ),
            SizedBox(height: wide ? 40 : 56),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Poster(
                  url: item.posterUrl,
                  seed: item.title,
                  width: wide ? 160 : 108,
                  height: wide ? 240 : 160,
                  radius: R.poster,
                ),
                const SizedBox(width: 16),
                Expanded(child: meta),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

/// "7/10" on-disk count for a season chip.
String _have(List<Episode> all, int season) {
  final eps = all.where((e) => e.season == season);
  return '${eps.where((e) => e.hasFile).length}/${eps.length}';
}

/// The first season that still has aired, missing episodes, otherwise the latest one.
int? _defaultSeason(List<Episode> all, List<int> seasons) {
  if (seasons.isEmpty) return null;
  final now = DateTime.now();
  for (final s in seasons.where((x) => x != 0)) {
    if (all.any(
      (e) =>
          e.season == s &&
          !e.hasFile &&
          e.monitored &&
          e.airDate != null &&
          DateTime.fromMillisecondsSinceEpoch(e.airDate! * 1000).isBefore(now),
    )) {
      return s;
    }
  }
  final real = seasons.where((x) => x != 0).toList();
  return real.isEmpty ? seasons.first : real.last;
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.item,
    required this.e,
    required this.queue,
    required this.onPlay,
  });
  final MediaItem item;
  final Episode e;
  final List<QueueItem> queue;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final label = 'S${e.season} E${e.number}, ${e.title}';
    final download = episodeDownload(item, e, queue);
    // A failed or stuck download can still be replaced from the release list.
    final busy =
        download != null &&
        download.status != QueueStatus.stalled &&
        download.status != QueueStatus.failed &&
        download.status != QueueStatus.warning;
    final air = e.airDate == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(e.airDate! * 1000).toLocal();
    final future = air != null && air.isAfter(DateTime.now());
    final (text, color) = e.hasFile
        ? ('On disk', C.success)
        : download != null
        ? (downloadLabel(download.status), busy ? C.success : C.warning)
        // No date yet counts as not aired, but can still be searched for.
        : future || air == null
        ? (e.monitored ? 'Not aired' : 'Not aired, not monitored', C.meta)
        : !e.monitored
        ? ('Not monitored', C.meta)
        : ('Missing', C.warning);
    Widget trailing;
    if (e.hasFile) {
      trailing = const _RoundIcon(Icons.play_arrow_rounded);
    } else if (busy) {
      trailing = const SizedBox.shrink();
    } else if (future) {
      trailing = Text(
        'Airs ${weekday(air)} ${air.day} ${months[air.month - 1].substring(0, 3)}',
        style: T.meta,
      );
    } else {
      trailing = const Tooltip(
        message: 'Find',
        child: _RoundIcon(Icons.search),
      );
    }
    return Tappable(
      onTap: e.hasFile
          ? onPlay
          : (busy || future)
          ? null
          : () => openRelease(
              context,
              serviceId: item.serviceId,
              targetId: e.id,
              label: label,
            ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: C.raised,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${e.number}',
              semanticsLabel: 'Episode ${e.number}',
              style: T.label.copyWith(color: C.secondary),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.title,
                  style: T.row,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                StatusPill(text, color),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: const BoxDecoration(color: C.raised, shape: BoxShape.circle),
    child: Icon(icon, size: 20, color: C.accent),
  );
}
