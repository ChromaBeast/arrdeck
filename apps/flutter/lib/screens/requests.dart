import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/content_rating.dart';
import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
import '../ui/rows.dart';
import '../ui/season_choice.dart';
import '../ui/filter_panel.dart';
import '../ui/screen_filters.dart';
import '../ui/widgets.dart';
import 'services.dart';

/// "Waiting for approval", "Approved, downloading", "Available", ...
(String, Color) requestState(MediaRequest r) => switch (r.status) {
  RequestStatus.pending => ('Waiting for approval', C.warning),
  RequestStatus.declined => ('Declined', C.error),
  RequestStatus.failed => ('Failed to send to Sonarr or Radarr', C.error),
  _ => switch (r.availability) {
    Availability.available => ('Available', C.success),
    Availability.partial => ('Partly available', C.success),
    Availability.processing => ('Approved, downloading', C.accent),
    _ => ('Approved', C.accent),
  },
};

String _seasons(List<int> s) {
  if (s.isEmpty) return 'TV show';
  if (s.length == 1) return 'TV, season ${s.first}';
  final all = [...s]..sort();
  final head = all.sublist(0, all.length - 1).join(', ');
  return 'TV, seasons $head and ${all.last}';
}

/// Approve or decline [r], with a toast. Returns true when it worked.
Future<bool> actOnRequest(
  BuildContext context,
  WidgetRef ref,
  MediaRequest r, {
  required bool approve,
}) async {
  final b = ref.read(backendProvider);
  try {
    await (approve ? b.approveRequest(r) : b.declineRequest(r));
    if (context.mounted) {
      ref.invalidate(requestsProvider);
      toast(context, '${approve ? 'Approved' : 'Declined'} ${r.title}');
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      final detail = errorText(e).toLowerCase();
      toast(
        context,
        detail.contains('http 403') ||
                detail.contains('rejected the credentials')
            ? 'This connection couldn’t manage the request. Check its permissions in Jellyseerr or Overseerr.'
            : 'Couldn’t update the request. Refresh Requests and try again.',
        error: true,
      );
    }
    return false;
  }
}

