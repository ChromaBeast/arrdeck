import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/update.dart';
import '../theme.dart';
import 'widgets.dart';

/// "ArrDeck x.y.z is available" with an Update action. Shows nothing when up to date.
class UpdatePanel extends ConsumerStatefulWidget {
  const UpdatePanel({super.key});
  @override
  ConsumerState<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends ConsumerState<UpdatePanel> {
  double? progress;
  String? error;

  Future<void> _install(UpdateInfo u) async {
    setState(() {
      progress = 0;
      error = null;
    });
    try {
      await for (final p in installUpdate(u)) {
        if (mounted) setState(() => progress = p);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => progress = null);
    }
  }

  Future<void> _installDesktop(UpdateInfo u) async {
    final update = ref.read(desktopUpdateProvider.notifier);
    await update.download(u);
    // The script waits for this process to end before touching anything.
    if (await update.startInstall(relaunch: true)) exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(updateProvider).value;
    if (u == null) return const SizedBox.shrink();
    final desktop = isDesktop ? ref.watch(desktopUpdateProvider) : null;
    final progress = desktop?.progress ?? this.progress;
    final error = desktop?.error ?? this.error;
    final action = desktop?.ready != null ? 'Restart to update' : 'Update';
    final firstLine = u.notes
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^[-*#\s]+'), ''))
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ArrDeck ${u.version} is available', style: T.row),
                        if (firstLine.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            firstLine,
                            style: T.sec,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (progress == null)
                    GestureDetector(
                      onTap: () => isDesktop ? _installDesktop(u) : _install(u),
                      child: Text(
                        action,
                        style: T.sec.copyWith(color: C.accent),
                      ),
                    )
                  else
                    Text('${(progress * 100).round()}%', style: T.sec),
                ],
              ),
              if (progress != null) ...[
                const SizedBox(height: 12),
                Bar2(progress),
              ],
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error, style: T.meta.copyWith(color: C.error)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Footer row for Services: current version and a manual check.
class VersionRow extends ConsumerStatefulWidget {
  const VersionRow({super.key});
  @override
  ConsumerState<VersionRow> createState() => _VersionRowState();
}

class _VersionRowState extends ConsumerState<VersionRow> {
  String? result;
  bool checking = false;

  Future<void> _check() async {
    setState(() {
      checking = true;
      result = null;
    });
    try {
      final u = await fetchUpdate();
      ref.invalidate(updateProvider);
      if (mounted) {
        setState(
          () => result = u == null
              ? 'You have the latest version.'
              : 'Version ${u.version} is available.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => result = 'Couldn’t reach GitHub. Try again later.');
      }
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(currentVersionProvider).value;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (updatesSupported && isDesktop) ...[
            const SectionHeader('Updates'),
            RowList(
              children: [
                ToggleRow(
                  title: 'Update automatically',
                  subtitle:
                      'Download new versions and install them when you quit',
                  value: ref.watch(autoUpdateProvider).value ?? false,
                  onChanged: (on) =>
                      ref.read(autoUpdateProvider.notifier).set(on),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const UpdatePanel(),
            const SizedBox(height: 4),
          ],
          Row(
            children: [
              Expanded(child: Text('ArrDeck ${v ?? ''}', style: T.sec)),
              if (updatesSupported)
                GestureDetector(
                  onTap: checking ? null : _check,
                  child: Text(
                    checking ? 'Checking…' : 'Check for updates',
                    style: T.sec.copyWith(color: C.accent),
                  ),
                ),
            ],
          ),
          if (result != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(result!, style: T.meta),
            ),
        ],
      ),
    );
  }
}
