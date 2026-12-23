import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/background.dart';
import 'data/download_links.dart';
import 'data/providers.dart';
import 'data/review.dart';
import 'data/store.dart';
import 'data/update.dart';
import 'screens/onboarding.dart';
import 'screens/shell.dart';
import 'screens/services.dart';
import 'screens/detail.dart';
import 'screens/discover.dart';
import 'screens/player.dart';
import 'screens/queue.dart';
import 'screens/releases.dart';
import 'screens/remote.dart';
import 'screens/search.dart';
import 'src/rust/api/models.dart';
import 'theme.dart';
import 'ui/nav.dart';
import 'ui/widgets.dart';

class ArrDeckApp extends StatelessWidget {
  const ArrDeckApp({super.key, this.splash = false});

  /// Play the launch animation over the first screen.
  final bool splash;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ArrDeck',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    themeMode: ThemeMode.dark,
    darkTheme: buildTheme(),
    home: const Root(),
    builder: (context, child) {
      var app = child ?? const SizedBox();
      if (MediaQuery.disableAnimationsOf(context)) {
        app = Theme(
          data: Theme.of(context)
              .copyWith(splashFactory: NoSplash.splashFactory),
          child: app,
        );
      }
      return splash ? _SplashOver(child: app) : app;
    },
  );
}

/// The app loads underneath while the splash plays, then fades in.
class _SplashOver extends StatefulWidget {
  const _SplashOver({required this.child});
  final Widget child;

  @override
  State<_SplashOver> createState() => _SplashOverState();
}

class _SplashOverState extends State<_SplashOver> {
  bool _done = false;
  bool _gone = false;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (!_gone)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _done,
            child: AnimatedOpacity(
              opacity: _done ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              onEnd: () => setState(() => _gone = true),
              child: Material(
                child: AnimatedSplash(
                  onDone: () => setState(() => _done = true),
                ),
              ),
            ),
          ),
        ),
    ],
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
      data: (list) => list.isEmpty
          ? (ref.watch(onboardedProvider)
                ? const WelcomePage()
                : const OnboardingPage())
          : const _Boot(child: Shell()),
      loading: () => const Scaffold(
        body: Center(child: BrandLoader(size: 72, label: 'Loading services')),
      ),
      error: (e, _) => _ServicesUnavailable(error: e),
    );
  }
}

