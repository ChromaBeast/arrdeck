//! [`ArrDeck`]: the one object every app talks to.

use crate::{
    arr::{ArrClient, ArrQueueRecord, Flavor, Owned},
    error::ArrError,
    jellyfin::JellyfinClient,
    json::now,
    model::*,
    prowlarr::ProwlarrClient,
    qbit::QbitClient,
    sab::SabClient,
    seerr::SeerrClient,
    tvmaze::{TvMazeClient, TVMAZE},
};
use futures::future::join_all;
use std::{
    cmp::Ordering,
    collections::{HashMap, HashSet},
    future::Future,
    sync::RwLock,
};

#[derive(Clone)]
enum Service {
    Arr(ArrClient),
    Qbit(QbitClient),
    Sab(SabClient),
    Jellyfin(JellyfinClient),
    Prowlarr(ProwlarrClient),
    Seerr(SeerrClient),
}

impl Service {
    fn build(cfg: &ServiceConfig) -> Result<Self, ArrError> {
        Ok(match cfg.kind {
            ServiceKind::Sonarr => Self::Arr(ArrClient::new(cfg, Flavor::Sonarr)?),
            ServiceKind::Radarr => Self::Arr(ArrClient::new(cfg, Flavor::Radarr)?),
            ServiceKind::Lidarr => Self::Arr(ArrClient::new(cfg, Flavor::Lidarr)?),
            ServiceKind::Qbittorrent => Self::Qbit(QbitClient::new(cfg)?),
            ServiceKind::Sabnzbd => Self::Sab(SabClient::new(cfg)?),
            ServiceKind::Jellyfin => Self::Jellyfin(JellyfinClient::new(cfg)?),
            ServiceKind::Prowlarr => Self::Prowlarr(ProwlarrClient::new(cfg)?),
            ServiceKind::Jellyseerr => Self::Seerr(SeerrClient::new(cfg)?),
        })
    }

    fn id(&self) -> &str {
        match self {
            Self::Arr(c) => &c.id,
            Self::Qbit(c) => &c.id,
            Self::Sab(c) => &c.id,
            Self::Jellyfin(c) => &c.id,
            Self::Prowlarr(c) => &c.id,
            Self::Seerr(c) => &c.id,
        }
    }

    fn http(&self) -> &crate::http::Http {
        match self {
            Self::Arr(c) => c.http(),
            Self::Qbit(c) => c.http(),
            Self::Sab(c) => c.http(),
            Self::Jellyfin(c) => c.http(),
            Self::Prowlarr(c) => c.http(),
            Self::Seerr(c) => c.http(),
        }
    }

    fn name(&self) -> &str {
        match self {
            Self::Arr(c) => &c.name,
            Self::Qbit(c) => &c.name,
            Self::Sab(c) => &c.name,
            Self::Jellyfin(c) => &c.name,
            Self::Prowlarr(c) => &c.name,
            Self::Seerr(c) => &c.name,
        }
    }

    async fn version(&self) -> Result<String, ArrError> {
        match self {
            Self::Arr(c) => c.version().await,
            Self::Qbit(c) => c.version().await,
            Self::Sab(c) => c.version().await,
            Self::Jellyfin(c) => c.version().await,
            Self::Prowlarr(c) => c.version().await,
            Self::Seerr(c) => c.version().await,
        }
    }

    /// Best-effort one-liner shown after a successful connection test.
    async fn summary(&self) -> Option<String> {
        fn plural(n: usize, one: &str, many: &str) -> String {
            format!("{n} {}", if n == 1 { one } else { many })
        }
        match self {
            Self::Arr(c) => {
                let n = c.library().await.ok()?.len();
                Some(match c.flavor.media_kind() {
                    MediaKind::Series => plural(n, "series", "series"),
                    MediaKind::Movie => plural(n, "movie", "movies"),
                    MediaKind::Artist => plural(n, "artist", "artists"),
                })
            }
            Self::Qbit(_) | Self::Sab(_) => {
                let n = self.downloader_items().await.ok()?.len();
                Some(plural(n, "download", "downloads"))
            }
            Self::Jellyfin(c) => {
                let s = c.stats().await.ok()?;
                Some(format!("{} movies, {} series", s.movies, s.series))
            }
            Self::Prowlarr(c) => {
                let all = c.indexers().await.ok()?;
                let on = all.iter().filter(|i| i.enabled).count();
                Some(format!("{on} of {} indexers enabled", all.len()))
            }
            Self::Seerr(c) => {
                let n = c.requests(200).await.ok()?.0.len();
                Some(plural(n, "recent request", "recent requests"))
            }
        }
    }

    async fn downloader_items(&self) -> Result<Vec<QueueItem>, ArrError> {
        match self {
            Self::Qbit(c) => c.items().await,
            Self::Sab(c) => c.items().await,
            _ => Ok(Vec::new()),
        }
    }

    fn failure(&self, e: ArrError) -> ServiceFailure {
        failure(self.id(), self.name(), e)
    }
}

fn failure(id: &str, name: &str, e: ArrError) -> ServiceFailure {
    ServiceFailure {
        service_id: id.to_string(),
        service_name: name.to_string(),
        message: e.to_string(),
    }
}

#[derive(Default)]
struct State {
    configs: Vec<ServiceConfig>,
    services: Vec<Service>,
}

/// Holds the configured services and answers every screen's data needs.
/// Cheap to share; all methods take `&self`.
#[derive(Default)]
pub struct ArrDeck {
    state: RwLock<State>,
    /// Where Discover's TV shows come from without Jellyseerr; empty means TVmaze.
    tvmaze_base: String,
}

impl ArrDeck {
    pub fn new() -> Self {
        Self::default()
    }

    /// Points Discover's TV rows at another TVmaze-compatible server (tests use a mock).
    #[doc(hidden)]
    pub fn with_tvmaze_base(mut self, base: &str) -> Self {
        self.tvmaze_base = base.to_string();
        self
    }

    /// TV rows from TVmaze, for a Sonarr user whose other sources list no shows.
    /// Best effort: a failure leaves the rows out without reporting a broken service.
    async fn tv_rows(&self) -> Vec<DiscoverRow> {
        let base = if self.tvmaze_base.is_empty() {
            TVMAZE
        } else {
            &self.tvmaze_base
        };
        match TvMazeClient::new(base) {
            Ok(c) => c.discover_rows().await.unwrap_or_default(),
            Err(_) => Vec::new(),
        }
    }

