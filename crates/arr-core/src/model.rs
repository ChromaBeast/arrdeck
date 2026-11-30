//! Unified data model shared by every app. All timestamps are Unix seconds (UTC).

use serde::{Deserialize, Serialize};

// ---------------------------------------------------------------------------
// Services
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum ServiceKind {
    Sonarr,
    Radarr,
    Lidarr,
    Qbittorrent,
    Sabnzbd,
    Jellyfin,
    Prowlarr,
    Jellyseerr,
}

impl ServiceKind {
    pub fn label(self) -> &'static str {
        match self {
            Self::Sonarr => "Sonarr",
            Self::Radarr => "Radarr",
            Self::Lidarr => "Lidarr",
            Self::Qbittorrent => "qBittorrent",
            Self::Sabnzbd => "SABnzbd",
            Self::Jellyfin => "Jellyfin",
            Self::Prowlarr => "Prowlarr",
            Self::Jellyseerr => "Jellyseerr",
        }
    }

    pub fn media_kind(self) -> Option<MediaKind> {
        match self {
            Self::Sonarr => Some(MediaKind::Series),
            Self::Radarr => Some(MediaKind::Movie),
            Self::Lidarr => Some(MediaKind::Artist),
            _ => None,
        }
    }
}

/// How to reach one service. Apps persist these (secrets in the Keychain / Keystore / Credential Manager).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ServiceConfig {
    /// Stable, unique id chosen by the app (e.g. a UUID).
    pub id: String,
    pub kind: ServiceKind,
    /// Display name, e.g. "Sonarr 4K".
    pub name: String,
    /// e.g. `http://192.168.1.10:8989` or `https://home.example.com/sonarr`.
    pub base_url: String,
    /// *arr, Prowlarr, Jellyseerr, SABnzbd: API key. Jellyfin: API key or access token.
    #[serde(default)]
    pub api_key: Option<String>,
    /// qBittorrent only. Leave empty if the WebUI bypasses auth for your network.
    #[serde(default)]
    pub username: Option<String>,
    #[serde(default)]
    pub password: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ServiceInfo {
    pub service_id: String,
    pub kind: ServiceKind,
    pub version: String,
    /// Short extra line for the "Connected to Sonarr 4.0.11, 58 series" message.
    pub summary: Option<String>,
}

/// One service that failed during an aggregate call. The rest of the data is still returned.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ServiceFailure {
    pub service_id: String,
    pub service_name: String,
    pub message: String,
}

