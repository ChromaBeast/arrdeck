import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'widgets.dart';

/// Which seasons of a show to ask Jellyseerr for: "all", "first" or "latest".
/// Null when cancelled.
Future<String?> askSeasons(BuildContext context, String title) =>
    showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Request $title', style: T.section),
                const SizedBox(height: 16),
                for (final (value, label) in const [
                  ('all', 'All seasons'),
                  ('first', 'First season'),
                  ('latest', 'Latest season'),
                ]) ...[
                  Btn(label, onTap: () => Navigator.pop(ctx, value)),
                  const SizedBox(height: 8),
                ],
                Btn(
                  'Cancel',
                  kind: BtnKind.text,
                  onTap: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
        ),
      ),
    );