    /// Replaces the whole service list. Fails (and keeps the old list) if any config is invalid.
    pub fn set_services(&self, configs: Vec<ServiceConfig>) -> Result<(), ArrError> {
        let mut seen = HashSet::new();
        for c in &configs {
            if c.id.trim().is_empty() || !seen.insert(c.id.clone()) {
                return Err(ArrError::config(format!(
                    "service id '{}' is empty or used twice",
                    c.id
                )));
            }
        }
        let services = configs
            .iter()
            .map(Service::build)
            .collect::<Result<Vec<_>, _>>()?;
        *self.state.write().unwrap_or_else(|e| e.into_inner()) = State { configs, services };
        Ok(())
    }

    pub fn services(&self) -> Vec<ServiceConfig> {
        self.state
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .configs
            .clone()
    }

    /// Checks a config before saving it (URL, credentials, reachability) and returns the server version.
    pub async fn test_connection(config: ServiceConfig) -> Result<ServiceInfo, ArrError> {
        let svc = Service::build(&config)?;
        let address = svc.http().resolve().await;
        let version = svc.version().await?;
        let summary = svc.summary().await;
        Ok(ServiceInfo {
            service_id: config.id,
            kind: config.kind,
            version,
            address,
            summary,
        })
    }

    /// Probes every service that has a home and a remote address, home first, and
    /// switches it to the one that answers. Call on startup, resume and refresh, and
    /// after the network changes. Single-address services are reported without a probe.
    pub async fn resolve_addresses(&self) -> Vec<ActiveAddress> {
        join_all(self.snapshot().into_iter().map(|s| async move {
            ActiveAddress {
                service_id: s.id().to_string(),
                kind: s.http().resolve().await,
            }
        }))
        .await
    }

    fn snapshot(&self) -> Vec<Service> {
        self.state
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .services
            .clone()
    }

    fn find(&self, id: &str) -> Result<Service, ArrError> {
        self.snapshot()
            .into_iter()
            .find(|s| s.id() == id)
            .ok_or_else(|| ArrError::NotFound {
                message: format!("No service with id '{id}' is configured"),
            })
    }

    fn find_arr(&self, id: &str) -> Result<ArrClient, ArrError> {
        match self.find(id)? {
            Service::Arr(a) => Ok(a),
            other => Err(ArrError::unsupported(format!(
                "{} isn't Sonarr, Radarr or Lidarr",
                other.name()
            ))),
        }
    }

    fn arrs(&self, kind: Option<MediaKind>) -> Vec<ArrClient> {
        self.snapshot()
            .into_iter()
            .filter_map(|s| match s {
                Service::Arr(a) if kind.is_none_or(|k| a.flavor.media_kind() == k) => Some(a),
                _ => None,
            })
            .collect()
    }

    fn prowlarrs(&self) -> Vec<ProwlarrClient> {
        self.snapshot()
            .into_iter()
            .filter_map(|s| match s {
                Service::Prowlarr(p) => Some(p),
                _ => None,
            })
            .collect()
    }

    fn seerrs(&self) -> Vec<SeerrClient> {
        self.snapshot()
            .into_iter()
            .filter_map(|s| match s {
                Service::Seerr(p) => Some(p),
                _ => None,
            })
            .collect()
    }

    fn find_prowlarr(&self, id: &str) -> Result<ProwlarrClient, ArrError> {
        match self.find(id)? {
            Service::Prowlarr(p) => Ok(p),
            other => Err(ArrError::unsupported(format!(
                "{} isn't Prowlarr",
                other.name()
            ))),
        }
    }

    fn find_seerr(&self, id: &str) -> Result<SeerrClient, ArrError> {
        match self.find(id)? {
            Service::Seerr(p) => Ok(p),
            other => Err(ArrError::unsupported(format!(
                "{} isn't Jellyseerr",
                other.name()
            ))),
        }
    }

    fn jellyfins(&self) -> Vec<JellyfinClient> {
        self.snapshot()
            .into_iter()
            .filter_map(|s| match s {
                Service::Jellyfin(j) => Some(j),
                _ => None,
            })
            .collect()
    }

    // -- Library ------------------------------------------------------------

    /// Everything in Sonarr / Radarr / Lidarr, optionally limited to one kind, sorted by title.
    pub async fn library(&self, kind: Option<MediaKind>) -> LibraryResponse {
        let arrs = self.arrs(kind);
        let results = join_all(arrs.iter().map(|a| a.library())).await;
        let mut items = Vec::new();
        let mut errors = Vec::new();
        for (a, r) in arrs.iter().zip(results) {
            match r {
                Ok(mut v) => items.append(&mut v),
                Err(e) => errors.push(failure(&a.id, &a.name, e)),
            }
        }
        items.sort_by(|a, b| a.sort_title.cmp(&b.sort_title));
        LibraryResponse { items, errors }
    }

    pub async fn search_missing(&self, item: &MediaItem) -> Result<(), ArrError> {
        self.find_arr(&item.service_id)?
            .search_item(item.native_id)
            .await
    }

    // -- Queue --------------------------------------------------------------

