//! Async API over one global `ArrDeck`. Futures run on a dedicated tokio runtime
//! because reqwest needs one and flutter_rust_bridge's executor isn't tokio.

use super::models::*;
use arr_core::{ArrDeck, ArrError};
use flutter_rust_bridge::frb;
use std::{future::Future, sync::LazyLock};
use tokio::runtime::Runtime;

static RT: LazyLock<Runtime> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("tokio runtime")
});
static DECK: LazyLock<ArrDeck> = LazyLock::new(ArrDeck::new);

/// Thrown in Dart; `message` is written to be shown to the user as-is.
#[derive(Debug, Clone)]
pub struct ApiError {
    pub message: String,
}

impl From<ArrError> for ApiError {
    fn from(e: ArrError) -> Self {
        Self {
            message: e.to_string(),
        }
    }
}

async fn run<T, F>(fut: F) -> T
where
    T: Send + 'static,
    F: Future<Output = T> + Send + 'static,
{
    RT.spawn(fut).await.expect("task panicked")
}

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

pub fn set_services(services: Vec<ServiceConfig>) -> Result<(), ApiError> {
    Ok(DECK.set_services(services)?)
}

pub async fn test_connection(config: ServiceConfig) -> Result<ServiceInfo, ApiError> {
    Ok(run(ArrDeck::test_connection(config)).await?)
}

/// Tries each service's home address first, then its remote one, and uses whichever answers.
/// Call on startup, resume and refresh so a change of network is picked up.
pub async fn resolve_addresses() -> Vec<ActiveAddress> {
    run(DECK.resolve_addresses()).await
}

pub async fn dashboard() -> DashboardResponse {
    run(DECK.dashboard()).await
}

pub async fn library(kind: Option<MediaKind>) -> LibraryResponse {
    run(DECK.library(kind)).await
}

pub async fn search_missing(item: MediaItem) -> Result<(), ApiError> {
    Ok(run(async move { DECK.search_missing(&item).await }).await?)
}

pub async fn queue(include_completed: bool) -> QueueResponse {
    run(DECK.queue(include_completed)).await
}

pub async fn pause(item: QueueItem) -> Result<(), ApiError> {
    Ok(run(async move { DECK.pause(&item).await }).await?)
}

pub async fn resume(item: QueueItem) -> Result<(), ApiError> {
    Ok(run(async move { DECK.resume(&item).await }).await?)
}

pub async fn remove(item: QueueItem, delete_files: bool, blocklist: bool) -> Result<(), ApiError> {
    Ok(run(async move { DECK.remove(&item, delete_files, blocklist).await }).await?)
}

pub async fn retry_import(item: QueueItem) -> Result<(), ApiError> {
    Ok(run(async move { DECK.retry_import(&item).await }).await?)
}

pub async fn calendar(start: i64, end: i64, unmonitored: bool) -> CalendarResponse {
    run(DECK.calendar_with(start, end, unmonitored)).await
}

pub async fn search(service_id: String, term: String) -> Result<Vec<SearchResult>, ApiError> {
    Ok(run(async move { DECK.search(&service_id, &term).await }).await?)
}

pub async fn add_context(service_id: String) -> Result<AddContext, ApiError> {
    Ok(run(async move { DECK.add_context(&service_id).await }).await?)
}

pub async fn add(result: SearchResult, request: AddRequest) -> Result<MediaItem, ApiError> {
    Ok(run(async move { DECK.add(&result, &request).await }).await?)
}

/// Interactive search for an episode (Sonarr), movie (Radarr) or album (Lidarr) id.
pub async fn releases(service_id: String, target_id: i64) -> Result<Vec<Release>, ApiError> {
    Ok(run(async move { DECK.releases(&service_id, target_id).await }).await?)
}

pub async fn grab(release: Release) -> Result<(), ApiError> {
    Ok(run(async move { DECK.grab(&release).await }).await?)
}

pub async fn episodes(service_id: String, series_id: i64) -> Result<Vec<Episode>, ApiError> {
    Ok(run(async move { DECK.episodes(&service_id, series_id).await }).await?)
}

/// Direct-play URL for a movie, or an episode when `season` and `number` are given.
pub async fn playback(
    title: String,
    year: Option<i32>,
    season: Option<i32>,
    number: Option<i32>,
) -> Result<PlaybackInfo, ApiError> {
    let episode = season.zip(number);
    Ok(run(async move { DECK.playback(&title, year, episode).await }).await?)
}

pub async fn remote_control(
    service_id: String,
    session_id: String,
    command: RemoteCommand,
) -> Result<(), ApiError> {
    Ok(run(async move { DECK.remote_control(&service_id, &session_id, command).await }).await?)
}

/// Opens a Jellyfin item with a quality cap and track choices.
pub async fn play_item(
    service_id: String,
    item_id: String,
    options: PlaybackOptions,
) -> Result<PlaybackInfo, ApiError> {
    Ok(run(async move { DECK.play_item(&service_id, &item_id, &options).await }).await?)
}

pub async fn report_playback(report: PlaybackReport) -> Result<(), ApiError> {
    Ok(run(async move { DECK.report_playback(&report).await }).await?)
}

pub async fn continue_watching() -> ContinueWatching {
    run(DECK.continue_watching()).await
}

