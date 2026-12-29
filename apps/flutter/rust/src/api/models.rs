//! Mirrors of `arr_core` model types so flutter_rust_bridge can generate Dart classes.
//! Generated from crates/arr-core/src/model.rs by tool/gen_mirrors.py; do not edit by hand.

#![allow(unused_imports)]
use flutter_rust_bridge::frb;

pub use arr_core::{
    ActiveAddress, ActivityEvent, ActivityKind, ActivityResponse, AddContext, AddRequest,
    AddressKind, ArrLink, Availability, CalendarEntry, CalendarResponse, Chapter, ContinueWatching,
    DashboardResponse, DiscoverItem, DiscoverQuery, DiscoverResponse, DiscoverRow, DiscoverState,
    DiscoverTitle, DownloaderLink, Episode, Indexer, IndexerTest, IndexersResponse, JellyfinItem,
    JellyfinLibrary, LibraryResponse, LibraryStats, MediaItem, MediaKind, MediaRequest,
    MediaSegment, MediaTrack, NowPlaying, PlayMethod, PlaybackInfo, PlaybackOptions,
    PlaybackReport, Profile, QueueItem, QueueResponse, QueueStatus, Release, RemoteCommand,
    ReportEvent, RequestOptions, RequestStatus, RequestsResponse, RootFolder, SearchResult,
    SegmentKind, ServiceConfig, ServiceFailure, ServiceInfo, ServiceKind, TrackKind,
    TransferProtocol, Trickplay, WantedItem, WantedResponse,
};

#[frb(mirror(ServiceKind))]
pub enum _ServiceKind {
    Sonarr,
    Radarr,
    Lidarr,
    Qbittorrent,
    Sabnzbd,
    Jellyfin,
    Prowlarr,
    Jellyseerr,
}

#[frb(mirror(ServiceConfig))]
pub struct _ServiceConfig {
    pub id: String,
    pub kind: ServiceKind,
    pub name: String,
    pub base_url: String,
    pub remote_url: Option<String>,
    pub api_key: Option<String>,
    pub username: Option<String>,
    pub password: Option<String>,
}

#[frb(mirror(AddressKind))]
pub enum _AddressKind {
    Home,
    Remote,
}

#[frb(mirror(ActiveAddress))]
pub struct _ActiveAddress {
    pub service_id: String,
    pub kind: AddressKind,
}

#[frb(mirror(ServiceInfo))]
pub struct _ServiceInfo {
    pub service_id: String,
    pub kind: ServiceKind,
    pub version: String,
    pub address: AddressKind,
    pub summary: Option<String>,
}

#[frb(mirror(ServiceFailure))]
pub struct _ServiceFailure {
    pub service_id: String,
    pub service_name: String,
    pub message: String,
}

#[frb(mirror(MediaKind))]
pub enum _MediaKind {
    Series,
    Movie,
    Artist,
}

#[frb(mirror(MediaItem))]
pub struct _MediaItem {
    pub id: String,
    pub service_id: String,
    pub native_id: i64,
    pub kind: MediaKind,
    pub title: String,
    pub sort_title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub fanart_url: Option<String>,
    pub monitored: bool,
    pub status: String,
    pub size_on_disk: u64,
    pub completion: f64,
    pub have_count: u32,
    pub total_count: u32,
    pub network: Option<String>,
    pub added_at: Option<i64>,
    pub genres: Vec<String>,
    pub certification: Option<String>,
    pub original_language: Option<String>,
    pub rating: Option<f64>,
    pub tmdb_id: Option<i64>,
    pub tvdb_id: Option<i64>,
    pub quality_profile: Option<String>,
    pub root_folder: Option<String>,
    pub tags: Vec<String>,
    pub release_date: Option<i64>,
}

#[frb(mirror(LibraryResponse))]
pub struct _LibraryResponse {
    pub items: Vec<MediaItem>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(QueueStatus))]
pub enum _QueueStatus {
    Downloading,
    Stalled,
    Checking,
    Importing,
    Warning,
    Failed,
    Queued,
    Paused,
    Completed,
    Unknown,
}

#[frb(mirror(TransferProtocol))]
pub enum _TransferProtocol {
    Torrent,
    Usenet,
}

#[frb(mirror(ArrLink))]
pub struct _ArrLink {
    pub service_id: String,
    pub queue_id: i64,
    pub media_id: Option<i64>,
    pub download_id: Option<String>,
    pub output_path: Option<String>,
}

#[frb(mirror(DownloaderLink))]
pub struct _DownloaderLink {
    pub service_id: String,
    pub native_id: String,
}