    /// One queue across every *arr and download client.
    ///
    /// Download-client jobs are matched to the *arr record that grabbed them (by
    /// torrent hash / nzo_id), so rows get real titles and posters and can be
    /// removed + blocklisted through the *arr. Seeding torrents nobody is tracking
    /// are hidden unless `include_completed` is set.
    pub async fn queue(&self, include_completed: bool) -> QueueResponse {
        let services = self.snapshot();
        let arrs: Vec<&ArrClient> = services
            .iter()
            .filter_map(|s| match s {
                Service::Arr(a) => Some(a),
                _ => None,
            })
            .collect();
        let downloaders: Vec<&Service> = services
            .iter()
            .filter(|s| matches!(s, Service::Qbit(_) | Service::Sab(_)))
            .collect();

        let (arr_results, dl_results) = futures::join!(
            join_all(arrs.iter().map(|a| a.queue())),
            join_all(downloaders.iter().map(|d| d.downloader_items())),
        );

        let mut errors = Vec::new();
        let mut records = Vec::new();
        let mut dl_items = Vec::new();
        for (a, r) in arrs.iter().zip(arr_results) {
            match r {
                Ok(mut v) => records.append(&mut v),
                Err(e) => errors.push(failure(&a.id, &a.name, e)),
            }
        }
        for (d, r) in downloaders.iter().zip(dl_results) {
            match r {
                Ok(mut v) => dl_items.append(&mut v),
                Err(e) => errors.push(d.failure(e)),
            }
        }

        let mut items = merge_queue(records, dl_items);
        if !include_completed {
            items.retain(|i| i.status != QueueStatus::Completed || i.arr_link.is_some());
        }
        items.sort_by(|a, b| {
            a.status
                .rank()
                .cmp(&b.status.rank())
                .then(
                    b.progress
                        .partial_cmp(&a.progress)
                        .unwrap_or(Ordering::Equal),
                )
                .then(a.title.cmp(&b.title))
        });
        let total_speed_bps = items.iter().filter_map(|i| i.speed_bps).sum();
        QueueResponse {
            items,
            errors,
            total_speed_bps,
        }
    }

    pub async fn pause(&self, item: &QueueItem) -> Result<(), ArrError> {
        let link = downloader_link(item)?;
        match self.find(&link.service_id)? {
            Service::Qbit(q) => q.pause(&link.native_id).await,
            Service::Sab(s) => s.pause(&link.native_id).await,
            other => Err(ArrError::unsupported(format!(
                "{} can't pause downloads",
                other.name()
            ))),
        }
    }

    pub async fn resume(&self, item: &QueueItem) -> Result<(), ArrError> {
        let link = downloader_link(item)?;
        match self.find(&link.service_id)? {
            Service::Qbit(q) => q.resume(&link.native_id).await,
            Service::Sab(s) => s.resume(&link.native_id).await,
            other => Err(ArrError::unsupported(format!(
                "{} can't resume downloads",
                other.name()
            ))),
        }
    }

    /// Removes a download. If an *arr tracks it, removal goes through the *arr
    /// (which also removes it from the client and can blocklist the release so it
    /// isn't grabbed again). Otherwise it is deleted from the download client.
    pub async fn remove(
        &self,
        item: &QueueItem,
        delete_files: bool,
        blocklist: bool,
    ) -> Result<(), ArrError> {
        if let Some(link) = &item.arr_link {
            return self
                .find_arr(&link.service_id)?
                .remove_queue(link.queue_id, blocklist)
                .await;
        }
        let link = downloader_link(item)?;
        match self.find(&link.service_id)? {
            Service::Qbit(q) => q.remove(&link.native_id, delete_files).await,
            Service::Sab(s) => s.remove(&link.native_id, delete_files).await,
            other => Err(ArrError::unsupported(format!(
                "{} can't remove downloads",
                other.name()
            ))),
        }
    }

    /// Asks the *arr that tracks a download to try importing it again.
    pub async fn retry_import(&self, item: &QueueItem) -> Result<(), ArrError> {
        let link = item.arr_link.as_ref().ok_or_else(|| {
            ArrError::unsupported("No Sonarr, Radarr or Lidarr tracks this download, so there's nothing to import it into")
        })?;
        self.find_arr(&link.service_id)?.retry_import(link).await
    }

    // -- Calendar -----------------------------------------------------------

    pub async fn calendar(&self, start: i64, end: i64) -> CalendarResponse {
        self.calendar_with(start, end, false).await
    }

    /// [`ArrDeck::calendar`], optionally with titles that aren't monitored.
    pub async fn calendar_with(&self, start: i64, end: i64, unmonitored: bool) -> CalendarResponse {
        let arrs = self.arrs(None);
        let results = join_all(arrs.iter().map(|a| a.calendar(start, end, unmonitored))).await;
        let mut entries = Vec::new();
        let mut errors = Vec::new();
        for (a, r) in arrs.iter().zip(results) {
            match r {
                Ok(mut v) => entries.append(&mut v),
                Err(e) => errors.push(failure(&a.id, &a.name, e)),
            }
        }
        entries.sort_by(|a, b| a.air_date.cmp(&b.air_date).then(a.title.cmp(&b.title)));
        CalendarResponse { entries, errors }
    }

    // -- Search & add -------------------------------------------------------

    pub async fn search(
        &self,
        service_id: &str,
        term: &str,
    ) -> Result<Vec<SearchResult>, ArrError> {
        let term = term.trim();
        if term.is_empty() {
            return Ok(Vec::new());
        }
        self.find_arr(service_id)?.lookup(term).await
    }

    pub async fn add_context(&self, service_id: &str) -> Result<AddContext, ArrError> {
        self.find_arr(service_id)?.add_context().await
    }

    pub async fn add(
        &self,
        result: &SearchResult,
        request: &AddRequest,
    ) -> Result<MediaItem, ArrError> {
        self.find_arr(&result.service_id)?
            .add(&result.payload, request)
            .await
    }

    // -- Releases & episodes ------------------------------------------------

    /// Interactive search for one episode (Sonarr), movie (Radarr) or album (Lidarr), in the *arr's order.
    pub async fn releases(
        &self,
        service_id: &str,
        target_id: i64,
    ) -> Result<Vec<Release>, ArrError> {
        self.find_arr(service_id)?.releases(target_id).await
    }

    /// Sends a release (from an *arr's interactive search or a Prowlarr search) to the download client.
    pub async fn grab(&self, release: &Release) -> Result<(), ArrError> {
        match self.find(&release.service_id)? {
            Service::Arr(a) => a.grab(release).await,
            Service::Prowlarr(p) => p.grab(release).await,
            other => Err(ArrError::unsupported(format!(
                "{} can't grab releases",
                other.name()
            ))),
        }
    }

    pub async fn episodes(
        &self,
        service_id: &str,
        series_id: i64,
    ) -> Result<Vec<Episode>, ArrError> {
        self.find_arr(service_id)?.episodes(series_id).await
    }

    // -- Jellyfin -----------------------------------------------------------

