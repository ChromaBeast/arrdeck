import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/release_filters.dart';
import '../ui/filter_panel.dart';
import '../ui/screen_filters.dart';
import '../ui/widgets.dart';

Future<void> openRelease(
  BuildContext context, {
  required String serviceId,
  required int targetId,
  required String label,
}) {
  final page = ReleasesView(
    serviceId: serviceId,
    targetId: targetId,
    label: label,
  );
  if (isWide(context)) {
    return openOverlay<void>(context, (_) => page, width: 600);
  }
  return openPage(context, Scaffold(body: SafeArea(child: page)));
}

final _releasesProvider = FutureProvider.autoDispose
    .family<List<Release>, (String, int)>((ref, k) {
      return ref.watch(backendProvider).releases(k.$1, k.$2);
    });

String _age(int hours) =>
    hours < 48 ? '$hours hours old' : '${hours ~/ 24} days old';

class ReleasesView extends ConsumerStatefulWidget {
  const ReleasesView({
    super.key,
    required this.serviceId,
    required this.targetId,
    required this.label,
  });
  final String serviceId;
  final int targetId;
  final String label;
  @override
  ConsumerState<ReleasesView> createState() => _ReleasesViewState();
}

class _ReleasesViewState extends ConsumerState<ReleasesView> {
  String filter = 'All';
  ReleaseSort sort = ReleaseSort.recommended;
  bool approvedOnly = false;
  final grabbing = <String>{};
  Map<String, String> picks = const {};
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _grab(Release r) async {
    if (r.rejected && !await confirmRejectedGrab(context, r)) return;
    if (!mounted) return;
    setState(() => grabbing.add(r.guid));
    try {
      await ref.read(backendProvider).grab(r);
      if (!mounted) return;
      final client = r.protocol == TransferProtocol.usenet
          ? 'SABnzbd'
          : 'qBittorrent';
      toast(
        context,
        'Sent to $client',
        action: 'View queue',
        onAction: () {
          ref.read(tabProvider.notifier).set(1);
          Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
          shellNavKey.currentState?.popUntil((r) => r.isFirst);
        },
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => grabbing.remove(r.guid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(
      _releasesProvider((widget.serviceId, widget.targetId)),
    );
    final all = res.value ?? const <Release>[];
    final resolutions = [
      for (final x in resolutionOrder)
        if (all.any((r) => resolutionOf(r) == x)) x,
    ];
    final shown = sortReleases([
      for (final r in filterReleases(all, picks, search.text))
        if ((filter == 'All' || resolutionOf(r) == filter) &&
            !(approvedOnly && r.rejected))
          r,
    ], sort);
    final firstGood = sort == ReleaseSort.recommended
        ? shown.indexWhere((r) => !r.rejected)
        : -1;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (!isWide(context)) ...[BackLink('Back'), const Spacer()],
              if (isWide(context)) ...[
                Expanded(child: Text('Choose a release', style: T.section)),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: const Icon(Icons.close, size: 20, color: C.secondary),
                ),
              ],
            ],
          ),
          if (!isWide(context)) ...[
            const SizedBox(height: 16),
            Text('Choose a release', style: T.section.copyWith(fontSize: 24)),
          ],
          Text(widget.label, style: T.sec),
          const SizedBox(height: 16),
          if (res.isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: C.secondary,
                ),
              ),
            ),
          if (res.hasError)
            CenterMessage(
              'Couldn’t search for releases',
              body: errorText(res.error!),
            ),
          if (res.hasValue && all.isEmpty)
            const CenterMessage(
              'No releases found',
              body: 'Your indexers returned nothing. Try again later.',
            ),
          if (all.isNotEmpty) ...[
            Segmented<String>(
              value: filter,
              onChanged: (v) => setState(() => filter = v),
              options: [
                ('All', 'All', all.length),
                for (final x in resolutions)
                  (x, x, all.where((r) => resolutionOf(r) == x).length),
              ],
            ),
            const SizedBox(height: 8),
            ChipScroller<ReleaseSort>(
              value: sort,
              onChanged: (v) => setState(() => sort = v),
              options: [for (final s in ReleaseSort.values) (s, s.label, null)],
            ),
            const SizedBox(height: 8),
            FilterPanel(
              picks: picks,
              search: search,
              onChanged: (v) => setState(() => picks = v),
              choices: [
                const FilterChoice('protocol', 'Protocol', {
                  '': 'Any protocol',
                  'torrent': 'Torrent',
                  'usenet': 'Usenet',
                }),
                FilterChoice(
                  'indexer',
                  'Indexer',
                  anyOption('Any indexer', all.map((r) => r.indexer)),
                ),
                FilterChoice(
                  'language',
                  'Language',
                  anyOption(
                    'Any language',
                    all.expand((r) => ReleaseMeta.of(r).languages),
                  ),
                ),
                const FilterChoice('pack', 'Episodes', {
                  '': 'Any',
                  'season': 'Season packs',
                  'single': 'Single releases',
                }),
                const FilterChoice('seeders', 'Seeders', {
                  '': 'Any number',
                  '1': '1 or more',
                  '10': '10 or more',
                  '50': '50 or more',
                }),
              ],
            ),
            const SizedBox(height: 8),
            if (all.any((r) => r.rejected)) ...[
              Panel(
                child: ToggleRow(
                  title: 'Approved only',
                  subtitle: 'Hide releases your profile rejects.',
                  value: approvedOnly,
                  onChanged: (v) => setState(() => approvedOnly = v),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (shown.isEmpty)
              const CenterMessage(
                'No releases match',
                body: 'Loosen the filters or show rejected releases.',
              )
            else
              RowList(
                children: [
                  for (var i = 0; i < shown.length; i++)
                    ReleaseRow(
                      r: shown[i],
                      primary: i == firstGood,
                      busy: grabbing.contains(shown[i].guid),
                      onGrab: () => _grab(shown[i]),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// One release with its quality, size, source and a Grab button.
class ReleaseRow extends StatelessWidget {
  const ReleaseRow({
    super.key,
    required this.r,
    required this.primary,
    required this.busy,
    required this.onGrab,
  });
  final Release r;
  final bool primary, busy;
  final VoidCallback onGrab;

  @override
  Widget build(BuildContext context) {
    final meta = ReleaseMeta.of(r);
    final details = [
      if (meta.languages.isNotEmpty) meta.languages.join(' + '),
      if (meta.score != null) 'Score ${meta.score}',
      if (meta.fullSeason) 'Full season',
      ?meta.group,
    ].join(', ');
    final proto = r.protocol == TransferProtocol.usenet ? 'Usenet' : 'Torrent';
    final bits = [
      proto,
      if (r.seeders != null) '${r.seeders} seeders',
      if (meta.leechers != null) '${meta.leechers} leechers',
      r.indexer,
      _age(r.ageHours.toInt()),
    ].where((s) => s.isNotEmpty).join(', ');
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.title,
                  style: T.secText.copyWith(fontSize: 13),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    r.quality,
                    fmtSize(r.sizeBytes.toInt()),
                  ].where((s) => s.isNotEmpty).join(', '),
                  style: T.sec.copyWith(fontSize: 13),
                ),
                Text(bits, style: T.meta),
                if (details.isNotEmpty) Text(details, style: T.meta),
                for (final why in r.rejections) StatusText(why, C.warning),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Btn(
            'Grab',
            compact: true,
            kind: primary ? BtnKind.primary : BtnKind.secondary,
            loading: busy,
            onTap: onGrab,
          ),
        ],
      ),
    );
  }
}

/// Asks before sending a release the profile rejected to the download client.
Future<bool> confirmRejectedGrab(BuildContext context, Release r) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Grab a rejected release?', style: T.section),
                const SizedBox(height: 8),
                Text(r.title, style: T.sec),
                const SizedBox(height: 8),
                for (final why in r.rejections) StatusText(why, C.warning),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Btn(
                      'Cancel',
                      kind: BtnKind.text,
                      onTap: () => Navigator.pop(ctx, false),
                    ),
                    const SizedBox(width: 8),
                    Btn('Grab anyway', onTap: () => Navigator.pop(ctx, true)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return ok ?? false;
}