#[frb(mirror(QueueItem))]
pub struct _QueueItem {
    pub id: String,
    pub service_id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub release_name: Option<String>,
    pub media_kind: Option<MediaKind>,
    pub poster_url: Option<String>,
    pub status: QueueStatus,
    pub progress: f64,
    pub size_bytes: u64,
    pub remaining_bytes: u64,
    pub eta_seconds: Option<u64>,
    pub speed_bps: Option<u64>,
    pub transfer_protocol: Option<TransferProtocol>,
    pub client_name: Option<String>,
    pub message: Option<String>,
    pub added_at: Option<i64>,
    pub arr_link: Option<ArrLink>,
    pub downloader_link: Option<DownloaderLink>,
}

#[frb(mirror(QueueResponse))]
pub struct _QueueResponse {
    pub items: Vec<QueueItem>,
    pub errors: Vec<ServiceFailure>,
    pub total_speed_bps: u64,
}

#[frb(mirror(CalendarEntry))]
pub struct _CalendarEntry {
    pub id: String,
    pub service_id: String,
    pub kind: MediaKind,
    pub title: String,
    pub subtitle: String,
    pub air_date: i64,
    pub has_file: bool,
    pub poster_url: Option<String>,
    pub media_id: Option<i64>,
    pub monitored: bool,
}

#[frb(mirror(CalendarResponse))]
pub struct _CalendarResponse {
    pub entries: Vec<CalendarEntry>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(SearchResult))]
pub struct _SearchResult {
    pub service_id: String,
    pub kind: MediaKind,
    pub title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub remote_id: String,
    pub already_added: bool,
    pub genres: Vec<String>,
    pub certification: Option<String>,
    pub original_language: Option<String>,
    pub rating: Option<f64>,
    pub runtime_mins: Option<u32>,
    pub status: Option<String>,
    pub payload: String,
}

#[frb(mirror(Profile))]
pub struct _Profile {
    pub id: i64,
    pub name: String,
}

#[frb(mirror(RootFolder))]
pub struct _RootFolder {
    pub id: i64,
    pub path: String,
    pub free_space: Option<u64>,
}

#[frb(mirror(AddContext))]
pub struct _AddContext {
    pub quality_profiles: Vec<Profile>,
    pub metadata_profiles: Vec<Profile>,
    pub root_folders: Vec<RootFolder>,
}

#[frb(mirror(AddRequest))]
pub struct _AddRequest {
    pub quality_profile_id: i64,
    pub metadata_profile_id: Option<i64>,
    pub root_folder_path: String,
    pub monitored: bool,
    pub search_now: bool,
    pub monitor: Option<String>,
    pub minimum_availability: Option<String>,
}

#[frb(mirror(NowPlaying))]
pub struct _NowPlaying {
    pub session_id: String,
    pub service_id: String,
    pub user: String,
    pub device: String,
    pub client: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub media_type: String,
    pub position_secs: u64,
    pub runtime_secs: Option<u64>,
    pub paused: bool,
    pub image_url: Option<String>,
    pub item_id: Option<String>,
    pub audio_index: Option<i32>,
    pub subtitle_index: Option<i32>,
    pub volume: Option<u32>,
    pub muted: bool,
    pub play_method: Option<String>,
    pub supported_commands: Vec<String>,
}

#[frb(mirror(LibraryStats))]
pub struct _LibraryStats {
    pub movies: u64,
    pub series: u64,
    pub episodes: u64,
    pub artists: u64,
    pub albums: u64,
    pub songs: u64,
}

#[frb(mirror(DashboardResponse))]
pub struct _DashboardResponse {
    pub active_downloads: u32,
    pub waiting_downloads: u32,
    pub total_speed_bps: u64,
    pub upcoming: Vec<CalendarEntry>,
    pub now_playing: Vec<NowPlaying>,
    pub stats: Option<LibraryStats>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(Release))]
pub struct _Release {
    pub service_id: String,
    pub guid: String,
    pub indexer_id: i64,
    pub title: String,
    pub quality: String,
    pub size_bytes: u64,
    pub protocol: Option<TransferProtocol>,
    pub seeders: Option<u32>,
    pub age_hours: u64,
    pub indexer: String,
    pub rejected: bool,
    pub rejections: Vec<String>,
    pub payload: String,
}

#[frb(mirror(Episode))]
pub struct _Episode {
    pub id: i64,
    pub service_id: String,
    pub series_id: i64,
    pub season: i32,
    pub number: i32,
    pub title: String,
    pub air_date: Option<i64>,
    pub has_file: bool,
    pub monitored: bool,
}

