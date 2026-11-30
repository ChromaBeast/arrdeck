import '../src/rust/api/arr.dart' as api;
import '../src/rust/api/models.dart';

/// Everything the UI needs from the core. The real one calls Rust; tests and
/// the debug demo mode use [DemoBackend].
abstract class Backend {
  Future<void> setServices(List<ServiceConfig> services);
  Future<ServiceInfo> testConnection(ServiceConfig config);
  Future<DashboardResponse> dashboard();
  Future<LibraryResponse> library(MediaKind? kind);
  Future<void> searchMissing(MediaItem item);
  Future<QueueResponse> queue();
  Future<void> pause(QueueItem item);
  Future<void> resume(QueueItem item);
  Future<void> remove(QueueItem item, {bool blocklist = false});
  Future<CalendarResponse> calendar(DateTime start, DateTime end);
  Future<List<SearchResult>> search(String serviceId, String term);
  Future<AddContext> addContext(String serviceId);
  Future<MediaItem> add(SearchResult result, AddRequest request);
  Future<List<Release>> releases(String serviceId, int targetId);
  Future<void> grab(Release release);
  Future<List<Episode>> episodes(String serviceId, int seriesId);
  Future<PlaybackInfo> playback(
    String title,
    int? year,
    int? season,
    int? number,
  );
  Future<void> remoteControl(
    String serviceId,
    String sessionId,
    RemoteCommand command,
  );
}

int _secs(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

class RustBackend implements Backend {
  @override
  Future<void> setServices(List<ServiceConfig> s) =>
      api.setServices(services: s);
  @override
  Future<ServiceInfo> testConnection(ServiceConfig c) =>
      api.testConnection(config: c);
  @override
  Future<DashboardResponse> dashboard() => api.dashboard();
  @override
  Future<LibraryResponse> library(MediaKind? kind) => api.library_(kind: kind);
  @override
  Future<void> searchMissing(MediaItem item) => api.searchMissing(item: item);
  @override
  Future<QueueResponse> queue() => api.queue(includeCompleted: false);
  @override
  Future<void> pause(QueueItem item) => api.pause(item: item);
  @override
  Future<void> resume(QueueItem item) => api.resume(item: item);
  @override
  Future<void> remove(QueueItem item, {bool blocklist = false}) =>
      api.remove(item: item, deleteFiles: true, blocklist: blocklist);
  @override
  Future<CalendarResponse> calendar(DateTime start, DateTime end) =>
      api.calendar(start: _secs(start), end: _secs(end));
  @override
  Future<List<SearchResult>> search(String serviceId, String term) =>
      api.search(serviceId: serviceId, term: term);
  @override
  Future<AddContext> addContext(String serviceId) =>
      api.addContext(serviceId: serviceId);
  @override
  Future<MediaItem> add(SearchResult result, AddRequest request) =>
      api.add(result: result, request: request);
  @override
  Future<List<Release>> releases(String serviceId, int targetId) =>
      api.releases(serviceId: serviceId, targetId: targetId);
  @override
  Future<void> grab(Release release) => api.grab(release: release);
  @override
  Future<List<Episode>> episodes(String serviceId, int seriesId) =>
      api.episodes(serviceId: serviceId, seriesId: seriesId);
  @override
  Future<PlaybackInfo> playback(
    String title,
    int? year,
    int? season,
    int? number,
  ) => api.playback(title: title, year: year, season: season, number: number);
  @override
  Future<void> remoteControl(
    String serviceId,
    String sessionId,
    RemoteCommand command,
  ) => api.remoteControl(
    serviceId: serviceId,
    sessionId: sessionId,
    command: command,
  );
}

/// Message to show for any thrown error.
String errorText(Object e) {
  if (e is api.ApiError) return e.message;
  return e.toString().replaceFirst('Exception: ', '');
}