    /// Finds a movie or episode (`season`, `number`) in the first Jellyfin server that has it.
    pub async fn playback(
        &self,
        title: &str,
        year: Option<i32>,
        episode: Option<(i32, i32)>,
    ) -> Result<PlaybackInfo, ArrError> {
        let servers = self.jellyfins();
        if servers.is_empty() {
            return Err(ArrError::unsupported(
                "Add a Jellyfin server in Services to play from the app",
            ));
        }
        let mut last = None;
        for j in servers {
            match j.playback(title, year, episode).await {
                Ok(p) => return Ok(p),
                Err(e) => last = Some(e),
            }
        }
        Err(last.expect("at least one server"))
    }

    pub async fn remote_control(
        &self,
        service_id: &str,
        session_id: &str,
        command: RemoteCommand,
    ) -> Result<(), ArrError> {
        self.find_jellyfin(service_id)?
            .remote(session_id, command)
            .await
    }

    fn find_jellyfin(&self, id: &str) -> Result<JellyfinClient, ArrError> {
        match self.find(id)? {
            Service::Jellyfin(j) => Ok(j),
            other => Err(ArrError::unsupported(format!(
                "{} isn't a Jellyfin server",
                other.name()
            ))),
        }
    }

    /// Opens a Jellyfin item with a quality cap and track choices (direct play when it fits).
    pub async fn play_item(
        &self,
        service_id: &str,
        item_id: &str,
        options: &PlaybackOptions,
    ) -> Result<PlaybackInfo, ArrError> {
        self.find_jellyfin(service_id)?
            .play_item(item_id, options)
            .await
    }

    /// Start / progress / stop of local playback, so resume points and "now playing" stay current.
    pub async fn report_playback(&self, report: &PlaybackReport) -> Result<(), ArrError> {
        self.find_jellyfin(&report.service_id)?.report(report).await
    }

    /// Resume and next-up rows from every Jellyfin server.
    pub async fn continue_watching(&self) -> ContinueWatching {
        let servers = self.jellyfins();
        let (results, latest) = futures::join!(
            join_all(servers.iter().map(|j| j.continue_watching())),
            join_all(servers.iter().map(|j| j.recently_added())),
        );
        let mut resume = Vec::new();
        let mut next_up = Vec::new();
        let mut errors = Vec::new();
        let mut recent = Vec::new();
        for ((j, r), latest) in servers.iter().zip(results).zip(latest) {
            // One error per server is enough.
            match (r, latest) {
                (Err(e), _) => errors.push(failure(&j.id, &j.name, e)),
                (Ok((r, n)), latest) => {
                    resume.extend(r);
                    next_up.extend(n);
                    match latest {
                        Ok(v) => recent.extend(v),
                        Err(e) => errors.push(failure(&j.id, &j.name, e)),
                    }
                }
            }
        }
        // Newest first across servers; the dates are ISO, so they sort as text.
        recent.sort_by(|(a, _), (b, _)| b.cmp(a));
        ContinueWatching {
            resume,
            next_up,
            recently_added: recent.into_iter().map(|(_, i)| i).take(12).collect(),
            errors,
        }
    }

    /// Every movie (or show) in every Jellyfin server, with played / favourite state.
    pub async fn jellyfin_library(&self, series: bool) -> JellyfinLibrary {
        let servers = self.jellyfins();
        let results = join_all(servers.iter().map(|j| j.titles(series))).await;
        let mut items = Vec::new();
        let mut errors = Vec::new();
        for (j, r) in servers.iter().zip(results) {
            match r {
                Ok(mut v) => items.append(&mut v),
                Err(e) => errors.push(failure(&j.id, &j.name, e)),
            }
        }
        JellyfinLibrary { items, errors }
    }

    pub async fn next_episode(
        &self,
        service_id: &str,
        series_id: &str,
        item_id: &str,
    ) -> Result<Option<JellyfinItem>, ArrError> {
        self.find_jellyfin(service_id)?
            .next_episode(series_id, item_id)
            .await
    }

    /// A movie or series in the first Jellyfin server that has it, with played / favourite state.
    pub async fn jellyfin_title(
        &self,
        title: &str,
        year: Option<i32>,
        series: bool,
    ) -> Result<Option<JellyfinItem>, ArrError> {
        let mut last = None;
        for j in self.jellyfins() {
            match j.find_title(title, year, series).await {
                Ok(Some(i)) => return Ok(Some(i)),
                Ok(None) => {}
                Err(e) => last = Some(e),
            }
        }
        last.map_or(Ok(None), Err)
    }

    pub async fn set_played(
        &self,
        service_id: &str,
        item_id: &str,
        played: bool,
    ) -> Result<(), ArrError> {
        self.find_jellyfin(service_id)?
            .set_played(item_id, played)
            .await
    }

    pub async fn set_favorite(
        &self,
        service_id: &str,
        item_id: &str,
        favorite: bool,
    ) -> Result<(), ArrError> {
        self.find_jellyfin(service_id)?
            .set_favorite(item_id, favorite)
            .await
    }

    /// Audio and subtitle tracks of an item, for the remote control page.
    pub async fn item_tracks(
        &self,
        service_id: &str,
        item_id: &str,
    ) -> Result<Vec<MediaTrack>, ArrError> {
        self.find_jellyfin(service_id)?.item_tracks(item_id).await
    }

    // -- Indexers (Prowlarr) ------------------------------------------------

    /// Every indexer across Prowlarr servers, by priority then name.
    pub async fn indexers(&self) -> IndexersResponse {
        let servers = self.prowlarrs();
        let results = join_all(servers.iter().map(|p| p.indexers())).await;
        let mut indexers = Vec::new();
        let mut errors = Vec::new();
        for (p, r) in servers.iter().zip(results) {
            match r {
                Ok(mut v) => indexers.append(&mut v),
                Err(e) => errors.push(failure(&p.id, &p.name, e)),
            }
        }
        IndexersResponse { indexers, errors }
    }

    pub async fn set_indexer_enabled(
        &self,
        indexer: &Indexer,
        enabled: bool,
    ) -> Result<(), ArrError> {
        self.find_prowlarr(&indexer.service_id)?
            .set_enabled(indexer.native_id, enabled)
            .await
    }

    /// Tests every indexer in one Prowlarr.
    pub async fn test_indexers(&self, service_id: &str) -> Result<Vec<IndexerTest>, ArrError> {
        self.find_prowlarr(service_id)?.test_all().await
    }

