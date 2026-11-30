import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import '../ui/nav.dart';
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

String _resolution(Release r) {
  final m = RegExp(r'(2160|1080|720|480)').firstMatch(r.quality);
  return m == null ? 'Other' : '${m[1]}p';
}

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
  final grabbing = <String>{};

  Future<void> _grab(Release r) async {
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
      '2160p',
      '1080p',
      '720p',
      'Other',
    ].where((x) => all.any((r) => _resolution(r) == x)).toList();
    final shown = filter == 'All'
        ? all
        : all.where((r) => _resolution(r) == filter).toList();
    final firstGood = shown.indexWhere((r) => !r.rejected);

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
                  (x, x, all.where((r) => _resolution(r) == x).length),
              ],
            ),
            const SizedBox(height: 8),
            Text('Sorted the way the app would pick', style: T.meta),
            const SizedBox(height: 8),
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
    final proto = r.protocol == TransferProtocol.usenet ? 'Usenet' : 'Torrent';
    final bits = [
      proto,
      if (r.seeders != null) '${r.seeders} seeders',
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
                for (final why in r.rejections.take(2))
                  StatusText(why, C.warning),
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
