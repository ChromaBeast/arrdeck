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
        const SectionHeader('Continue watching'),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) => ContinueCard(
              item: items[i],
              onTap: () async {
                final it = items[i];
                await openItem(
                  context,
                  serviceId: it.serviceId,
                  itemId: it.itemId,
                  title: it.title,
                );
                ref.invalidate(continueWatchingProvider);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.item, this.onTap});
  final JellyfinItem item;
  final VoidCallback? onTap;

  static const width = 220.0;

  @override
  Widget build(BuildContext context) {
    final run = item.runtimeSecs?.toInt() ?? 0;
    final pos = item.positionSecs.toInt();
    final progress = run > 0 ? pos / run : 0.0;
    final sub = item.subtitle == null
        ? null
        : prettySub(
            item.itemType == 'Movie' ? MediaKind.movie : null,
            item.subtitle,
          );
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: width,
                height: width * 9 / 16,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _image(),
                    const Center(
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.black54,
                        child: Icon(
                          Icons.play_arrow,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                    if (progress > 0)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Bar2(progress),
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
              [
                if (sub != null && sub.isNotEmpty) sub,
                if (progress > 0 && run > 0) timeLeft(run - pos) else 'Next up',
              ].join(' · '),
              style: T.meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _image() {
    final url = item.imageUrl;
    final fallback = ColoredBox(
      color: C.raised,
      child: Center(
        child: Text(
          item.title,
          textAlign: TextAlign.center,
          style: T.sec,
          maxLines: 2,
        ),
      ),
    );
    if (url == null) return fallback;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, _) => const ColoredBox(color: C.raised),
      errorWidget: (_, _, _) => fallback,
    );
  }
}
