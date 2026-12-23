import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/widgets.dart';
import 'releases.dart';
import 'services.dart';

/// Missing items, or (true) ones on disk below the quality cutoff.
final wantedProvider = FutureProvider.autoDispose.family<WantedResponse, bool>((
  ref,
  cutoff,
) {
  ref.watch(servicesProvider);
  return ref.watch(backendProvider).wanted(cutoff);
});

class WantedPage extends ConsumerStatefulWidget {
  const WantedPage({super.key});
  @override
  ConsumerState<WantedPage> createState() => _WantedPageState();
}

class _WantedPageState extends ConsumerState<WantedPage> {
  bool cutoff = false;
  MediaKind? kind;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final res = ref.watch(wantedProvider(cutoff));
    final term = search.text.trim().toLowerCase();
    final shown = [
      for (final i in res.value?.items ?? const <WantedItem>[])
        if ((kind == null || i.kind == kind) &&
            '${i.title} ${i.subtitle}'.toLowerCase().contains(term))
          i,
    ];

    Future<void> refresh() async {
      ref.invalidate(wantedProvider(cutoff));
      await ref.read(wantedProvider(cutoff).future);
    }

    final body = PageBody(
      wide: wide,
      onRefresh: refresh,
      children: [
        if (!wide) ...[
          const Align(alignment: Alignment.centerLeft, child: BackLink('Back')),
          const SizedBox(height: 16),
        ],
        PageTitle(
          'Wanted',
          trailing: wide ? RefreshIcon(onTap: refresh) : null,
        ),
        const SizedBox(height: 16),
        Segmented<bool>(
          value: cutoff,
          onChanged: (v) => setState(() => cutoff = v),
          options: const [(false, 'Missing', null), (true, 'Upgrades', null)],
        ),
        const SizedBox(height: 8),
        ChipScroller<MediaKind?>(
          value: kind,
          onChanged: (v) => setState(() => kind = v),
          options: const [
            (null, 'Everything', null),
            (MediaKind.series, 'TV', null),
            (MediaKind.movie, 'Movies', null),
            (MediaKind.artist, 'Music', null),
          ],
        ),
        const SizedBox(height: 8),
        SearchField(
          controller: search,
          hint: 'Filter by title',
          autofocus: false,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        for (final f in res.value?.errors ?? const <ServiceFailure>[])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ProblemPanel(
              failure: f,
              onFix: () =>
                  openPage(context, ServicesPage(selectId: f.serviceId)),
            ),
          ),
        if (res.hasError)
          CenterMessage(
            'Couldn’t load what’s wanted',
            body: errorText(res.error!),
          )
        else if (!res.hasValue)
          const SizedBox(height: 80)
        else if (shown.isEmpty)
          CenterMessage(
            cutoff ? 'Nothing to upgrade' : 'Nothing missing',
            body: 'Monitored titles show up here.',
          )
        else
          RowList(
            children: [
              for (final i in shown)
                Tappable(
                  onTap: () => openRelease(
                    context,
                    serviceId: i.serviceId,
                    targetId: i.targetId,
                    label: [
                      i.title,
                      prettySub(i.kind, i.subtitle),
                    ].where((s) => s.isNotEmpty).join(', '),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Poster(
                        url: i.posterUrl,
                        seed: i.title,
                        width: 40,
                        height: 60,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(i.title, style: T.row),
                            Text(prettySub(i.kind, i.subtitle), style: T.sec),
                          ],
                        ),
                      ),
                      Text('Find', style: T.sec.copyWith(color: C.accent)),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
    return Scaffold(body: wide ? body : SafeArea(child: body));
  }
}
