import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/background.dart';
import 'data/providers.dart';
import 'screens/shell.dart';
import 'screens/services.dart';
import 'screens/detail.dart';
import 'screens/player.dart';
import 'screens/releases.dart';
import 'screens/remote.dart';
import 'screens/search.dart';
import 'src/rust/api/models.dart';
import 'theme.dart';
import 'ui/nav.dart';

class ArrDeckApp extends StatelessWidget {
  const ArrDeckApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ArrDeck',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    themeMode: ThemeMode.dark,
    darkTheme: buildTheme(),
    home: const Root(),
  );
}

class Root extends ConsumerWidget {
  const Root({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // After the first service is saved, drop the setup pages that are still on the stack.
    ref.listen(servicesProvider, (prev, next) {
      if ((prev?.value?.isEmpty ?? true) && (next.value?.isNotEmpty ?? false)) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    });
    final services = ref.watch(servicesProvider);
    return services.when(
      data: (list) =>
          list.isEmpty ? const WelcomePage() : const _Boot(child: Shell()),
      loading: () => const Scaffold(),
      error: (e, _) => const WelcomePage(),
    );
  }
}

/// Debug helper: `--dart-define=ARRDECK_SCREEN=queue` (with ARRDECK_DEMO) opens a screen directly.

class _Boot extends ConsumerStatefulWidget {
  const _Boot({required this.child});
  final Widget child;
  @override
  ConsumerState<_Boot> createState() => _BootState();
}

class _BootState extends ConsumerState<_Boot> with WidgetsBindingObserver {
  Timer? _refresh;

  /// Notifications, widgets and the Live Activity refresh every minute while
  /// the app is open; the OS runs the same pass in the background on phones.
  void _startRefresher() {
    if (ref.read(demoProvider) || isFlutterTest) return;
    WidgetsBinding.instance.addObserver(this);
    scheduleBackgroundRefresh();
    _tick();
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
  }

  void _tick() => refreshInBackground(ref.read(backendProvider));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _startRefresher();
    final screen = kScreenDefine;
    if (screen.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final tab = {
        'overview': 0,
        'queue': 1,
        'library': 2,
        'calendar': 3,
      }[screen];
      if (tab != null) return ref.read(tabProvider.notifier).set(tab);
      final lib = await ref.read(backendProvider).library(MediaKind.series);
      if (!mounted) return;
      final harbor = lib.items.firstWhere((i) => i.title == 'Harbor Lights');
      switch (screen) {
        case 'services':
          openPage(context, const ServicesPage());
        case 'detail':
          openPage(context, DetailPage(item: harbor));
        case 'release':
          openRelease(
            context,
            serviceId: 'sonarr',
            targetId: 105,
            label: 'S1 E5, Breakwater',
          );
        case 'player':
          openPlayer(context, title: 'Harbor Lights', season: 1, number: 4);
        case 'remote':
          openPage(context, const RemotePage(sessionId: 's1', serviceId: 'jf'));
        case 'search':
          ref.read(tabProvider.notifier).set(2);
          openPage(context, const SearchPage(kind: MediaKind.series));
        case 'connect':
          openPage(context, const ConnectPage(kind: ServiceKind.sonarr));
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