    /// Manual search across a Prowlarr's indexers, optionally limited to Newznab
    /// `categories`. Grab results with [`ArrDeck::grab`].
    pub async fn indexer_search(
        &self,
        service_id: &str,
        term: &str,
        categories: &[i32],
        offset: u32,
    ) -> Result<Vec<Release>, ArrError> {
        let term = term.trim();
        if term.is_empty() {
            return Ok(Vec::new());
        }
        self.find_prowlarr(service_id)?
            .search(term, categories, offset)
            .await
    }

    // -- Requests (Jellyseerr) ----------------------------------------------

    /// The `take` most recent requests of every Jellyseerr server: pending first, then newest.
    pub async fn requests(&self, take: u32) -> RequestsResponse {
        let servers = self.seerrs();
        let results = join_all(servers.iter().map(|s| s.requests(take))).await;
        let mut requests = Vec::new();
        let mut has_more = false;
        let mut errors = Vec::new();
        for (s, r) in servers.iter().zip(results) {
            match r {
                Ok((mut v, more)) => {
                    requests.append(&mut v);
                    has_more |= more;
                }
                Err(e) => errors.push(failure(&s.id, &s.name, e)),
            }
        }
        requests.sort_by(|a, b| {
            (b.status == RequestStatus::Pending)
                .cmp(&(a.status == RequestStatus::Pending))
                .then(b.requested_at.cmp(&a.requested_at))
        });
        RequestsResponse {
            requests,
            has_more,
            errors,
        }
    }

    pub async fn approve_request(&self, request: &MediaRequest) -> Result<(), ArrError> {
        self.find_seerr(&request.service_id)?
            .approve(request.native_id)
            .await
    }

    pub async fn decline_request(&self, request: &MediaRequest) -> Result<(), ArrError> {
        self.find_seerr(&request.service_id)?
            .decline(request.native_id)
            .await
    }

    pub async fn delete_request(&self, request: &MediaRequest) -> Result<(), ArrError> {
        self.find_seerr(&request.service_id)?
            .delete(request.native_id)
            .await
    }

    /// Searches TMDB through a Jellyseerr server. `ratings` also looks up age ratings,
    /// which takes a call per title.
    pub async fn discover(
        &self,
        service_id: &str,
        term: &str,
        ratings: bool,
    ) -> Result<Vec<DiscoverItem>, ArrError> {
        let term = term.trim();
        if term.is_empty() {
            return Ok(Vec::new());
        }
        let seerr = self.find_seerr(service_id)?;
        let mut items = seerr.search(term).await?;
        if ratings {
            let found = seerr
                .certifications(items.iter().map(|i| (i.kind, i.tmdb_id)))
                .await;
            for i in &mut items {
                i.certification = found.get(&(i.kind, i.tmdb_id)).cloned();
            }
        }
        Ok(items)
    }

    /// What a Jellyseerr server lets the user choose when requesting.
    pub async fn request_options(&self, service_id: &str) -> Result<RequestOptions, ArrError> {
        self.find_seerr(service_id)?.request_options().await
    }

    /// Requests a movie, or a show's seasons ("first", "latest", otherwise all).
    pub async fn request_media(
        &self,
        item: &DiscoverItem,
        seasons: Option<&str>,
        is_4k: bool,
    ) -> Result<(), ArrError> {
        self.find_seerr(&item.service_id)?
            .request_media(item.kind, item.tmdb_id, seasons, is_4k)
            .await
    }

    // -- Discover -----------------------------------------------------------

    /// Rows of movies and shows to browse, each marked with where it already is.
    ///
    /// Rows come from the first Jellyseerr that answers (its TMDB-backed discover
    /// endpoints), or else from Radarr's own Discover lists. With Sonarr and no shows
    /// in those rows, TVmaze's popular and new shows are added. Every Sonarr / Radarr
    /// library and queue is checked so titles the user has, or is downloading,
    /// aren't offered again. `ratings` also looks up the age ratings Jellyseerr's lists
    /// leave out, which takes a call per title the first time.
    pub async fn discover_home(&self, ratings: bool) -> DiscoverResponse {
        let seerrs = self.seerrs();
        let arrs: Vec<ArrClient> = self
            .arrs(None)
            .into_iter()
            .filter(|a| a.flavor != Flavor::Lidarr)
            .collect();

        let seerr_rows = async {
            let mut errors = Vec::new();
            for s in &seerrs {
                match s.discover_rows().await {
                    Ok(rows) if !rows.is_empty() => return (rows, errors),
                    Ok(_) => {}
                    Err(e) => errors.push(failure(&s.id, &s.name, e)),
                }
            }
            (Vec::new(), errors)
        };
        let has_sonarr = arrs.iter().any(|a| a.flavor == Flavor::Sonarr);
        // Without Jellyseerr, only TVmaze can list shows; ask it alongside the rest.
        let early_tv = async {
            if has_sonarr && seerrs.is_empty() {
                Some(self.tv_rows().await)
            } else {
                None
            }
        };
        let ((mut rows, mut errors), owned, queues, mut tv) = futures::join!(
            seerr_rows,
            join_all(arrs.iter().map(|a| a.owned())),
            join_all(arrs.iter().map(|a| a.queue())),
            early_tv,
        );

        if rows.is_empty() {
            for a in arrs.iter().filter(|a| a.flavor == Flavor::Radarr) {
                match a.discover_rows().await {
                    Ok(r) if !r.is_empty() => {
                        rows = r;
                        break;
                    }
                    Ok(_) => {}
                    Err(e) => errors.push(failure(&a.id, &a.name, e)),
                }
            }
        }

        // Shows next to movies: when the rows so far are all movies, add TV rows after the first.
        if has_sonarr
            && !rows
                .iter()
                .flat_map(|r| &r.items)
                .any(|t| t.kind == MediaKind::Series)
        {
            let tv_rows = match tv.take() {
                Some(r) => r,
                None => self.tv_rows().await,
            };
            let at = rows.len().min(1);
            rows.splice(at..at, tv_rows);
        }

        if ratings {
            if let Some(s) = rows
                .iter()
                .flat_map(|r| &r.items)
                .find_map(|t| t.seerr_id.as_deref())
                .and_then(|id| seerrs.iter().find(|s| s.id == id))
            {
                rate(s, rows.iter_mut().flat_map(|r| &mut r.items).collect()).await;
            }
        }

        let holdings = Holdings::gather(&arrs, owned, queues, &mut errors);
        for row in &mut rows {
            for t in &mut row.items {
                holdings.mark(t);
            }
        }
        let mut seen = HashSet::new();
        errors.retain(|e| seen.insert(e.service_id.clone()));
        DiscoverResponse { rows, errors }
    }