#[frb(mirror(TrackKind))]
pub enum _TrackKind {
    Audio,
    Subtitle,
}

#[frb(mirror(MediaTrack))]
pub struct _MediaTrack {
    pub index: i32,
    pub kind: TrackKind,
    pub label: String,
    pub language: Option<String>,
    pub is_default: bool,
    pub is_forced: bool,
    pub is_external: bool,
    pub is_text: bool,
    pub codec: Option<String>,
    pub position: Option<i32>,
    pub url: Option<String>,
}

#[frb(mirror(PlayMethod))]
pub enum _PlayMethod {
    DirectPlay,
    DirectStream,
    Transcode,
}

#[frb(mirror(SegmentKind))]
pub enum _SegmentKind {
    Intro,
    Recap,
    Preview,
    Outro,
    Commercial,
    Unknown,
}

#[frb(mirror(MediaSegment))]
pub struct _MediaSegment {
    pub kind: SegmentKind,
    pub start_secs: f64,
    pub end_secs: f64,
}

#[frb(mirror(Chapter))]
pub struct _Chapter {
    pub name: String,
    pub start_secs: f64,
}

#[frb(mirror(Trickplay))]
pub struct _Trickplay {
    pub width: u32,
    pub height: u32,
    pub tile_width: u32,
    pub tile_height: u32,
    pub thumbnail_count: u32,
    pub interval_ms: u32,
    pub url_template: String,
}

#[frb(mirror(PlaybackInfo))]
pub struct _PlaybackInfo {
    pub service_id: String,
    pub item_id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub stream_url: String,
    pub resume_secs: u64,
    pub runtime_secs: Option<u64>,
    pub tracks: Vec<MediaTrack>,
    pub media_source_id: Option<String>,
    pub play_session_id: Option<String>,
    pub play_method: PlayMethod,
    pub audio_index: Option<i32>,
    pub burned_subtitle: Option<i32>,
    pub max_bitrate: Option<u64>,
    pub bitrate: Option<u64>,
    pub video_label: Option<String>,
    pub series_id: Option<String>,
    pub chapters: Vec<Chapter>,
    pub segments: Vec<MediaSegment>,
    pub trickplay: Option<Trickplay>,
}

#[frb(mirror(PlaybackOptions))]
pub struct _PlaybackOptions {
    pub max_bitrate: Option<u64>,
    pub audio_index: Option<i32>,
    pub burn_subtitle: Option<i32>,
    pub media_source_id: Option<String>,
}

#[frb(mirror(ReportEvent))]
pub enum _ReportEvent {
    Start,
    Progress,
    Stopped,
}

#[frb(mirror(PlaybackReport))]
pub struct _PlaybackReport {
    pub event: ReportEvent,
    pub service_id: String,
    pub item_id: String,
    pub media_source_id: Option<String>,
    pub play_session_id: Option<String>,
    pub play_method: PlayMethod,
    pub position_secs: f64,
    pub runtime_secs: Option<u64>,
    pub paused: bool,
    pub audio_index: Option<i32>,
    pub subtitle_index: Option<i32>,
}

#[frb(mirror(JellyfinItem))]
pub struct _JellyfinItem {
    pub service_id: String,
    pub item_id: String,
    pub item_type: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub year: Option<i32>,
    pub series_id: Option<String>,
    pub season: Option<i32>,
    pub number: Option<i32>,
    pub image_url: Option<String>,
    pub poster_url: Option<String>,
    pub runtime_secs: Option<u64>,
    pub position_secs: u64,
    pub played: bool,
    pub favorite: bool,
    pub unplayed_count: Option<u32>,
    pub tmdb_id: Option<i64>,
    pub tvdb_id: Option<i64>,
}

#[frb(mirror(JellyfinLibrary))]
pub struct _JellyfinLibrary {
    pub items: Vec<JellyfinItem>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(ContinueWatching))]
pub struct _ContinueWatching {
    pub resume: Vec<JellyfinItem>,
    pub next_up: Vec<JellyfinItem>,
    pub recently_added: Vec<JellyfinItem>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(RemoteCommand))]
pub enum _RemoteCommand {
    PlayPause,
    Stop,
    Seek { position_secs: u64 },
    Next,
    Previous,
    SetVolume { level: u32 },
    ToggleMute,
    SetAudio { index: i32 },
    SetSubtitle { index: i32 },
}