class RequestsPage extends ConsumerStatefulWidget {
  const RequestsPage({super.key});
  @override
  ConsumerState<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends ConsumerState<RequestsPage> {
  Map<String, String> picks = const {};
  bool? pendingOnly;
  final busy = <String>{};

  Future<void> _act(MediaRequest r, bool approve) async {
    if (busy.contains(r.id)) return;
    setState(() => busy.add(r.id));
    await actOnRequest(context, ref, r, approve: approve);
    if (mounted) setState(() => busy.remove(r.id));
  }

  Future<void> _delete(MediaRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Delete the request for ${r.title}?', style: T.section),
                const SizedBox(height: 8),
                Text(
                  'Jellyseerr forgets the request. Anything already downloaded stays.',
                  style: T.sec,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Btn(
                      'Keep request',
                      kind: BtnKind.text,
                      compact: true,
                      onTap: () => Navigator.pop(ctx, false),
                    ),
                    const SizedBox(width: 8),
                    Btn(
                      'Delete request',
                      kind: BtnKind.danger,
                      compact: true,
                      onTap: () => Navigator.pop(ctx, true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(backendProvider).deleteRequest(r);
      ref.invalidate(requestsProvider);
      if (mounted) toast(context, 'Deleted the request for ${r.title}');
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final res = ref.watch(requestsProvider);
    final all = res.value?.requests ?? const <MediaRequest>[];
    final waiting = all.where((r) => r.status == RequestStatus.pending).length;
    // Open on "Waiting" when something needs a decision.
    final onlyPending = pendingOnly ?? waiting > 0;
    // A status filter looks across all requests, not just the waiting ones.
    final shown = filterRequests(
      onlyPending && picks['status'] == null
          ? all.where((r) => r.status == RequestStatus.pending).toList()
          : all,
      picks,
    );

    Future<void> refresh() async {
      ref.invalidate(requestsProvider);
      await ref.read(requestsProvider.future);
    }

    final children = <Widget>[
      if (!wide) ...[
        const Align(alignment: Alignment.centerLeft, child: BackLink('Back')),
        const SizedBox(height: 16),
      ],
      PageTitle(
        'Requests',
        subtitle: res.hasValue
            ? (waiting == 0
                  ? 'Nothing waiting for approval'
                  : '${pluralize(waiting, 'request')} waiting for approval')
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (wide) RefreshIcon(onTap: refresh),
            const SizedBox(width: 4),
            Btn(
              'Request a title',
              compact: true,
              onTap: () => openPage(context, const DiscoverPage()),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      for (final f in res.value?.errors ?? const <ServiceFailure>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ProblemPanel(
            failure: f,
            onFix: () => openPage(context, ServicesPage(selectId: f.serviceId)),
          ),
        ),
      if (all.isNotEmpty) ...[
        Segmented<bool>(
          value: onlyPending,
          onChanged: (v) => setState(() => pendingOnly = v),
          options: [(true, 'Waiting', waiting), (false, 'All', all.length)],
        ),
        const SizedBox(height: 12),
        FilterPanel(
          picks: picks,
          onChanged: (v) => setState(() => picks = v),
          choices: [
            const FilterChoice('status', 'Status', {
              '': 'Any status',
              'pending': 'Pending',
              'approved': 'Approved',
              'declined': 'Declined',
              'failed': 'Failed',
              'completed': 'Completed',
            }),
            const FilterChoice('availability', 'Availability', {
              '': 'Any',
              'unknown': 'Not available',
              'pending': 'Pending',
              'processing': 'Processing',
              'partial': 'Partly available',
              'available': 'Available',
            }),
            const FilterChoice('kind', 'Type', {
              '': 'Any type',
              'series': 'TV',
              'movie': 'Movies',
            }),
            const FilterChoice('quality', 'Quality', {
              '': 'HD and 4K',
              'hd': 'HD',
              '4k': '4K',
            }),
            FilterChoice(
              'by',
              'Requested by',
              anyOption('Anyone', all.map((r) => r.requestedBy)),
            ),
            const FilterChoice('sort', 'Sort by', {
              '': 'Newest',
              'oldest': 'Oldest',
              'title': 'Title',
              'status': 'Status',
              'availability': 'Availability',
            }),
          ],
        ),
        const SizedBox(height: 12),
      ],
      if (res.isLoading && all.isEmpty)
        const SkeletonList(count: 4)
      else if (res.hasError && all.isEmpty)
        CenterMessage('Couldn’t load requests', body: errorText(res.error!))
      else if (shown.isEmpty && picks.isNotEmpty)
        const CenterMessage('No requests match these filters')
      else if (shown.isEmpty)
        CenterMessage(
          onlyPending ? 'All caught up' : 'No requests yet',
          body: onlyPending
              ? 'New requests from your users show up here.'
              : 'Requests made in Jellyseerr show up here.',
        )
      else
        RowList(
          children: [
            for (final r in shown)
              RequestRow(
                request: r,
                busy: busy.contains(r.id),
                onApprove: () => _act(r, true),
                onDecline: () => _act(r, false),
                onDelete: () => _delete(r),
              ),
          ],
        ),
      if (res.value?.hasMore ?? false) ...[
        const SizedBox(height: 12),
        Center(
          child: Btn(
            'Load older requests',
            compact: true,
            loading: res.isLoading,
            onTap: ref.read(requestsTakeProvider.notifier).more,
          ),
        ),
      ],
    ];
    final body = PageBody(wide: wide, onRefresh: refresh, children: children);
    return Scaffold(body: wide ? body : SafeArea(child: body));
  }
}

class RequestRow extends StatelessWidget {
  const RequestRow({
    super.key,
    required this.request,
    this.busy = false,
    this.onApprove,
    this.onDecline,
    this.onDelete,
  });
  final MediaRequest request;
  final bool busy;
  final VoidCallback? onApprove, onDecline, onDelete;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final (state, color) = requestState(r);
    final kind = r.kind == MediaKind.movie
        ? 'Movie'
        : _seasons(r.seasons.toList());
    final when = r.requestedAt == null
        ? ''
        : ', ${fmtAgo(DateTime.fromMillisecondsSinceEpoch(r.requestedAt! * 1000))}';
    final pending = r.status == RequestStatus.pending;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Poster(url: r.posterUrl, seed: r.title, width: 40, height: 58),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.year == null ? r.title : '${r.title} (${r.year})',
                  style: T.row,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text('$kind${r.is4K ? ', 4K' : ''}', style: T.sec),
                Text('Requested by ${r.requestedBy}$when', style: T.meta),
                StatusText(state, color),
                if (pending && (onApprove != null || onDecline != null)) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (onApprove != null)
                        Btn(
                          'Approve',
                          kind: BtnKind.primary,
                          compact: true,
                          loading: busy,
                          onTap: onApprove,
                        ),
                      const SizedBox(width: 8),
                      if (onDecline != null)
                        Btn(
                          'Decline',
                          compact: true,
                          onTap: busy ? null : onDecline,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (onDelete != null && !pending)
            Tooltip(
              message: 'Delete request',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDelete,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: C.secondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Search TMDB through Jellyseerr and request a movie or show.
class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});
  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  Map<String, String> picks = const {};
  final ctrl = TextEditingController();
  Timer? _debounce;
  String term = '';
  List<DiscoverItem>? results;
  String? error;
  bool loading = false;
  final requested = <int>{};
  final busy = <int>{};

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  ServiceConfig? get _svc =>
      (ref.read(servicesProvider).value ?? const <ServiceConfig>[])
          .where((s) => s.kind == ServiceKind.jellyseerr)
          .firstOrNull;

  void _changed(String v) {
    setState(() => term = v.trim());
    _debounce?.cancel();
    if (term.isEmpty) {
      setState(() => results = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), _run);
  }

  Future<void> _run() async {
    final svc = _svc;
    if (svc == null) {
      setState(() => error = 'Add Jellyseerr in Services to request titles.');
      return;
    }
    final asked = term;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await ref
          .read(backendProvider)
          .discover(svc.id, asked, ratings: ref.read(needsRatingsProvider));
      if (mounted && asked == term) setState(() => results = r);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _request(DiscoverItem d) async {
    if (busy.contains(d.tmdbId)) return;
    setState(() => busy.add(d.tmdbId));
    try {
      final choice = await askRequest(
        context,
        ref,
        serviceId: d.serviceId,
        kind: d.kind,
        title: d.title,
      );
      if (choice == null || !mounted) return;
      await ref
          .read(backendProvider)
          .requestMedia(d, seasons: choice.seasons, is4K: choice.is4K);
      ref.invalidate(requestsProvider);
      if (!mounted) return;
      setState(() => requested.add(d.tmdbId));
      toast(context, 'Requested ${d.title}');
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => busy.remove(d.tmdbId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final limit = ref.watch(maxRatingProvider);
    // A limit turned on after this search has no ratings to go by yet.
    ref.listen(needsRatingsProvider, (_, on) {
      if (on && term.isNotEmpty) _run();
    });
    final found = [
      for (final d in results ?? const <DiscoverItem>[])
        if (withinRating(d.certification, limit)) d,
    ];
    final list = filterSeerr(found, picks);
    final body = PageBody(
      wide: wide,
      children: [
        if (!wide) ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: BackLink('Requests'),
          ),
          const SizedBox(height: 16),
        ],
        const PageTitle('Request a title'),
        const SizedBox(height: 16),
        SearchField(
          controller: ctrl,
          hint: 'Movie or TV show',
          loading: loading,
          onChanged: _changed,
        ),
        const SizedBox(height: 16),
        if (error != null)
          CenterMessage('Couldn’t search', body: error)
        else if (results != null && found.isEmpty && !loading)
          CenterMessage('Nothing found for “$term”')
        else if (found.isNotEmpty) ...[
          FilterPanel(
            picks: picks,
            onChanged: (v) => setState(() => picks = v),
            choices: [
              const FilterChoice('added', 'Already there', {
                '': 'Show',
                'hide': 'Hide',
              }),
              const FilterChoice('kind', 'Type', {
                '': 'Movies and TV',
                'movie': 'Movies',
                'series': 'TV',
              }),
              FilterChoice(
                'genre',
                'Genre',
                anyOption('Any genre', found.expand((d) => d.genres)),
              ),
              FilterChoice(
                'language',
                'Language',
                anyOption('Any language', found.map((d) => d.originalLanguage)),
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
          const SizedBox(height: 12),
          if (list.isEmpty)
            const CenterMessage('No titles match these filters'),
          RowList(
            children: [
              for (final d in list)
                _DiscoverRow(
                  item: d,
                  requested: requested.contains(d.tmdbId),
                  busy: busy.contains(d.tmdbId),
                  onRequest: () => _request(d),
                ),
            ],
          ),
        ],
      ],
    );
    return Scaffold(body: wide ? body : SafeArea(child: body));
  }
}

class _DiscoverRow extends StatelessWidget {
  const _DiscoverRow({
    required this.item,
    required this.requested,
    required this.busy,
    required this.onRequest,
  });
  final DiscoverItem item;
  final bool requested, busy;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final d = item;
    final (String? state, Color color) = requested
        ? ('Requested', C.accent)
        : switch (d.availability) {
            Availability.available => ('Already available', C.success),
            Availability.pending ||
            Availability.processing => ('Already requested', C.meta),
            Availability.partial => ('Partly available', C.success),
            Availability.unknown => (null, C.meta),
          };
    final canRequest =
        !requested &&
        (d.availability == Availability.unknown ||
            d.availability == Availability.partial);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Poster(url: d.posterUrl, seed: d.title, width: 40, height: 58),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.year == null ? d.title : '${d.title} (${d.year})',
                  style: T.row,
                ),
                Text(
                  [
                    d.kind == MediaKind.movie ? 'Movie' : 'TV show',
                    if (d.rating != null) '${d.rating!.toStringAsFixed(1)}/10',
                    ?d.certification,
                    if (d.genres.isNotEmpty) d.genres.take(2).join(', '),
                  ].join(' · '),
                  style: T.sec,
                ),
                if (d.overview != null)
                  Text(
                    d.overview!,
                    style: T.meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (state != null) StatusText(state, color),
              ],
            ),
          ),
          if (canRequest) ...[
            const SizedBox(width: 12),
            Btn('Request', compact: true, loading: busy, onTap: onRequest),
          ],
        ],
      ),
    );
  }
}
