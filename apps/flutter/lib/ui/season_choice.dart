import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../src/rust/api/models.dart';
import '../theme.dart';
import 'widgets.dart';

/// [seasons] is "all", "first" or "latest", and null for a movie.
typedef RequestChoice = ({String? seasons, bool is4K});

/// Asks what to request from the Jellyseerr [serviceId]: which seasons of a show, and
/// 4K where that server takes 4K requests. Doesn't ask when there's nothing to choose.
/// Null when cancelled.
Future<RequestChoice?> askRequest(
  BuildContext context,
  WidgetRef ref, {
  required String serviceId,
  required MediaKind kind,
  required String title,
}) async {
  var can4K = false;
  try {
    final options = await ref.read(backendProvider).requestOptions(serviceId);
    can4K = kind == MediaKind.movie ? options.movie4K : options.series4K;
  } catch (_) {
    // A normal request still works without knowing.
  }
  if (kind == MediaKind.movie && !can4K) return (seasons: null, is4K: false);
  if (!context.mounted) return null;
  return showDialog<RequestChoice>(
    context: context,
    builder: (_) => _RequestDialog(title: title, kind: kind, can4K: can4K),
  );
}

class _RequestDialog extends StatefulWidget {
  const _RequestDialog({
    required this.title,
    required this.kind,
    required this.can4K,
  });
  final String title;
  final MediaKind kind;
  final bool can4K;

  @override
  State<_RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<_RequestDialog> {
  bool is4K = false;

  @override
  Widget build(BuildContext context) => Dialog(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Request ${widget.title}', style: T.section),
              const SizedBox(height: 16),
              if (widget.can4K) ...[
                Panel(
                  child: ToggleRow(
                    title: 'Request in 4K',
                    subtitle: 'Sent to your 4K server.',
                    value: is4K,
                    onChanged: (v) => setState(() => is4K = v),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              for (final (value, label)
                  in widget.kind == MediaKind.movie
                      ? const [(null, 'Request movie')]
                      : const [
                          ('all', 'All seasons'),
                          ('first', 'First season'),
                          ('latest', 'Latest season'),
                        ]) ...[
                Btn(
                  label,
                  onTap: () =>
                      Navigator.pop(context, (seasons: value, is4K: is4K)),
                ),
                const SizedBox(height: 8),
              ],
              Btn(
                'Cancel',
                kind: BtnKind.text,
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
