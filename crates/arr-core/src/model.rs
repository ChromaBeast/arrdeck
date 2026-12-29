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
    /// Home (LAN) address, tried first, e.g. `http://192.168.1.10:8989` or
    /// `https://home.example.com/sonarr`. Configs with a single address keep it here.
    pub base_url: String,
    /// Optional remote address (e.g. Tailscale), used when `base_url` is unreachable.
    /// Absent in configs saved before this field existed.
    #[serde(default)]
    pub remote_url: Option<String>,
    /// *arr, Prowlarr, Jellyseerr, SABnzbd: API key. Jellyfin: API key or access token.
    #[serde(default)]
    pub api_key: Option<String>,
    /// qBittorrent login (leave empty if the WebUI bypasses auth for your network).
    /// Jellyfin: optional user to act as when `api_key` is an API key rather than a user token.
    #[serde(default)]
    pub username: Option<String>,
    #[serde(default)]
    pub password: Option<String>,
}

/// Which of a service's addresses is in use.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum AddressKind {
    Home,
    Remote,
}

/// The address a service is currently reached through.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ActiveAddress {
    pub service_id: String,
    pub kind: AddressKind,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ServiceInfo {
    pub service_id: String,
    pub kind: ServiceKind,
    pub version: String,
    /// Which address answered.
    pub address: AddressKind,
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
    #[serde(default)]
    pub genres: Vec<String>,
    /// Age rating as the service reports it ("PG-13", "TV-MA", ...).
    pub certification: Option<String>,
    /// English name of the original language.
    pub original_language: Option<String>,
    /// User score out of 10.
    pub rating: Option<f64>,
    pub tmdb_id: Option<i64>,
    pub tvdb_id: Option<i64>,
    /// Name of the quality profile.
    pub quality_profile: Option<String>,
    pub root_folder: Option<String>,
    /// Tag labels.
    #[serde(default)]
    pub tags: Vec<String>,
    /// Next (or else last) air date for shows, first release for movies.
    pub release_date: Option<i64>,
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
    /// Series (Sonarr), movie (Radarr) or artist (Lidarr) id, to open the item's page.
    pub media_id: Option<i64>,
    /// Download-client id (torrent hash / nzo_id) the *arr knows the download by.
    pub download_id: Option<String>,
    /// Where the finished download sits, used to retry its import.
    pub output_path: Option<String>,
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
    /// When the download was added, where the service says.
    pub added_at: Option<i64>,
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
    pub monitored: bool,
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
    #[serde(default)]
    pub genres: Vec<String>,
    pub certification: Option<String>,
    pub original_language: Option<String>,
    pub rating: Option<f64>,
    pub runtime_mins: Option<u32>,
    /// Raw status from the service ("continuing", "ended", "released", ...).
    pub status: Option<String>,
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
    /// Sonarr's monitor mode ("all", "missing", "future", "latestSeason",
    /// "firstSeason", "pilot"). Used when `monitored`; defaults to "all".
    pub monitor: Option<String>,
    /// Radarr's minimum availability ("announced", "inCinemas", "released").
    pub minimum_availability: Option<String>,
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
    /// Jellyfin item id of what is playing.
    #[serde(default)]
    pub item_id: Option<String>,
    #[serde(default)]
    pub audio_index: Option<i32>,
    #[serde(default)]
    pub subtitle_index: Option<i32>,
    /// 0-100, when the client reports it.
    #[serde(default)]
    pub volume: Option<u32>,
    #[serde(default)]
    pub muted: bool,
    /// "DirectPlay", "DirectStream" or "Transcode".
    #[serde(default)]
    pub play_method: Option<String>,
    /// General commands the client accepts ("SetVolume", "SetAudioStreamIndex", ...). Empty when unknown.
    #[serde(default)]
    pub supported_commands: Vec<String>,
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
    /// Jellyfin stream index (what PlaybackInfo and remote commands take).
    pub index: i32,
    pub kind: TrackKind,
    pub label: String,
    pub language: Option<String>,
    pub is_default: bool,
    #[serde(default)]
    pub is_forced: bool,
    /// A separate file next to the video, not inside it.
    #[serde(default)]
    pub is_external: bool,
    /// Text subtitles (SRT, ASS, WebVTT) can be loaded by URL; image ones (PGS, VobSub) can't.
    #[serde(default)]
    pub is_text: bool,
    #[serde(default)]
    pub codec: Option<String>,
    /// For embedded tracks: position among embedded tracks of the same kind (0-based), which is
    /// how the local player numbers them during direct play.
    #[serde(default)]
    pub position: Option<i32>,
    /// Subtitles only: a URL the player can load (external files, or any text subtitle when transcoding).
    #[serde(default)]
    pub url: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum PlayMethod {
    DirectPlay,
    DirectStream,
    Transcode,
}

impl PlayMethod {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::DirectPlay => "DirectPlay",
            Self::DirectStream => "DirectStream",
            Self::Transcode => "Transcode",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum SegmentKind {
    Intro,
    Recap,
    Preview,
    Outro,
    Commercial,
    Unknown,
}

/// A part of an item the server has marked (Jellyfin 10.10+ media segments).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct MediaSegment {
    pub kind: SegmentKind,
    pub start_secs: f64,
    pub end_secs: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct Chapter {
    pub name: String,
    pub start_secs: f64,
}

/// Seek-bar thumbnails: tile `n` is a `tile_width` x `tile_height` grid of thumbnails, one every `interval_ms`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct Trickplay {
    /// Thumbnail size in pixels.
    pub width: u32,
    pub height: u32,
    pub tile_width: u32,
    pub tile_height: u32,
    pub thumbnail_count: u32,
    pub interval_ms: u32,
    /// Tile image URL with `{index}` in place of the tile number.
    pub url_template: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct PlaybackInfo {
    pub service_id: String,
    pub item_id: String,
    pub title: String,
    pub subtitle: Option<String>,
    /// Direct play (`/Videos/{id}/stream?static=true`) or the server's HLS transcode URL.
    pub stream_url: String,
    pub resume_secs: u64,
    pub runtime_secs: Option<u64>,
    pub tracks: Vec<MediaTrack>,
    #[serde(default)]
    pub media_source_id: Option<String>,
    #[serde(default)]
    pub play_session_id: Option<String>,
    pub play_method: PlayMethod,
    /// Audio track in the stream (default, or the one asked for).
    #[serde(default)]
    pub audio_index: Option<i32>,
    /// Subtitle the server burned into the video, if any.
    #[serde(default)]
    pub burned_subtitle: Option<i32>,
    /// The bitrate cap this stream was asked for; `None` = original quality.
    #[serde(default)]
    pub max_bitrate: Option<u64>,
    /// Source bitrate, bits per second.
    #[serde(default)]
    pub bitrate: Option<u64>,
    /// e.g. "1080p HEVC".
    #[serde(default)]
    pub video_label: Option<String>,
    /// Episodes only.
    #[serde(default)]
    pub series_id: Option<String>,
    #[serde(default)]
    pub chapters: Vec<Chapter>,
    #[serde(default)]
    pub segments: Vec<MediaSegment>,
    #[serde(default)]
    pub trickplay: Option<Trickplay>,
}

/// How to (re)open an item: quality cap and track choices.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct PlaybackOptions {
    /// Bits per second; `None` = original quality (direct play when possible).
    pub max_bitrate: Option<u64>,
    pub audio_index: Option<i32>,
    /// Image subtitle to burn into a transcode.
    pub burn_subtitle: Option<i32>,
    pub media_source_id: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum ReportEvent {
    Start,
    Progress,
    Stopped,
}

/// Where local playback is, for the server's resume position and "now playing".
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct PlaybackReport {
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

/// A movie, series or episode as one Jellyfin user sees it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct JellyfinItem {
    pub service_id: String,
    pub item_id: String,
    /// "Movie", "Series" or "Episode".
    pub item_type: String,
    /// Series name for episodes.
    pub title: String,
    /// "S01E04 · The Fog Bell" for episodes, the year for movies.
    pub subtitle: Option<String>,
    pub year: Option<i32>,
    pub series_id: Option<String>,
    pub season: Option<i32>,
    pub number: Option<i32>,
    /// Wide image (thumb / backdrop) for rows.
    pub image_url: Option<String>,
    pub poster_url: Option<String>,
    pub runtime_secs: Option<u64>,
    pub position_secs: u64,
    pub played: bool,
    pub favorite: bool,
    /// Series only.
    pub unplayed_count: Option<u32>,
    pub tmdb_id: Option<i64>,
    pub tvdb_id: Option<i64>,
}

/// Every movie or show in Jellyfin, to match against the library.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct JellyfinLibrary {
    pub items: Vec<JellyfinItem>,
    pub errors: Vec<ServiceFailure>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct ContinueWatching {
    /// Started and not finished, most recent first.
    pub resume: Vec<JellyfinItem>,
    /// The next unwatched episode of shows in progress.
    pub next_up: Vec<JellyfinItem>,
    /// Newest movies and episodes, one per show.
    pub recently_added: Vec<JellyfinItem>,
    pub errors: Vec<ServiceFailure>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum RemoteCommand {
    PlayPause,
    Stop,
    Seek {
        position_secs: u64,
    },
    Next,
    Previous,
    /// 0-100.
    SetVolume {
        level: u32,
    },
    ToggleMute,
    SetAudio {
        index: i32,
    },
    /// -1 turns subtitles off.
    SetSubtitle {
        index: i32,
    },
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
    /// Older requests were left out; ask for a bigger `take` to get them.
    pub has_more: bool,
    pub errors: Vec<ServiceFailure>,
}

/// Which kinds a Jellyseerr takes separate 4K requests for.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct RequestOptions {
    pub movie_4k: bool,
    pub series_4k: bool,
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
    pub rating: Option<f64>,
    pub original_language: Option<String>,
    #[serde(default)]
    pub genres: Vec<String>,
    /// US age rating; only looked up when asked for.
    pub certification: Option<String>,
}

// ---------------------------------------------------------------------------
// Discover (browse titles the user doesn't have yet)
// ---------------------------------------------------------------------------

/// Where a discovered title already is in the user's stack.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
#[cfg_attr(feature = "ffi", derive(uniffi::Enum))]
pub enum DiscoverState {
    /// Not in Sonarr / Radarr and nobody has requested it.
    Missing,
    /// Requested in Jellyseerr, not (yet) in a connected Sonarr / Radarr.
    Requested,
    /// In Sonarr / Radarr with nothing on disk and nothing downloading.
    Wanted,
    /// In the Sonarr / Radarr download queue.
    Downloading,
    /// On disk, all or some of it.
    Available,
}

/// A movie or show to browse, with where it already is.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DiscoverTitle {
    /// Series or Movie.
    pub kind: MediaKind,
    pub tmdb_id: i64,
    pub tvdb_id: Option<i64>,
    pub title: String,
    pub year: Option<i32>,
    pub overview: Option<String>,
    pub poster_url: Option<String>,
    pub backdrop_url: Option<String>,
    /// User score out of 10 (TMDB's where there is one).
    pub rating: Option<f64>,
    #[serde(default)]
    pub genres: Vec<String>,
    pub certification: Option<String>,
    pub original_language: Option<String>,
    /// "YYYY-MM-DD" when known.
    pub release_date: Option<String>,
    /// TMDB's popularity number; only good for ordering.
    pub popularity: Option<f64>,
    pub state: DiscoverState,
    /// The [`MediaItem::id`] when it's already in Sonarr / Radarr.
    pub library_id: Option<String>,
    /// The Jellyseerr server that listed it, which can also take a request for it.
    pub seerr_id: Option<String>,
}

/// A filtered Discover listing. Empty or zero means "any".
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DiscoverQuery {
    /// Series or Movie.
    pub kind: MediaKind,
    /// Genre name, as in [`DiscoverTitle::genres`].
    pub genre: String,
    /// Language name, as in [`DiscoverTitle::original_language`].
    pub language: String,
    pub min_rating: u32,
    pub since_year: i32,
    /// "rating", "newest", "title", or anything else for popularity.
    pub sort: String,
}

/// One themed row ("Trending now", "Popular movies", ...).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DiscoverRow {
    pub id: String,
    pub title: String,
    pub items: Vec<DiscoverTitle>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct DiscoverResponse {
    pub rows: Vec<DiscoverRow>,
    pub errors: Vec<ServiceFailure>,
}

// ---------------------------------------------------------------------------
// Wanted
// ---------------------------------------------------------------------------

/// Something monitored that's missing, or on disk below the profile's cutoff.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct WantedItem {
    pub id: String,
    pub service_id: String,
    pub kind: MediaKind,
    /// Series, movie or artist name.
    pub title: String,
    /// "S01E04 · Episode title", album title, or the movie's year.
    pub subtitle: String,
    /// When it aired or was released.
    pub date: Option<i64>,
    pub poster_url: Option<String>,
    /// Episode, movie or album id, for [`crate::ArrDeck::releases`].
    pub target_id: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[cfg_attr(feature = "ffi", derive(uniffi::Record))]
pub struct WantedResponse {
    pub items: Vec<WantedItem>,
    pub errors: Vec<ServiceFailure>,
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