#[frb(mirror(Indexer))]
pub struct _Indexer {
    pub id: String,
    pub service_id: String,
    pub native_id: i64,
    pub name: String,
    pub protocol: Option<TransferProtocol>,
    pub enabled: bool,
    pub privacy: String,
    pub priority: i32,
    pub disabled_until: Option<i64>,
    pub last_failure: Option<i64>,
    pub queries: u32,
    pub grabs: u32,
    pub failed_queries: u32,
    pub avg_response_ms: Option<u32>,
}

#[frb(mirror(IndexersResponse))]
pub struct _IndexersResponse {
    pub indexers: Vec<Indexer>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(IndexerTest))]
pub struct _IndexerTest {
    pub indexer_id: String,
    pub ok: bool,
    pub message: Option<String>,
}

#[frb(mirror(RequestStatus))]
pub enum _RequestStatus {
    Pending,
    Approved,
    Declined,
    Failed,
    Completed,
}

#[frb(mirror(Availability))]
pub enum _Availability {
    Unknown,
    Pending,
    Processing,
    Partial,
    Available,
}

#[frb(mirror(MediaRequest))]
pub struct _MediaRequest {
    pub id: String,
    pub service_id: String,
    pub native_id: i64,
    pub kind: MediaKind,
    pub tmdb_id: i64,
    pub title: String,
    pub year: Option<i32>,
    pub poster_url: Option<String>,
    pub status: RequestStatus,
    pub availability: Availability,
    pub requested_by: String,
    pub requested_at: Option<i64>,
    pub seasons: Vec<i32>,
    pub is_4k: bool,
}

#[frb(mirror(RequestsResponse))]
pub struct _RequestsResponse {
    pub requests: Vec<MediaRequest>,
    pub has_more: bool,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(RequestOptions))]
pub struct _RequestOptions {
    pub movie_4k: bool,
    pub series_4k: bool,
}

#[frb(mirror(DiscoverItem))]
pub struct _DiscoverItem {
    pub service_id: String,
    pub kind: MediaKind,
    pub tmdb_id: i64,
    pub title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub availability: Availability,
    pub rating: Option<f64>,
    pub original_language: Option<String>,
    pub genres: Vec<String>,
    pub certification: Option<String>,
}

#[frb(mirror(DiscoverState))]
pub enum _DiscoverState {
    Missing,
    Requested,
    Wanted,
    Downloading,
    Available,
}

#[frb(mirror(DiscoverTitle))]
pub struct _DiscoverTitle {
    pub kind: MediaKind,
    pub tmdb_id: i64,
    pub tvdb_id: Option<i64>,
    pub title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub backdrop_url: Option<String>,
    pub rating: Option<f64>,
    pub genres: Vec<String>,
    pub certification: Option<String>,
    pub original_language: Option<String>,
    pub release_date: Option<String>,
    pub popularity: Option<f64>,
    pub state: DiscoverState,
    pub library_id: Option<String>,
    pub seerr_id: Option<String>,
}

#[frb(mirror(DiscoverQuery))]
pub struct _DiscoverQuery {
    pub kind: MediaKind,
    pub genre: String,
    pub language: String,
    pub min_rating: u32,
    pub since_year: i32,
    pub sort: String,
}

#[frb(mirror(DiscoverRow))]
pub struct _DiscoverRow {
    pub id: String,
    pub title: String,
    pub items: Vec<DiscoverTitle>,
}

#[frb(mirror(DiscoverResponse))]
pub struct _DiscoverResponse {
    pub rows: Vec<DiscoverRow>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(WantedItem))]
pub struct _WantedItem {
    pub id: String,
    pub service_id: String,
    pub kind: MediaKind,
    pub title: String,
    pub subtitle: String,
    pub date: Option<i64>,
    pub poster_url: Option<String>,
    pub target_id: i64,
}

#[frb(mirror(WantedResponse))]
pub struct _WantedResponse {
    pub items: Vec<WantedItem>,
    pub errors: Vec<ServiceFailure>,
}

#[frb(mirror(ActivityKind))]
pub enum _ActivityKind {
    Grabbed,
    Imported,
    Failed,
}

#[frb(mirror(ActivityEvent))]
pub struct _ActivityEvent {
    pub id: String,
    pub service_id: String,
    pub kind: ActivityKind,
    pub media_kind: MediaKind,
    pub title: String,
    pub subtitle: Option<String>,
    pub quality: Option<String>,
    pub at: i64,
    pub poster_url: Option<String>,
}

#[frb(mirror(ActivityResponse))]
pub struct _ActivityResponse {
    pub events: Vec<ActivityEvent>,
    pub errors: Vec<ServiceFailure>,
}
