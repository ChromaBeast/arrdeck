import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../src/rust/api/models.dart';
import 'backend.dart';
import 'content_rating.dart';
export 'backend.dart' show errorText;
import 'demo.dart';
import 'store.dart';

const _demoDefine = bool.fromEnvironment('ARRDECK_DEMO');
const _screenDefine = String.fromEnvironment('ARRDECK_SCREEN');

/// Debug builds can also take these from the environment (handy for desktop screenshots).
bool get kDemoDefine =>
    _demoDefine ||
    (kDebugMode && !kIsWeb && Platform.environment['ARRDECK_DEMO'] == '1');
String get kScreenDefine => _screenDefine.isNotEmpty
    ? _screenDefine
    : (kDebugMode && !kIsWeb
          ? Platform.environment['ARRDECK_SCREEN'] ?? ''
          : '');

class DemoMode extends Notifier<bool> {
  /// True when the user chose "Explore with demo data", so the app shows a
  /// way back out. Builds started in demo mode (screenshots) never do.
  bool chosenByUser = false;

  @override
  bool build() => kDemoDefine;

  void enable() {
    chosenByUser = true;
    state = true;
  }

  /// Leaves demo data and returns to the saved services (or the welcome page).
  void disable() {
    chosenByUser = false;
    state = false;
  }
}

final demoProvider = NotifierProvider<DemoMode, bool>(DemoMode.new);

final storeProvider = Provider<ServiceStore>((ref) => SecureServiceStore());

final backendProvider = Provider<Backend>((ref) {
  final demo = ref.watch(demoProvider);
  return demo ? DemoBackend() : RustBackend();
});

class ServicesNotifier extends AsyncNotifier<List<ServiceConfig>> {
  Future<void> _pendingWrite = Future.value();

  @override
  Future<List<ServiceConfig>> build() async {
    final demo = ref.watch(demoProvider);
    final backend = ref.watch(backendProvider);
    final list = demo ? demoServices : await ref.watch(storeProvider).load();
    try {
      await backend.setServices(list);
    } catch (_) {
      // One bad config (e.g. a URL a newer build rejects) must not lock the
      // user out: show the list so they can fix or remove it in Services.
      debugPrint('Could not load every saved service.');
    }
    await _resolve(backend, list);
    return list;
  }

  /// Picks home or remote for services that have both; only waits when one does.
  Future<void> _resolve(Backend backend, List<ServiceConfig> list) async {
    if (!list.any((s) => (s.remoteUrl ?? '').trim().isNotEmpty)) return;
    try {
      await backend.resolveAddresses();
    } catch (_) {
      debugPrint('Could not choose between home and remote addresses.');
    }
  }

  /// Forgets every saved service so the user can set the app up again.
  Future<void> reset() async {
    if (!ref.read(demoProvider)) await ref.read(storeProvider).clear();
    await ref.read(backendProvider).setServices(const []);
    state = const AsyncData([]);
  }

  Future<void> _commit(void Function(List<ServiceConfig>) change) {
    final write = _pendingWrite.then((_) async {
      final previous = state.requireValue;
      final next = [...previous];
      change(next);
      final backend = ref.read(backendProvider);
      final store = ref.read(demoProvider) ? null : ref.read(storeProvider);
      await backend.setServices(next);
      try {
        await store?.save(next);
      } catch (_) {
        await backend.setServices(previous);
        rethrow;
      }
      await _resolve(backend, next);
      state = AsyncData(next);
    });
    _pendingWrite = write.catchError((_) {});
    return write;
  }

  Future<void> upsert(ServiceConfig c) => _commit((services) {
    final i = services.indexWhere((s) => s.id == c.id);
    if (i < 0) {
      services.add(c);
    } else {
      services[i] = c;
    }
  });

  Future<void> delete(String id) =>
      _commit((services) => services.removeWhere((s) => s.id == id));
}

final servicesProvider =
    AsyncNotifierProvider<ServicesNotifier, List<ServiceConfig>>(
      ServicesNotifier.new,
    );

/// Result of checking one saved service.
class ServiceStatus {
  const ServiceStatus.ok(this.info) : error = null;
  const ServiceStatus.failed(this.error) : info = null;
  final ServiceInfo? info;
  final String? error;
}

final serviceStatusProvider =
    FutureProvider.autoDispose<Map<String, ServiceStatus>>((ref) async {
      final backend = ref.watch(backendProvider);
      final services = await ref.watch(servicesProvider.future);
      final out = <String, ServiceStatus>{};
      // Re-check which address answers, so a refresh after a network change recovers.
      if (services.any((s) => (s.remoteUrl ?? '').trim().isNotEmpty)) {
        try {
          await backend.resolveAddresses();
        } catch (_) {}
      }
      await Future.wait([
        for (final s in services)
          backend
              .testConnection(s)
              .then(
                (i) => out[s.id] = ServiceStatus.ok(i),
                onError: (Object e) =>
                    out[s.id] = ServiceStatus.failed(errorText(e)),
              ),
      ]);
      return out;
    });