pub async fn next_episode(
    service_id: String,
    series_id: String,
    item_id: String,
) -> Result<Option<JellyfinItem>, ApiError> {
    Ok(run(async move { DECK.next_episode(&service_id, &series_id, &item_id).await }).await?)
}

pub async fn jellyfin_title(
    title: String,
    year: Option<i32>,
    series: bool,
) -> Result<Option<JellyfinItem>, ApiError> {
    Ok(run(async move { DECK.jellyfin_title(&title, year, series).await }).await?)
}

pub async fn set_played(service_id: String, item_id: String, played: bool) -> Result<(), ApiError> {
    Ok(run(async move { DECK.set_played(&service_id, &item_id, played).await }).await?)
}

pub async fn set_favorite(
    service_id: String,
    item_id: String,
    favorite: bool,
) -> Result<(), ApiError> {
    Ok(run(async move { DECK.set_favorite(&service_id, &item_id, favorite).await }).await?)
}

pub async fn item_tracks(service_id: String, item_id: String) -> Result<Vec<MediaTrack>, ApiError> {
    Ok(run(async move { DECK.item_tracks(&service_id, &item_id).await }).await?)
}

// -- Prowlarr ---------------------------------------------------------------

pub async fn indexers() -> IndexersResponse {
    run(DECK.indexers()).await
}

pub async fn set_indexer_enabled(indexer: Indexer, enabled: bool) -> Result<(), ApiError> {
    Ok(run(async move { DECK.set_indexer_enabled(&indexer, enabled).await }).await?)
}

pub async fn test_indexers(service_id: String) -> Result<Vec<IndexerTest>, ApiError> {
    Ok(run(async move { DECK.test_indexers(&service_id).await }).await?)
}

/// Manual search across a Prowlarr's indexers; grab results with [`grab`].
/// `categories` are Newznab ids; none means all.
pub async fn indexer_search(
    service_id: String,
    term: String,
    categories: Vec<i32>,
    offset: u32,
) -> Result<Vec<Release>, ApiError> {
    Ok(run(async move {
        DECK.indexer_search(&service_id, &term, &categories, offset)
            .await
    })
    .await?)
}

// -- Jellyseerr -------------------------------------------------------------

pub async fn requests(take: u32) -> RequestsResponse {
    run(DECK.requests(take)).await
}

pub async fn approve_request(request: MediaRequest) -> Result<(), ApiError> {
    Ok(run(async move { DECK.approve_request(&request).await }).await?)
}

pub async fn decline_request(request: MediaRequest) -> Result<(), ApiError> {
    Ok(run(async move { DECK.decline_request(&request).await }).await?)
}

pub async fn delete_request(request: MediaRequest) -> Result<(), ApiError> {
    Ok(run(async move { DECK.delete_request(&request).await }).await?)
}

/// `ratings` also looks up age ratings.
pub async fn discover(
    service_id: String,
    term: String,
    ratings: bool,
) -> Result<Vec<DiscoverItem>, ApiError> {
    Ok(run(async move { DECK.discover(&service_id, &term, ratings).await }).await?)
}

pub async fn request_options(service_id: String) -> Result<RequestOptions, ApiError> {
    Ok(run(async move { DECK.request_options(&service_id).await }).await?)
}

pub async fn request_media(
    item: DiscoverItem,
    seasons: Option<String>,
    is_4k: bool,
) -> Result<(), ApiError> {
    Ok(run(async move { DECK.request_media(&item, seasons.as_deref(), is_4k).await }).await?)
}

// -- Discover ---------------------------------------------------------------

/// Themed rows of titles to browse, each marked with where it already is.
/// `ratings` also looks up age ratings, which is slower the first time.
pub async fn discover_home(ratings: bool) -> DiscoverResponse {
    run(DECK.discover_home(ratings)).await
}

/// The Sonarr / Radarr lookup result for a discovered title; add it with [`add`].
pub async fn discover_lookup(
    service_id: String,
    title: DiscoverTitle,
) -> Result<SearchResult, ApiError> {
    Ok(run(async move { DECK.discover_lookup(&service_id, &title).await }).await?)
}

/// The next page of a Jellyseerr Discover row.
pub async fn discover_more(
    service_id: String,
    row_id: String,
    page: u32,
    ratings: bool,
) -> Result<Vec<DiscoverTitle>, ApiError> {
    Ok(run(async move {
        DECK.discover_more(&service_id, &row_id, page, ratings)
            .await
    })
    .await?)
}

/// One page of Jellyseerr's whole catalogue narrowed by `query`.
pub async fn discover_browse(
    service_id: String,
    query: DiscoverQuery,
    page: u32,
    ratings: bool,
) -> Result<Vec<DiscoverTitle>, ApiError> {
    Ok(run(async move {
        DECK.discover_browse(&service_id, &query, page, ratings)
            .await
    })
    .await?)
}

/// Every movie (or show) in Jellyfin with played / favourite state.
pub async fn jellyfin_library(series: bool) -> JellyfinLibrary {
    run(DECK.jellyfin_library(series)).await
}

/// Monitored items that are missing, or below the quality cutoff.
pub async fn wanted(cutoff: bool) -> WantedResponse {
    run(DECK.wanted(cutoff)).await
}

// -- Activity ---------------------------------------------------------------

/// Grabs, imports and failures after `since` (Unix seconds), oldest first.
pub async fn activity(since: i64) -> ActivityResponse {
    run(DECK.activity(since)).await
}