    /// The next page of a Jellyseerr Discover row, marked like [`ArrDeck::discover_home`].
    pub async fn discover_more(
        &self,
        service_id: &str,
        row_id: &str,
        page: u32,
        ratings: bool,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        let seerr = self.find_seerr(service_id)?;
        self.marked(&seerr, seerr.discover_page(row_id, page), ratings)
            .await
    }

    /// One page of Jellyseerr's whole catalogue narrowed by `query`, marked like
    /// [`ArrDeck::discover_home`].
    pub async fn discover_browse(
        &self,
        service_id: &str,
        query: &DiscoverQuery,
        page: u32,
        ratings: bool,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        let seerr = self.find_seerr(service_id)?;
        self.marked(&seerr, seerr.browse(query, page), ratings)
            .await
    }

    /// Fills in where each of `titles` already is, and its age rating if asked.
    async fn marked(
        &self,
        seerr: &SeerrClient,
        titles: impl Future<Output = Result<Vec<DiscoverTitle>, ArrError>>,
        ratings: bool,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        let arrs: Vec<ArrClient> = self
            .arrs(None)
            .into_iter()
            .filter(|a| a.flavor != Flavor::Lidarr)
            .collect();
        let (items, owned, queues) = futures::join!(
            titles,
            join_all(arrs.iter().map(|a| a.owned())),
            join_all(arrs.iter().map(|a| a.queue())),
        );
        let mut items = items?;
        if ratings {
            rate(seerr, items.iter_mut().collect()).await;
        }
        // A dead *arr only means fewer titles are marked; the rows already say so.
        let holdings = Holdings::gather(&arrs, owned, queues, &mut Vec::new());
        for t in &mut items {
            holdings.mark(t);
        }
        Ok(items)
    }

    /// Monitored items that are missing (or below the quality cutoff) across every *arr,
    /// newest first.
    pub async fn wanted(&self, cutoff: bool) -> WantedResponse {
        let arrs = self.arrs(None);
        let results = join_all(arrs.iter().map(|a| a.wanted(cutoff))).await;
        let mut items = Vec::new();
        let mut errors = Vec::new();
        for (a, r) in arrs.iter().zip(results) {
            match r {
                Ok(mut v) => items.append(&mut v),
                Err(e) => errors.push(failure(&a.id, &a.name, e)),
            }
        }
        items.sort_by(|a, b| b.date.cmp(&a.date).then(a.title.cmp(&b.title)));
        WantedResponse { items, errors }
    }

    /// The Sonarr / Radarr lookup result for a discovered title, to add with [`ArrDeck::add`]
    /// (which also sets monitoring and starts the search).
    pub async fn discover_lookup(
        &self,
        service_id: &str,
        title: &DiscoverTitle,
    ) -> Result<SearchResult, ArrError> {
        let arr = self.find_arr(service_id)?;
        if arr.flavor.media_kind() != title.kind {
            return Err(ArrError::unsupported(format!(
                "{} can't add {}",
                arr.name,
                if title.kind == MediaKind::Movie {
                    "movies"
                } else {
                    "TV shows"
                }
            )));
        }
        let not_found = || ArrError::NotFound {
            message: format!("{} couldn't find {}", arr.name, title.title),
        };
        if arr.flavor == Flavor::Radarr {
            return arr.lookup_movie(title.tmdb_id).await?.ok_or_else(not_found);
        }
        // Sonarr looks shows up by TVDB id; Jellyseerr knows it when the listing didn't.
        let mut tvdb = title.tvdb_id;
        if tvdb.is_none() {
            if let Some(seerr) = title
                .seerr_id
                .as_deref()
                .and_then(|id| self.find_seerr(id).ok())
            {
                tvdb = seerr.tvdb_id(title.tmdb_id).await.ok().flatten();
            }
        }
        if let Some(id) = tvdb {
            if let Some(r) = arr.lookup(&format!("tvdb:{id}")).await?.into_iter().next() {
                return Ok(r);
            }
        }
        // Last resort: a title search, matched on TMDB id, or else on title and year
        // when exactly one result has both (never guess between same-named shows).
        let found = arr.lookup(&title.title).await?;
        let tmdb_of = |r: &SearchResult| {
            serde_json::from_str::<serde_json::Value>(&r.payload)
                .ok()
                .and_then(|p| p.get("tmdbId").and_then(|v| v.as_i64()))
        };
        if let Some(i) = found
            .iter()
            .position(|r| title.tmdb_id > 0 && tmdb_of(r) == Some(title.tmdb_id))
        {
            return Ok(found.into_iter().nth(i).expect("index from position"));
        }
        let mut same: Vec<SearchResult> = found
            .into_iter()
            .filter(|r| {
                title.year.is_some()
                    && r.year == title.year
                    && r.title.eq_ignore_ascii_case(&title.title)
            })
            .collect();
        match same.len() {
            1 => Ok(same.remove(0)),
            _ => Err(not_found()),
        }
    }

    // -- Activity -----------------------------------------------------------

    /// Grabs, imports and failed downloads in every *arr after `since` (Unix seconds), oldest first.
    /// Apps poll this in the background to post notifications.
    pub async fn activity(&self, since: i64) -> ActivityResponse {
        let arrs = self.arrs(None);
        let results = join_all(arrs.iter().map(|a| a.activity_since(since))).await;
        let mut events = Vec::new();
        let mut errors = Vec::new();
        for (a, r) in arrs.iter().zip(results) {
            match r {
                Ok(mut v) => events.append(&mut v),
                Err(e) => errors.push(failure(&a.id, &a.name, e)),
            }
        }
        events.sort_by(|a, b| a.at.cmp(&b.at).then(a.id.cmp(&b.id)));
        ActivityResponse { events, errors }
    }

