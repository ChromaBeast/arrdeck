import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/notify.dart';
import '../data/surfaces.dart';
import 'widgets.dart';

/// Notification switches for the Services page.
class NotifyPanel extends ConsumerStatefulWidget {
  const NotifyPanel({super.key});
  @override
  ConsumerState<NotifyPanel> createState() => _NotifyPanelState();
}

class _NotifyPanelState extends ConsumerState<NotifyPanel> {
  bool? live;

  @override
  void initState() {
    super.initState();
    if (liveActivitiesSupported) {
      liveActivityAllowed().then((v) {
        if (mounted) setState(() => live = v);
      });
    }
  }

  Future<void> _set(NotifyPrefs next) async {
    final ok = await ref.read(notifyPrefsProvider.notifier).set(next);
    if (!ok && mounted) {
      toast(
        context,
        'Notifications are blocked. Allow them for ArrDeck in system settings.',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(notifyPrefsProvider).value;
    if (p == null || !notificationsSupported) return const SizedBox();
    final when = backgroundChecksSupported
        ? 'Checked about every 15 minutes, even when ArrDeck is closed.'
        : 'Checked every minute while ArrDeck is open.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Notifications'),
        RowList(
          children: [
            ToggleRow(
              title: 'Download notifications',
              subtitle: 'From Sonarr, Radarr and Lidarr. $when',
              value: p.enabled,
              onChanged: (v) => _set(p.copyWith(enabled: v)),
            ),
            if (p.enabled) ...[
              ToggleRow(
                title: 'Grabbed',
                subtitle: 'A release was sent to the download client',
                value: p.grabbed,
                onChanged: (v) => _set(p.copyWith(grabbed: v)),
              ),
              ToggleRow(
                title: 'Downloaded',
                subtitle: 'A download finished and was imported',
                value: p.imported,
                onChanged: (v) => _set(p.copyWith(imported: v)),
              ),
              ToggleRow(
                title: 'Failed',
                subtitle: 'A download failed',
                value: p.failed,
                onChanged: (v) => _set(p.copyWith(failed: v)),
              ),
            ],
            if (live != null)
              ToggleRow(
                title: 'Downloads on the Lock Screen',
                subtitle:
                    'Shows progress as a Live Activity while ArrDeck is open',
                value: live!,
                onChanged: (v) async {
                  await setLiveActivityAllowed(v);
                  if (mounted) setState(() => live = v);
                },
              ),
          ],
        ),
      ],
    );
  }
}
