import '../src/rust/api/arr.dart' as api;
import '../src/rust/api/models.dart';

/// Everything the UI needs from the core. The real one calls Rust; tests and
/// the debug demo mode use [DemoBackend].
abstract class Backend {
  Future<void> setServices(List<ServiceConfig> services);
  Future<ServiceInfo> testConnection(ServiceConfig config);

  /// Probes each service's home address, then its remote one, and uses whichever
  /// answers. Cheap for services with a single address.
  Future<List<ActiveAddress>> resolveAddresses();
  Future<DashboardResponse> dashboard();
  Future<LibraryResponse> library(MediaKind? kind);
  Future<void> searchMissing(MediaItem item);
  Future<QueueResponse> queue({bool includeCompleted = false});
  Future<void> pause(QueueItem item);
  Future<void> resume(QueueItem item);
  Future<void> remove(
    QueueItem item, {
    bool blocklist = false,
    bool deleteFiles = true,
  });
  Future<void> retryImport(QueueItem item);
  Future<CalendarResponse> calendar(
    DateTime start,
    DateTime end, {
    bool unmonitored = false,
  });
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

  // Jellyfin playback and per-user state
  Future<PlaybackInfo> playItem(
    String serviceId,
    String itemId,
    PlaybackOptions options,
  );
  Future<void> reportPlayback(PlaybackReport report);
  Future<ContinueWatching> continueWatching();
  Future<JellyfinItem?> nextEpisode(
    String serviceId,
    String seriesId,
    String itemId,
  );
  Future<JellyfinItem?> jellyfinTitle(
    String title,
    int? year, {
    required bool series,
  });
  Future<void> setPlayed(String serviceId, String itemId, bool played);
  Future<void> setFavorite(String serviceId, String itemId, bool favorite);
  Future<List<MediaTrack>> itemTracks(String serviceId, String itemId);

  // Prowlarr
  Future<IndexersResponse> indexers();
  Future<void> setIndexerEnabled(Indexer indexer, bool enabled);
  Future<List<IndexerTest>> testIndexers(String serviceId);
  Future<List<Release>> indexerSearch(String serviceId, String term);

  // Jellyseerr
  Future<RequestsResponse> requests();
  Future<void> approveRequest(MediaRequest request);
  Future<void> declineRequest(MediaRequest request);
  Future<void> deleteRequest(MediaRequest request);
  Future<List<DiscoverItem>> discover(String serviceId, String term);
  Future<void> requestMedia(DiscoverItem item, {String? seasons});

  // Discover
  Future<DiscoverResponse> discoverHome();
  Future<SearchResult> discoverLookup(String serviceId, DiscoverTitle title);
  Future<List<DiscoverTitle>> discoverMore(
    String serviceId,
    String rowId,
    int page,
  );
  Future<WantedResponse> wanted(bool cutoff);

  /// Grabs, imports and failures after [since], oldest first.
  Future<ActivityResponse> activity(DateTime since);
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
  Future<List<ActiveAddress>> resolveAddresses() => api.resolveAddresses();
  @override
  Future<DashboardResponse> dashboard() => api.dashboard();
  @override
  Future<LibraryResponse> library(MediaKind? kind) => api.library_(kind: kind);
  @override
  Future<void> searchMissing(MediaItem item) => api.searchMissing(item: item);
  @override
  Future<QueueResponse> queue({bool includeCompleted = false}) =>
      api.queue(includeCompleted: includeCompleted);
  @override
  Future<void> pause(QueueItem item) => api.pause(item: item);
  @override
  Future<void> resume(QueueItem item) => api.resume(item: item);
  @override
  Future<void> remove(
    QueueItem item, {
    bool blocklist = false,
    bool deleteFiles = true,
  }) => api.remove(item: item, deleteFiles: deleteFiles, blocklist: blocklist);
  @override
  Future<void> retryImport(QueueItem item) => api.retryImport(item: item);
  @override
  Future<CalendarResponse> calendar(
    DateTime start,
    DateTime end, {
    bool unmonitored = false,
  }) => api.calendar(
    start: _secs(start),
    end: _secs(end),
    unmonitored: unmonitored,
  );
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
  @override
  Future<PlaybackInfo> playItem(
    String serviceId,
    String itemId,
    PlaybackOptions options,
  ) => api.playItem(serviceId: serviceId, itemId: itemId, options: options);
  @override
  Future<void> reportPlayback(PlaybackReport report) =>
      api.reportPlayback(report: report);
  @override
  Future<ContinueWatching> continueWatching() => api.continueWatching();
  @override
  Future<JellyfinItem?> nextEpisode(
    String serviceId,
    String seriesId,
    String itemId,
  ) =>
      api.nextEpisode(serviceId: serviceId, seriesId: seriesId, itemId: itemId);
  @override
  Future<JellyfinItem?> jellyfinTitle(
    String title,
    int? year, {
    required bool series,
  }) => api.jellyfinTitle(title: title, year: year, series: series);
  @override
  Future<void> setPlayed(String serviceId, String itemId, bool played) =>
      api.setPlayed(serviceId: serviceId, itemId: itemId, played: played);
  @override
  Future<void> setFavorite(String serviceId, String itemId, bool favorite) =>
      api.setFavorite(serviceId: serviceId, itemId: itemId, favorite: favorite);
  @override
  Future<List<MediaTrack>> itemTracks(String serviceId, String itemId) =>
      api.itemTracks(serviceId: serviceId, itemId: itemId);

  @override
  Future<IndexersResponse> indexers() => api.indexers();
  @override
  Future<void> setIndexerEnabled(Indexer indexer, bool enabled) =>
      api.setIndexerEnabled(indexer: indexer, enabled: enabled);
  @override
  Future<List<IndexerTest>> testIndexers(String serviceId) =>
      api.testIndexers(serviceId: serviceId);
  @override
  Future<List<Release>> indexerSearch(String serviceId, String term) =>
      api.indexerSearch(serviceId: serviceId, term: term);

  @override
  Future<RequestsResponse> requests() => api.requests();
  @override
  Future<void> approveRequest(MediaRequest request) =>
      api.approveRequest(request: request);
  @override
  Future<void> declineRequest(MediaRequest request) =>
      api.declineRequest(request: request);
  @override
  Future<void> deleteRequest(MediaRequest request) =>
      api.deleteRequest(request: request);
  @override
  Future<List<DiscoverItem>> discover(String serviceId, String term) =>
      api.discover(serviceId: serviceId, term: term);
  @override
  Future<void> requestMedia(DiscoverItem item, {String? seasons}) =>
      api.requestMedia(item: item, seasons: seasons);

  @override
  Future<DiscoverResponse> discoverHome() => api.discoverHome();
  @override
  Future<SearchResult> discoverLookup(String serviceId, DiscoverTitle title) =>
      api.discoverLookup(serviceId: serviceId, title: title);
  @override
  Future<List<DiscoverTitle>> discoverMore(
    String serviceId,
    String rowId,
    int page,
  ) => api.discoverMore(serviceId: serviceId, rowId: rowId, page: page);
  @override
  Future<WantedResponse> wanted(bool cutoff) => api.wanted(cutoff: cutoff);

  @override
  Future<ActivityResponse> activity(DateTime since) =>
      api.activity(since: _secs(since));
}

/// Message to show for any thrown error.
String errorText(Object e) {
  if (e is api.ApiError) return e.message;
  return e.toString().replaceFirst('Exception: ', '');
}