// ---------------------------------------------------------------------------
// Library
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum MediaKind {
    Series,
    Movie,
    Artist,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct MediaItem {
    /// `<service_id>:<native_id>`, unique across services.
    pub id: String,
    pub service_id: String,
    /// The id inside Sonarr/Radarr/Lidarr.
    pub native_id: i64,
    pub kind: MediaKind,
    pub title: String,
    pub sort_title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub fanart_url: Option<String>,
    pub monitored: bool,
    /// Raw status from the service ("continuing", "ended", "released", ...).
    pub status: String,
    pub size_on_disk: u64,
    /// 0.0 ..= 1.0: episodes / tracks on disk, or 1.0 when a movie has its file.
    pub completion: f64,
    pub have_count: u32,
    pub total_count: u32,
    /// Network (TV) or studio (movies).
    pub network: Option<String>,
    pub added_at: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct LibraryResponse {
    pub items: Vec<MediaItem>,
    pub errors: Vec<ServiceFailure>,
}

// ---------------------------------------------------------------------------
// Queue
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum QueueStatus {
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

impl QueueStatus {
    /// Sort order for the queue screen: things that are moving first.
    pub fn rank(self) -> u8 {
        match self {
            Self::Downloading => 0,
            Self::Stalled => 1,
            Self::Checking => 2,
            Self::Importing => 3,
            Self::Warning => 4,
            Self::Failed => 5,
            Self::Queued => 6,
            Self::Paused => 7,
            Self::Completed => 8,
            Self::Unknown => 9,
        }
    }

    pub fn is_active(self) -> bool {
        matches!(
            self,
            Self::Downloading | Self::Stalled | Self::Checking | Self::Importing
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum TransferProtocol {
    Torrent,
    Usenet,
}

/// The *arr queue record behind a download. Used to remove + blocklist through the *arr.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ArrLink {
    pub service_id: String,
    pub queue_id: i64,
}

/// The download-client job behind a download. Used to pause / resume.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DownloaderLink {
    pub service_id: String,
    /// Torrent hash (qBittorrent) or nzo_id (SABnzbd).
    pub native_id: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct QueueItem {
    pub id: String,
    /// The service that produced this row (download client if matched, otherwise the *arr).
    pub service_id: String,
    /// Friendly title ("Severance"), or the release name when nothing better is known.
    pub title: String,
    /// "S02E03 · Who Is Alive?", "2024", album title, or torrent category.
    pub subtitle: Option<String>,
    pub release_name: Option<String>,
    pub media_kind: Option<MediaKind>,
    pub poster_url: Option<String>,
    pub status: QueueStatus,
    /// 0.0 ..= 1.0
    pub progress: f64,
    pub size_bytes: u64,
    pub remaining_bytes: u64,
    pub eta_seconds: Option<u64>,
    pub speed_bps: Option<u64>,
    pub transfer_protocol: Option<TransferProtocol>,
    pub client_name: Option<String>,
    /// Warning / error text worth showing.
    pub message: Option<String>,
    pub arr_link: Option<ArrLink>,
    pub downloader_link: Option<DownloaderLink>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct QueueResponse {
    pub items: Vec<QueueItem>,
    pub errors: Vec<ServiceFailure>,
    pub total_speed_bps: u64,
}

// ---------------------------------------------------------------------------
// Calendar
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct CalendarEntry {
    pub id: String,
    pub service_id: String,
    pub kind: MediaKind,
    /// Series, movie or artist name.
    pub title: String,
    /// "S01E04 · Episode title", album title, or release type for movies.
    pub subtitle: String,
    pub air_date: i64,
    pub has_file: bool,
    pub poster_url: Option<String>,
    /// Native id of the series / movie / artist in its *arr.
    pub media_id: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct CalendarResponse {
    pub entries: Vec<CalendarEntry>,
    pub errors: Vec<ServiceFailure>,
}

// ---------------------------------------------------------------------------
// Search & add
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct SearchResult {
    pub service_id: String,
    pub kind: MediaKind,
    pub title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    /// tvdbId, tmdbId or MusicBrainz id.
    pub remote_id: String,
    pub already_added: bool,
    /// The raw lookup object; sent back unchanged by [`crate::ArrDeck::add`].
    pub payload: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct Profile {
    pub id: i64,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct RootFolder {
    pub id: i64,
    pub path: String,
    pub free_space: Option<u64>,
}

/// Everything the "Add" sheet needs to offer choices.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct AddContext {
    pub quality_profiles: Vec<Profile>,
    /// Lidarr only.
    pub metadata_profiles: Vec<Profile>,
    pub root_folders: Vec<RootFolder>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct AddRequest {
    pub quality_profile_id: i64,
    /// Required for Lidarr, ignored otherwise.
    pub metadata_profile_id: Option<i64>,
    pub root_folder_path: String,
    pub monitored: bool,
    /// Start searching for releases right away.
    pub search_now: bool,
}

// ---------------------------------------------------------------------------
// Jellyfin & dashboard
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct NowPlaying {
    pub session_id: String,
    pub service_id: String,
    pub user: String,
    pub device: String,
    pub client: String,
    pub title: String,
    pub subtitle: Option<String>,
    /// Jellyfin item type: "Movie", "Episode", "Audio", ...
    pub media_type: String,
    pub position_secs: u64,
    pub runtime_secs: Option<u64>,
    pub paused: bool,
    pub image_url: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct LibraryStats {
    pub movies: u64,
    pub series: u64,
    pub episodes: u64,
    pub artists: u64,
    pub albums: u64,
    pub songs: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DashboardResponse {
    /// Downloading, stalled, checking or importing.
    pub active_downloads: u32,
    /// Queued or paused.
    pub waiting_downloads: u32,
    pub total_speed_bps: u64,
    /// Next releases (up to 20) in the coming two weeks.
    pub upcoming: Vec<CalendarEntry>,
    pub now_playing: Vec<NowPlaying>,
    /// From the first Jellyfin server, if any.
    pub stats: Option<LibraryStats>,
    pub errors: Vec<ServiceFailure>,
}

// ---------------------------------------------------------------------------
// Releases (interactive search) & episodes
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct Release {
    pub service_id: String,
    pub guid: String,
    pub indexer_id: i64,
    pub title: String,
    pub quality: String,
    pub size_bytes: u64,
    pub protocol: Option<TransferProtocol>,
    /// Torrents only.
    pub seeders: Option<u32>,
    pub age_hours: u64,
    pub indexer: String,
    pub rejected: bool,
    pub rejections: Vec<String>,
    /// The raw release object from the *arr.
    pub payload: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct Episode {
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

// ---------------------------------------------------------------------------
// Jellyfin playback & remote control
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum TrackKind {
    Audio,
    Subtitle,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct MediaTrack {
    pub index: i32,
    pub kind: TrackKind,
    pub label: String,
    pub language: Option<String>,
    pub is_default: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct PlaybackInfo {
    pub service_id: String,
    pub item_id: String,
    pub title: String,
    pub subtitle: Option<String>,
    /// Direct-play URL (`/Videos/{id}/stream?static=true&api_key=...`).
    pub stream_url: String,
    pub resume_secs: u64,
    pub runtime_secs: Option<u64>,
    pub tracks: Vec<MediaTrack>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum RemoteCommand {
    PlayPause,
    Stop,
    Seek { position_secs: u64 },
}

// ---------------------------------------------------------------------------
// Indexers (Prowlarr)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct Indexer {
    /// `<service_id>:<native_id>`.
    pub id: String,
    pub service_id: String,
    pub native_id: i64,
    pub name: String,
    pub protocol: Option<TransferProtocol>,
    pub enabled: bool,
    /// "public", "semiPrivate" or "private".
    pub privacy: String,
    pub priority: i32,
    /// Set while Prowlarr has paused the indexer after repeated failures.
    pub disabled_until: Option<i64>,
    pub last_failure: Option<i64>,
    pub queries: u32,
    pub grabs: u32,
    pub failed_queries: u32,
    pub avg_response_ms: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct IndexersResponse {
    pub indexers: Vec<Indexer>,
    pub errors: Vec<ServiceFailure>,
}

/// Result of testing one indexer.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct IndexerTest {
    /// Same as [`Indexer::id`].
    pub indexer_id: String,
    pub ok: bool,
    pub message: Option<String>,
}

// ---------------------------------------------------------------------------
// Requests (Jellyseerr / Overseerr)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum RequestStatus {
    Pending,
    Approved,
    Declined,
    Failed,
    Completed,
}

/// Where a title stands in the media server, as Jellyseerr sees it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum Availability {
    Unknown,
    /// Requested, waiting for approval.
    Pending,
    /// Approved and being downloaded.
    Processing,
    Partial,
    Available,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct MediaRequest {
    /// `<service_id>:<native_id>`.
    pub id: String,
    pub service_id: String,
    pub native_id: i64,
    /// Series or Movie.
    pub kind: MediaKind,
    pub tmdb_id: i64,
    pub title: String,
    pub year: Option<i32>,
    pub poster_url: Option<String>,
    pub status: RequestStatus,
    pub availability: Availability,
    pub requested_by: String,
    pub requested_at: Option<i64>,
    /// Requested seasons (TV only; empty for movies).
    pub seasons: Vec<i32>,
    pub is_4k: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct RequestsResponse {
    pub requests: Vec<MediaRequest>,
    pub errors: Vec<ServiceFailure>,
}

/// A movie or show found through Jellyseerr's search, ready to request.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DiscoverItem {
    pub service_id: String,
    /// Series or Movie.
    pub kind: MediaKind,
    pub tmdb_id: i64,
    pub title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub availability: Availability,
}

// ---------------------------------------------------------------------------
// Activity (for grab / import notifications)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum ActivityKind {
    Grabbed,
    Imported,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ActivityEvent {
    /// `<service_id>:h<history id>`, stable across calls.
    pub id: String,
    pub service_id: String,
    pub kind: ActivityKind,
    pub media_kind: MediaKind,
    /// Series, movie or artist name (or the release name if unknown).
    pub title: String,
    /// "S02E03 · Who Is Alive?", year, or album title.
    pub subtitle: Option<String>,
    pub quality: Option<String>,
    pub at: i64,
    pub poster_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ActivityResponse {
    /// Oldest first.
    pub events: Vec<ActivityEvent>,
    pub errors: Vec<ServiceFailure>,
}