/// Saved services couldn't be read. Usually the keychain is still locked, so
/// "Try again" is first; removing them is the way out when retrying can't help.
class _ServicesUnavailable extends ConsumerWidget {
  const _ServicesUnavailable({required this.error});
  final Object error;

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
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
                Text('Remove saved services?', style: T.section),
                const SizedBox(height: 8),
                Text(
                  'ArrDeck forgets every saved server and its credentials on this device. '
                  'Your servers aren’t changed. You’ll need to add them again.',
                  style: T.sec,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Btn(
                      'Cancel',
                      kind: BtnKind.text,
                      compact: true,
                      onTap: () => Navigator.pop(ctx, false),
                    ),
                    const SizedBox(width: 8),
                    Btn(
                      'Remove services',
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
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(servicesProvider.notifier).reset();
    } catch (_) {
      if (context.mounted) {
        toast(
          context,
          'Couldn’t remove saved services. Unlock this device and try again.',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final damaged = error is StoredServicesUnreadable;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: CenterMessage(
              damaged
                  ? 'Saved services can’t be read'
                  : 'Couldn’t open saved services',
              body: damaged
                  ? 'The saved list on this device is damaged. Remove it and add your services again.'
                  : 'Unlock this device and try again to reopen your saved connections.',
              action: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!damaged)
                    Btn(
                      'Try again',
                      kind: BtnKind.primary,
                      onTap: () => ref.invalidate(servicesProvider),
                    ),
                  const SizedBox(height: 8),
                  Btn(
                    'Remove saved services',
                    kind: damaged ? BtnKind.danger : BtnKind.text,
                    onTap: () => _remove(context, ref),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
  Timer? _review;
  bool _refreshing = false;
  int _linkRevision = 0;
  AppLifecycleListener? _quit;

  /// Notifications, widgets and the Live Activity refresh every minute while
  /// the app is open; the OS runs the same pass in the background on phones.
  void _startRefresher() {
    if (ref.read(demoProvider) || isFlutterTest) return;
    // Give the user time to see their data before any rating prompt.
    _review = Timer(const Duration(seconds: 30), recordUseAndMaybeAskForReview);
    WidgetsBinding.instance.addObserver(this);
    scheduleBackgroundRefresh();
    _tick();
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_refreshing || !mounted) return;
    _refreshing = true;
    try {
      await refreshInBackground(ref.read(backendProvider));
    } finally {
      _refreshing = false;
    }
  }

  void _openDownloadLink() {
    if (pendingDownloadLink.value == null || ref.read(demoProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showDownloadLink();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _showDownloadLink() async {
    final link = pendingDownloadLink.value;
    if (link == null || ref.read(demoProvider)) return;
    pendingDownloadLink.value = null;
    final revision = ++_linkRevision;
    final service = link.queryParameters['service'];
    final itemId = link.queryParameters['item'];
    final title = link.queryParameters['title'];
    final kind = MediaKind.values
        .where((kind) => kind.name == link.queryParameters['kind'])
        .firstOrNull;
    final backend = ref.read(backendProvider);

    Navigator.of(context).popUntil((route) => route.isFirst);
    shellNavKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(queueFilterProvider.notifier).set(QueueFilter.all);
    ref.read(queueServiceProvider.notifier).set('');
    ref.read(tabProvider.notifier).set(1);

    try {
      if (itemId != null && service != null) {
        final queue = await backend.queue();
        if (!mounted || revision != _linkRevision) return;
        final item = queue.items
            .where((i) => i.id == itemId && i.serviceId == service)
            .firstOrNull;
        if (item != null) {
          await QueueActions(context, ref).sheet(item);
          return;
        }
      } else if (title != null && service != null && kind != null) {
        final library = await backend.library(kind);
        if (!mounted || revision != _linkRevision) return;
        final matches = library.items.where(
          (i) => i.serviceId == service && i.title == title,
        );
        if (matches.length == 1) {
          await openPage(context, DetailPage(item: matches.single));
          return;
        }
      } else {
        return;
      }
    } catch (_) {
      if (!mounted || revision != _linkRevision) return;
    }
    toast(context, 'Couldn’t find that item. Showing the current queue.');
  }

  /// Desktop: check as the app opens and, if the user asked for it, download
  /// now and install when they quit.
  void _startUpdater() {
    if (ref.read(demoProvider) || isFlutterTest) return;
    if (!updatesSupported || !isDesktop) return;
    Future<void> fetch() async {
      final u = ref.read(updateProvider).value;
      if (u != null && (ref.read(autoUpdateProvider).value ?? false)) {
        await ref.read(desktopUpdateProvider.notifier).download(u);
      }
    }

    ref.listenManual(updateProvider, (_, _) => fetch(), fireImmediately: true);
    ref.listenManual(autoUpdateProvider, (_, _) => fetch());
    var warned = false;
    _quit = AppLifecycleListener(
      onExitRequested: () async {
        final auto = ref.read(autoUpdateProvider).value ?? false;
        if (auto && ref.read(desktopUpdateProvider).ready != null) {
          final started = await ref
              .read(desktopUpdateProvider.notifier)
              .startInstall(relaunch: false);
          // Stay open once so the reason can be read; quitting again works.
          if (!started && !warned) {
            warned = true;
            return AppExitResponse.cancel;
          }
        }
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref
        .read(foregroundProvider.notifier)
        .set(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      _tick();
      _refresh ??= Timer.periodic(const Duration(minutes: 1), (_) => _tick());
    } else {
      _refresh?.cancel();
      _refresh = null;
    }
  }

  @override
  void dispose() {
    pendingDownloadLink.removeListener(_openDownloadLink);
    _refresh?.cancel();
    _review?.cancel();
    _quit?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _startRefresher();
    _startUpdater();
    pendingDownloadLink.addListener(_openDownloadLink);
    _openDownloadLink();
    final screen = kScreenDefine;
    if (screen.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final tab = {
        'overview': 0,
        'home': 0,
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
        case 'discover':
          openPage(context, const DiscoverHomePage());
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
