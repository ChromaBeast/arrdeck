//! Mirrors of `arr_core` model types so flutter_rust_bridge can generate Dart classes.
//! Generated from crates/arr-core/src/model.rs by tool/gen_mirrors.py; do not edit by hand.

#![allow(unused_imports)]
use flutter_rust_bridge::frb;

pub use arr_core::{
    ActivityEvent, ActivityKind, ActivityResponse, AddContext, AddRequest, ArrLink, Availability,
    CalendarEntry, CalendarResponse, DashboardResponse, DiscoverItem, DownloaderLink, Episode,
    Indexer, IndexerTest, IndexersResponse, LibraryResponse, LibraryStats, MediaItem, MediaKind,
    MediaRequest, MediaTrack, NowPlaying, PlaybackInfo, Profile, QueueItem, QueueResponse,
    QueueStatus, Release, RemoteCommand, RequestStatus, RequestsResponse, RootFolder, SearchResult,
    ServiceConfig, ServiceFailure, ServiceInfo, ServiceKind, TrackKind, TransferProtocol,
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
    pub api_key: Option<String>,
    pub username: Option<String>,
    pub password: Option<String>,
}

#[frb(mirror(ServiceInfo))]
pub struct _ServiceInfo {
    pub service_id: String,
    pub kind: ServiceKind,
    pub version: String,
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
}

#[frb(mirror(RemoteCommand))]
pub enum _RemoteCommand {
    PlayPause,
    Stop,
    Seek { position_secs: u64 },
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
    pub errors: Vec<ServiceFailure>,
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
