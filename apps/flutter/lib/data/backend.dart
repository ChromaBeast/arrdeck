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

  /// Every movie (or show) in Jellyfin with played / favourite state.
  Future<JellyfinLibrary> jellyfinLibrary({required bool series});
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

  /// [categories] are Newznab ids; none means all.
  Future<List<Release>> indexerSearch(
    String serviceId,
    String term, {
    List<int> categories = const [],
    int offset = 0,
  });

  // Jellyseerr
  /// The [take] most recent requests of each server.
  Future<RequestsResponse> requests({int take = 200});
  Future<void> approveRequest(MediaRequest request);
  Future<void> declineRequest(MediaRequest request);
  Future<void> deleteRequest(MediaRequest request);
  Future<List<DiscoverItem>> discover(
    String serviceId,
    String term, {
    bool ratings = false,
  });
  Future<RequestOptions> requestOptions(String serviceId);
  Future<void> requestMedia(
    DiscoverItem item, {
    String? seasons,
    bool is4K = false,
  });

  // Discover. `ratings` also looks up age ratings, which Jellyseerr's lists omit.
  Future<DiscoverResponse> discoverHome({bool ratings = false});
  Future<SearchResult> discoverLookup(String serviceId, DiscoverTitle title);
  Future<List<DiscoverTitle>> discoverMore(
    String serviceId,
    String rowId,
    int page, {
    bool ratings = false,
  });

  /// One page of Jellyseerr's whole catalogue narrowed by [query].
  Future<List<DiscoverTitle>> discoverBrowse(
    String serviceId,
    DiscoverQuery query,
    int page, {
    bool ratings = false,
  });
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
  Future<JellyfinLibrary> jellyfinLibrary({required bool series}) =>
      api.jellyfinLibrary(series: series);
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
  Future<List<Release>> indexerSearch(
    String serviceId,
    String term, {
    List<int> categories = const [],
    int offset = 0,
  }) => api.indexerSearch(
    serviceId: serviceId,
    term: term,
    categories: categories,
    offset: offset,
  );

  @override
  Future<RequestsResponse> requests({int take = 200}) =>
      api.requests(take: take);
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
  Future<List<DiscoverItem>> discover(
    String serviceId,
    String term, {
    bool ratings = false,
  }) => api.discover(serviceId: serviceId, term: term, ratings: ratings);
  @override
  Future<RequestOptions> requestOptions(String serviceId) =>
      api.requestOptions(serviceId: serviceId);
  @override
  Future<void> requestMedia(
    DiscoverItem item, {
    String? seasons,
    bool is4K = false,
  }) => api.requestMedia(item: item, seasons: seasons, is4K: is4K);

  @override
  Future<DiscoverResponse> discoverHome({bool ratings = false}) =>
      api.discoverHome(ratings: ratings);
  @override
  Future<SearchResult> discoverLookup(String serviceId, DiscoverTitle title) =>
      api.discoverLookup(serviceId: serviceId, title: title);
  @override
  Future<List<DiscoverTitle>> discoverMore(
    String serviceId,
    String rowId,
    int page, {
    bool ratings = false,
  }) => api.discoverMore(
    serviceId: serviceId,
    rowId: rowId,
    page: page,
    ratings: ratings,
  );
  @override
  Future<List<DiscoverTitle>> discoverBrowse(
    String serviceId,
    DiscoverQuery query,
    int page, {
    bool ratings = false,
  }) => api.discoverBrowse(
    serviceId: serviceId,
    query: query,
    page: page,
    ratings: ratings,
  );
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