/// Polls [fetch] every [every] while something is listening (screen visible).
Stream<T> _poll<T>(
  Ref ref,
  Future<T> Function() fetch, {
  Duration every = const Duration(seconds: 4),
}) {
  final out = StreamController<T>();
  Timer? timer;
  var alive = true;
  Future<void> tick() async {
    if (!alive) return;
    if (!ref.read(foregroundProvider)) {
      timer = Timer(every, tick);
      return;
    }
    try {
      final v = await fetch();
      if (alive) out.add(v);
    } catch (e, st) {
      if (alive) out.addError(e, st);
    }
    if (alive) timer = Timer(every, tick);
  }

  ref.onDispose(() {
    alive = false;
    timer?.cancel();
    out.close();
  });
  tick();
  return out.stream;
}

class Foreground extends Notifier<bool> {
  @override
  bool build() => true;
  void set(bool value) => state = value;
}

final foregroundProvider = NotifierProvider<Foreground, bool>(Foreground.new);

final queueProvider = StreamProvider.autoDispose<QueueResponse>((ref) {
  final b = ref.watch(backendProvider);
  ref.watch(servicesProvider);
  return _poll(ref, b.queue);
});

/// The queue for labelling library tiles, where a slower poll will do.
final tileQueueProvider = StreamProvider.autoDispose<QueueResponse>((ref) {
  final b = ref.watch(backendProvider);
  ref.watch(servicesProvider);
  return _poll(ref, b.queue, every: const Duration(seconds: 15));
});

/// The queue including finished and seeding downloads, for the Queue screen's
/// "Show completed".
final completedQueueProvider = StreamProvider.autoDispose<QueueResponse>((ref) {
  final b = ref.watch(backendProvider);
  ref.watch(servicesProvider);
  return _poll(ref, () => b.queue(includeCompleted: true));
});

final dashboardProvider = StreamProvider.autoDispose<DashboardResponse>((ref) {
  final b = ref.watch(backendProvider);
  ref.watch(servicesProvider);
  return _poll(ref, b.dashboard, every: const Duration(seconds: 5));
});

final libraryProvider = FutureProvider.autoDispose
    .family<LibraryResponse, MediaKind>((ref, kind) {
      ref.watch(servicesProvider);
      return ref.watch(backendProvider).library(kind);
    });

final calendarProvider = FutureProvider.autoDispose
    .family<CalendarResponse, DateTime>((ref, start) {
      ref.watch(servicesProvider);
      final unmonitored = ref.watch(calendarUnmonitoredProvider);
      return ref
          .watch(backendProvider)
          .calendar(
            start,
            start.add(const Duration(days: 7)),
            unmonitored: unmonitored,
          );
    });

class CalendarUnmonitored extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool value) => state = value;
}

/// Whether the calendar lists titles that aren't monitored too.
final calendarUnmonitoredProvider =
    NotifierProvider.autoDispose<CalendarUnmonitored, bool>(
      CalendarUnmonitored.new,
    );

/// Whether at least one service of [kind] is configured.
final hasKindProvider = Provider.autoDispose.family<bool, ServiceKind>((
  ref,
  kind,
) {
  final list = ref.watch(servicesProvider).value ?? const <ServiceConfig>[];
  return list.any((s) => s.kind == kind);
});

final indexersProvider = FutureProvider.autoDispose<IndexersResponse>((ref) {
  ref.watch(servicesProvider);
  return ref.watch(backendProvider).indexers();
});

/// Requests refresh every 30 s while visible (they change when other people ask for things).
final requestsProvider = StreamProvider.autoDispose<RequestsResponse>((ref) {
  final b = ref.watch(backendProvider);
  ref.watch(servicesProvider);
  final take = ref.watch(requestsTakeProvider);
  return _poll(
    ref,
    () => b.requests(take: take),
    every: const Duration(seconds: 30),
  );
});

/// How many requests to load; "Load older requests" raises it.
class RequestsTake extends Notifier<int> {
  @override
  int build() => 200;
  void more() => state += 200;
}

final requestsTakeProvider = NotifierProvider.autoDispose<RequestsTake, int>(
  RequestsTake.new,
);

/// Whether an age limit is on, so listings without age ratings need them looked up.
final needsRatingsProvider = Provider<bool>(
  (ref) => ref.watch(maxRatingProvider).isNotEmpty,
);

/// What Jellyfin has (true: shows, false: movies), for the library's filter.
final jellyfinLibraryProvider = FutureProvider.autoDispose
    .family<JellyfinLibrary, bool>((ref, series) {
      ref.watch(servicesProvider);
      return ref.watch(backendProvider).jellyfinLibrary(series: series);
    });

/// Discover rows. Not polled: titles change slowly, and the user can pull to refresh.
final discoverProvider = FutureProvider.autoDispose<DiscoverResponse>((ref) {
  ref.watch(servicesProvider);
  return ref
      .watch(backendProvider)
      .discoverHome(ratings: ref.watch(needsRatingsProvider));
});

/// Number of problems across services and the queue, for the sidebar.
final problemCountProvider = Provider.autoDispose<int>((ref) {
  final d = ref.watch(dashboardProvider).value;
  return d?.errors.length ?? 0;
});

class TabIndex extends Notifier<int> {
  @override
  int build() => 0;
  void set(int i) => state = i;
}

final tabProvider = NotifierProvider<TabIndex, int>(TabIndex.new);

bool get isDebug => kDebugMode;