    // -- Dashboard ----------------------------------------------------------

    pub async fn dashboard(&self) -> DashboardResponse {
        let now = now();
        let jellyfins = self.jellyfins();
        let (queue, calendar, jf_results) = futures::join!(
            self.queue(false),
            self.calendar(now - 6 * 3600, now + 14 * 86_400),
            join_all(
                jellyfins
                    .iter()
                    .map(|j| async move { futures::join!(j.now_playing(), j.stats()) })
            ),
        );

        let mut errors = queue.errors;
        errors.extend(calendar.errors);
        let mut now_playing = Vec::new();
        let mut stats = None;
        for (j, (np, st)) in jellyfins.iter().zip(jf_results) {
            match np {
                Ok(v) => now_playing.extend(v),
                Err(e) => errors.push(failure(&j.id, &j.name, e)),
            }
            match st {
                Ok(s) if stats.is_none() => stats = Some(s),
                Ok(_) => {}
                Err(e) => errors.push(failure(&j.id, &j.name, e)),
            }
        }
        // A dead service usually fails every call; report it once.
        let mut seen = HashSet::new();
        errors.retain(|e| seen.insert(e.service_id.clone()));

        DashboardResponse {
            active_downloads: queue.items.iter().filter(|i| i.status.is_active()).count() as u32,
            waiting_downloads: queue
                .items
                .iter()
                .filter(|i| matches!(i.status, QueueStatus::Queued | QueueStatus::Paused))
                .count() as u32,
            total_speed_bps: queue.total_speed_bps,
            upcoming: calendar.entries.into_iter().take(20).collect(),
            now_playing,
            stats,
            errors,
        }
    }
}

/// What the user already has, keyed by remote id, for marking discovered titles.
#[derive(Default)]
struct Holdings {
    movies: HashMap<i64, Held>,
    series_tmdb: HashMap<i64, Held>,
    series_tvdb: HashMap<i64, Held>,
}

#[derive(Clone)]
struct Held {
    library_id: String,
    state: DiscoverState,
}

impl Holdings {
    /// What every Sonarr / Radarr library and queue holds. Failures go to `errors`.
    fn gather(
        arrs: &[ArrClient],
        owned: Vec<Result<Vec<Owned>, ArrError>>,
        queues: Vec<Result<Vec<ArrQueueRecord>, ArrError>>,
        errors: &mut Vec<ServiceFailure>,
    ) -> Self {
        let mut holdings = Self::default();
        for ((a, owned), queue) in arrs.iter().zip(owned).zip(queues) {
            let downloading: HashSet<i64> = match queue {
                Ok(records) => records
                    .iter()
                    .filter_map(|r| r.item.arr_link.as_ref()?.media_id)
                    .collect(),
                Err(e) => {
                    errors.push(failure(&a.id, &a.name, e));
                    HashSet::new()
                }
            };
            match owned {
                Ok(list) => holdings.add(a, &list, &downloading),
                Err(e) => errors.push(failure(&a.id, &a.name, e)),
            }
        }
        holdings
    }

    fn add(&mut self, arr: &ArrClient, owned: &[Owned], downloading: &HashSet<i64>) {
        for o in owned {
            let held = Held {
                library_id: format!("{}:{}", arr.id, o.native_id),
                state: if downloading.contains(&o.native_id) {
                    DiscoverState::Downloading
                } else if o.has_files {
                    DiscoverState::Available
                } else {
                    DiscoverState::Wanted
                },
            };
            let (by_tmdb, by_tvdb) = match arr.flavor {
                Flavor::Radarr => (&mut self.movies, None),
                Flavor::Sonarr => (&mut self.series_tmdb, Some(&mut self.series_tvdb)),
                Flavor::Lidarr => continue,
            };
            if let Some(id) = o.tmdb_id {
                keep_best(by_tmdb, id, held.clone());
            }
            if let (Some(map), Some(id)) = (by_tvdb, o.tvdb_id) {
                keep_best(map, id, held);
            }
        }
    }

    /// Sets the title's state from Sonarr / Radarr. Titles they don't have keep the
    /// state their listing gave (requested in Jellyseerr, on the media server, ...).
    fn mark(&self, t: &mut DiscoverTitle) {
        let held = match t.kind {
            MediaKind::Movie => self.movies.get(&t.tmdb_id),
            MediaKind::Series => t
                .tvdb_id
                .and_then(|id| self.series_tvdb.get(&id))
                .or_else(|| self.series_tmdb.get(&t.tmdb_id)),
            MediaKind::Artist => None,
        };
        if let Some(h) = held {
            t.library_id = Some(h.library_id.clone());
            // Jellyseerr may know it's on the media server even when Sonarr has no files.
            if !(h.state == DiscoverState::Wanted && t.state == DiscoverState::Available) {
                t.state = h.state;
            }
        }
    }
}

/// When several *arrs have the same title, the copy that's furthest along wins
/// (downloading, then on disk, then waiting), with its own library id.
fn keep_best(map: &mut HashMap<i64, Held>, id: i64, held: Held) {
    fn rank(s: DiscoverState) -> u8 {
        match s {
            DiscoverState::Downloading => 3,
            DiscoverState::Available => 2,
            DiscoverState::Wanted => 1,
            DiscoverState::Requested | DiscoverState::Missing => 0,
        }
    }
    match map.get(&id) {
        Some(old) if rank(old.state) >= rank(held.state) => {}
        _ => {
            map.insert(id, held);
        }
    }
}

/// Fills in the age ratings `seerr` knows.
async fn rate(seerr: &SeerrClient, mut titles: Vec<&mut DiscoverTitle>) {
    let found = seerr
        .certifications(
            titles
                .iter()
                .filter(|t| t.seerr_id.is_some())
                .map(|t| (t.kind, t.tmdb_id)),
        )
        .await;
    for t in &mut titles {
        if let Some(c) = found.get(&(t.kind, t.tmdb_id)) {
            t.certification = Some(c.clone());
        }
    }
}

fn downloader_link(item: &QueueItem) -> Result<&DownloaderLink, ArrError> {
    item.downloader_link.as_ref().ok_or_else(|| {
        ArrError::unsupported("This download isn't in a connected download client, so it can't be paused or resumed here")
    })
}

