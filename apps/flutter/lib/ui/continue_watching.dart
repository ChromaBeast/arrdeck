import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/playback.dart';
import '../data/providers.dart';
import '../screens/player.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import 'nav.dart';
import 'widgets.dart';

final continueWatchingProvider = FutureProvider.autoDispose<ContinueWatching>((
  ref,
) {
  ref.watch(servicesProvider);
  return ref.watch(backendProvider).continueWatching();
});

/// Resume points and next-up episodes from Jellyfin, as a horizontal row of cards.
/// Hidden when there is nothing to show.
class ContinueWatchingSection extends ConsumerWidget {
  const ContinueWatchingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cw = ref.watch(continueWatchingProvider).value;
    final items = [...?cw?.resume, ...?cw?.nextUp];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ContinueHero(
          item: items.first,
          onTap: () => _open(context, ref, items.first),
        ),
        if (items.length > 1) ...[
          const SectionHeader('More to watch'),
          _CardRow(items.sublist(1)),
        ],
      ],
    );
  }
}

/// What Jellyfin added last. Sits low on Home, so downloads stay near the top.
class RecentlyAddedSection extends ConsumerWidget {
  const RecentlyAddedSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items =
        ref.watch(continueWatchingProvider).value?.recentlyAdded ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Recently added'),
        _CardRow(items, added: true),
      ],
    );
  }
}

Future<void> _open(BuildContext context, WidgetRef ref, JellyfinItem it) async {
  await openItem(
    context,
    serviceId: it.serviceId,
    itemId: it.itemId,
    title: it.title,
  );
  ref.invalidate(continueWatchingProvider);
}

class _CardRow extends ConsumerWidget {
  const _CardRow(this.items, {this.added = false});
  final List<JellyfinItem> items;
  final bool added;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    height: 124 + MediaQuery.textScalerOf(context).scale(44),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) => ContinueCard(
        item: items[i],
        line: added ? _subtitle(items[i]) : null,
        onTap: () => _open(context, ref, items[i]),
      ),
    ),
  );
}

/// "S1 E4 · The Fog Bell", or a movie's year.
String _subtitle(JellyfinItem item) => item.subtitle == null
    ? ''
    : prettySub(
        item.itemType == 'Movie' ? MediaKind.movie : null,
        item.subtitle,
      );

/// "S1 E4 · The Fog Bell · 7 min left".
String _resumeLine(JellyfinItem item) {
  final run = item.runtimeSecs?.toInt() ?? 0;
  final pos = item.positionSecs.toInt();
  final sub = _subtitle(item);
  return [
    if (sub.isNotEmpty) sub,
    if (pos > 0 && run > 0) timeLeft(run - pos) else 'Next up',
  ].join(' · ');
}

double _progress(JellyfinItem item) {
  final run = item.runtimeSecs?.toInt() ?? 0;
  return run > 0 ? item.positionSecs.toInt() / run : 0;
}

Widget _artwork(JellyfinItem item) {
  final fallback = ArtPlaceholder(item.title);
  // Movies without wide artwork still have a poster.
  final url = item.imageUrl ?? item.posterUrl;
  if (url == null) return fallback;
  return CachedNetworkImage(
    imageUrl: url,
    fit: BoxFit.cover,
    placeholder: (_, _) => fallback,
    errorWidget: (_, _, _) => fallback,
  );
}

/// The large card at the top of Home for what to watch next.
class ContinueHero extends StatelessWidget {
  const ContinueHero({super.key, required this.item, required this.onTap});
  final JellyfinItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final progress = _progress(item);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        button: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(R.hero),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 260),
            child: Stack(
              alignment: Alignment.bottomLeft,
              children: [
                Positioned.fill(child: _artwork(item)),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0xE6050608)],
                        stops: [.3, 1],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.positionSecs.toInt() > 0
                                  ? 'CONTINUE WATCHING'
                                  : 'UP NEXT',
                              style: T.meta.copyWith(
                                color: C.text,
                                fontWeight: FontWeight.w700,
                                letterSpacing: .8,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.title,
                              style: T.heading,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              _resumeLine(item),
                              style: T.secText.copyWith(color: C.text),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (progress > 0) ...[
                              const SizedBox(height: 14),
                              Bar2(progress, color: C.text),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      const CircleAvatar(
                        radius: 28,
                        backgroundColor: C.accent,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: C.onAccent,
                          size: 32,
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(onTap: onTap),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.item, this.onTap, this.line});
  final JellyfinItem item;

  /// Replaces the time left or "Next up".
  final String? line;
  final VoidCallback? onTap;

  static const width = 220.0;

  @override
  Widget build(BuildContext context) {
    final progress = _progress(item);
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(R.poster),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(R.poster),
              child: SizedBox(
                width: width,
                height: width * 9 / 16,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _artwork(item),
                    if (progress > 0)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Bar2(progress, color: C.text),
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
            Text(
              line ?? _resumeLine(item),
              style: T.meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