/// Attaches each *arr queue record to the download-client job it refers to.
/// Unmatched *arr records (client not configured, or importing) are kept as their own rows.
fn merge_queue(records: Vec<ArrQueueRecord>, mut dl_items: Vec<QueueItem>) -> Vec<QueueItem> {
    let mut used = vec![false; records.len()];
    for item in dl_items.iter_mut() {
        let Some(native) = item.downloader_link.as_ref().map(|l| l.native_id.clone()) else {
            continue;
        };
        let found = records.iter().enumerate().find(|(i, r)| {
            !used[*i]
                && r.download_id
                    .as_deref()
                    .is_some_and(|d| d.eq_ignore_ascii_case(&native))
        });
        let Some((idx, rec)) = found else { continue };
        used[idx] = true;
        let arr = &rec.item;
        item.title = arr.title.clone();
        item.subtitle = arr.subtitle.clone();
        item.media_kind = arr.media_kind;
        item.poster_url = arr.poster_url.clone().or(item.poster_url.take());
        item.arr_link = arr.arr_link.clone();
        item.added_at = item.added_at.or(arr.added_at);
        // Once the client is done, the *arr knows better (importing, import failed, ...).
        if item.status == QueueStatus::Completed
            || matches!(
                arr.status,
                QueueStatus::Importing | QueueStatus::Failed | QueueStatus::Warning
            )
        {
            item.status = arr.status;
        }
        if arr.message.is_some() {
            item.message = arr.message.clone();
        }
    }
    dl_items.extend(
        records
            .into_iter()
            .zip(used)
            .filter(|(_, used)| !used)
            .map(|(r, _)| r.item),
    );
    dl_items
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dl(hash: &str, status: QueueStatus) -> QueueItem {
        QueueItem {
            id: format!("qb:{hash}"),
            service_id: "qb".into(),
            title: format!("Release.{hash}"),
            subtitle: None,
            release_name: Some(format!("Release.{hash}")),
            media_kind: None,
            poster_url: None,
            status,
            progress: 0.5,
            size_bytes: 100,
            remaining_bytes: 50,
            eta_seconds: Some(60),
            speed_bps: Some(1000),
            transfer_protocol: Some(TransferProtocol::Torrent),
            client_name: Some("qBittorrent".into()),
            message: None,
            added_at: None,
            arr_link: None,
            downloader_link: Some(DownloaderLink {
                service_id: "qb".into(),
                native_id: hash.into(),
            }),
        }
    }

    fn rec(id: i64, download_id: &str, title: &str, status: QueueStatus) -> ArrQueueRecord {
        let mut item = dl("unused", status);
        item.id = format!("sonarr:q{id}");
        item.service_id = "sonarr".into();
        item.title = title.into();
        item.subtitle = Some("S01E01".into());
        item.media_kind = Some(MediaKind::Series);
        item.downloader_link = None;
        item.arr_link = Some(ArrLink {
            service_id: "sonarr".into(),
            queue_id: id,
            media_id: None,
            download_id: Some(download_id.into()),
            output_path: None,
        });
        ArrQueueRecord {
            item,
            download_id: Some(download_id.into()),
        }
    }

    fn radarr(id: &str) -> ArrClient {
        ArrClient::new(
            &ServiceConfig {
                id: id.into(),
                kind: ServiceKind::Radarr,
                name: id.into(),
                base_url: "http://localhost:7878".into(),
                remote_url: None,
                api_key: Some("key".into()),
                username: None,
                password: None,
            },
            Flavor::Radarr,
        )
        .unwrap()
    }

    #[test]
    fn the_copy_furthest_along_wins_across_arrs() {
        let owned = |has_files| {
            vec![Owned {
                native_id: 7,
                tmdb_id: Some(550),
                tvdb_id: None,
                has_files,
            }]
        };
        let mut h = Holdings::default();
        h.add(&radarr("first"), &owned(false), &HashSet::new());
        h.add(&radarr("second"), &owned(true), &HashSet::new());
        h.add(&radarr("third"), &owned(false), &HashSet::new());
        let mut t = DiscoverTitle {
            kind: MediaKind::Movie,
            tmdb_id: 550,
            tvdb_id: None,
            title: "Night Owl".into(),
            year: None,
            overview: None,
            poster_url: None,
            backdrop_url: None,
            rating: None,
            genres: Vec::new(),
            certification: None,
            original_language: None,
            release_date: None,
            popularity: None,
            state: DiscoverState::Missing,
            library_id: None,
            seerr_id: None,
        };
        h.mark(&mut t);
        assert_eq!(t.state, DiscoverState::Available);
        assert_eq!(t.library_id.as_deref(), Some("second:7"));

        h.add(&radarr("fourth"), &owned(false), &HashSet::from([7]));
        h.mark(&mut t);
        assert_eq!(t.state, DiscoverState::Downloading);
        assert_eq!(t.library_id.as_deref(), Some("fourth:7"));
    }

    #[test]
    fn merges_by_hash_case_insensitively() {
        let out = merge_queue(
            vec![rec(7, "ABCDEF", "Severance", QueueStatus::Downloading)],
            vec![dl("abcdef", QueueStatus::Downloading)],
        );
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].title, "Severance");
        assert_eq!(out[0].subtitle.as_deref(), Some("S01E01"));
        assert_eq!(out[0].release_name.as_deref(), Some("Release.abcdef"));
        assert_eq!(out[0].speed_bps, Some(1000));
        assert!(out[0].arr_link.is_some() && out[0].downloader_link.is_some());
    }

    #[test]
    fn keeps_unmatched_rows_and_prefers_arr_status_after_completion() {
        let out = merge_queue(
            vec![
                rec(1, "AAA", "Matched", QueueStatus::Importing),
                rec(2, "ZZZ", "Only in Sonarr", QueueStatus::Queued),
            ],
            vec![
                dl("aaa", QueueStatus::Completed),
                dl("bbb", QueueStatus::Downloading),
            ],
        );
        assert_eq!(out.len(), 3);
        assert_eq!(out[0].status, QueueStatus::Importing);
        assert_eq!(out[1].title, "Release.bbb");
        assert_eq!(out[2].title, "Only in Sonarr");
    }
}
