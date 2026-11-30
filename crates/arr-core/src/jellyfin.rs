//! Jellyfin: server stats and who is watching / listening right now.

use crate::{error::ArrError, http::Http, json::*, model::*};
use reqwest::{Method, RequestBuilder};
use serde_json::Value;

const TICKS_PER_SECOND: u64 = 10_000_000;

#[derive(Clone)]
pub(crate) struct JellyfinClient {
    pub id: String,
    pub name: String,
    http: Http,
    token: String,
}

impl JellyfinClient {
    pub fn new(cfg: &ServiceConfig) -> Result<Self, ArrError> {
        let token = cfg
            .api_key
            .as_deref()
            .map(str::trim)
            .filter(|k| !k.is_empty())
            .ok_or_else(|| ArrError::config(format!("{} needs an API key", cfg.name)))?
            .to_string();
        Ok(Self {
            id: cfg.id.clone(),
            name: cfg.name.clone(),
            http: Http::new(&cfg.base_url, &cfg.name, false)?,
            token,
        })
    }

    fn req(&self, method: Method, path: &str) -> RequestBuilder {
        let auth = format!(
            "MediaBrowser Client=\"ArrDeck\", Device=\"ArrDeck\", DeviceId=\"arrdeck-{}\", Version=\"{}\", Token=\"{}\"",
            self.id,
            env!("CARGO_PKG_VERSION"),
            self.token
        );
        self.http
            .request(method, path)
            .header("Authorization", auth)
    }

    pub async fn version(&self) -> Result<String, ArrError> {
        let v = self
            .http
            .json(self.req(Method::GET, "/System/Info"))
            .await?;
        Ok(str_of(&v, "Version").unwrap_or_else(|| "unknown".into()))
    }

    pub async fn stats(&self) -> Result<LibraryStats, ArrError> {
        let v = self
            .http
            .json(self.req(Method::GET, "/Items/Counts"))
            .await?;
        let n = |k: &str| uint(&v, k).unwrap_or(0);
        Ok(LibraryStats {
            movies: n("MovieCount"),
            series: n("SeriesCount"),
            episodes: n("EpisodeCount"),
            artists: n("ArtistCount"),
            albums: n("AlbumCount"),
            songs: n("SongCount"),
        })
    }

    pub async fn now_playing(&self) -> Result<Vec<NowPlaying>, ArrError> {
        let rb = self
            .req(Method::GET, "/Sessions")
            .query(&[("activeWithinSeconds", "960")]);
        let v = self.http.json(rb).await?;
        Ok(array_of(&v)
            .iter()
            .filter_map(|s| self.session(s))
            .collect())
    }

    fn session(&self, s: &Value) -> Option<NowPlaying> {
        let item = s.get("NowPlayingItem")?;
        let item_type = str_of(item, "Type").unwrap_or_default();
        let name = str_of(item, "Name").unwrap_or_default();
        let (title, subtitle) = match item_type.as_str() {
            "Episode" => (
                str_of(item, "SeriesName").unwrap_or_else(|| name.clone()),
                Some(format!(
                    "S{:02}E{:02} · {}",
                    int(item, "ParentIndexNumber").unwrap_or(0),
                    int(item, "IndexNumber").unwrap_or(0),
                    name
                )),
            ),
            "Audio" => {
                let artists: Vec<String> = array(item, "Artists")
                    .iter()
                    .filter_map(|a| a.as_str().map(str::to_owned))
                    .collect();
                let mut parts = Vec::new();
                if !artists.is_empty() {
                    parts.push(artists.join(", "));
                }
                if let Some(album) = str_of(item, "Album") {
                    parts.push(album);
                }
                (name.clone(), (!parts.is_empty()).then(|| parts.join(" · ")))
            }
            _ => (
                name.clone(),
                int(item, "ProductionYear").map(|y| y.to_string()),
            ),
        };
        let image_id = (match item_type.as_str() {
            "Episode" => str_of(item, "SeriesId"),
            "Audio" => str_of(item, "AlbumId"),
            _ => None,
        })
        .or_else(|| str_of(item, "Id"));
        let play = s.get("PlayState");

        Some(NowPlaying {
            session_id: str_of(s, "Id").unwrap_or_default(),
            service_id: self.id.clone(),
            user: str_of(s, "UserName").unwrap_or_default(),
            device: str_of(s, "DeviceName").unwrap_or_default(),
            client: str_of(s, "Client").unwrap_or_default(),
            title,
            subtitle,
            media_type: item_type,
            position_secs: play.and_then(|p| uint(p, "PositionTicks")).unwrap_or(0)
                / TICKS_PER_SECOND,
            runtime_secs: uint(item, "RunTimeTicks").map(|t| t / TICKS_PER_SECOND),
            paused: play.and_then(|p| boolean(p, "IsPaused")).unwrap_or(false),
            image_url: image_id.map(|id| {
                format!(
                    "{}/Items/{}/Images/Primary?maxHeight=360",
                    self.http.base, id
                )
            }),
        })
    }

    // -- Playback -------------------------------------------------------------

    /// Finds the Jellyfin item for a movie, or for one episode when `episode` is `(season, number)`.
    pub async fn playback(
        &self,
        title: &str,
        year: Option<i32>,
        episode: Option<(i32, i32)>,
    ) -> Result<PlaybackInfo, ArrError> {
        let not_found = || ArrError::NotFound {
            message: format!("{title} isn't in {} yet", self.name),
        };
        let fields = "MediaStreams,RunTimeTicks,ProductionYear";
        let item = if let Some((season, number)) = episode {
            let series = self
                .search(title, "Series", year, "ProductionYear")
                .await?
                .ok_or_else(not_found)?;
            let sid = str_of(&series, "Id").ok_or_else(not_found)?;
            let rb = self.req(Method::GET, "/Items").query(&[
                ("ParentId", sid.as_str()),
                ("IncludeItemTypes", "Episode"),
                ("Recursive", "true"),
                ("Fields", fields),
            ]);
            let v = self.http.json(rb).await?;
            array(&v, "Items")
                .iter()
                .find(|e| {
                    int(e, "ParentIndexNumber") == Some(season as i64)
                        && int(e, "IndexNumber") == Some(number as i64)
                })
                .cloned()
                .ok_or_else(not_found)?
        } else {
            self.search(title, "Movie", year, fields)
                .await?
                .ok_or_else(not_found)?
        };
        let id = str_of(&item, "Id").ok_or_else(not_found)?;
        let name = str_of(&item, "Name").unwrap_or_else(|| title.to_string());
        let tracks = array(&item, "MediaStreams")
            .iter()
            .filter_map(|s| {
                let kind = match str_of(s, "Type")?.as_str() {
                    "Audio" => TrackKind::Audio,
                    "Subtitle" => TrackKind::Subtitle,
                    _ => return None,
                };
                Some(MediaTrack {
                    index: int(s, "Index")? as i32,
                    kind,
                    label: str_of(s, "DisplayTitle")
                        .or_else(|| str_of(s, "Language"))
                        .unwrap_or_else(|| "Track".into()),
                    language: str_of(s, "Language"),
                    is_default: boolean(s, "IsDefault").unwrap_or(false),
                })
            })
            .collect();
        Ok(PlaybackInfo {
            service_id: self.id.clone(),
            stream_url: format!(
                "{}/Videos/{}/stream?static=true&api_key={}",
                self.http.base, id, self.token
            ),
            item_id: id,
            subtitle: episode.map(|(s, e)| format!("S{s:02}E{e:02} · {name}")),
            title: title.to_string(),
            resume_secs: item
                .get("UserData")
                .and_then(|u| uint(u, "PlaybackPositionTicks"))
                .unwrap_or(0)
                / TICKS_PER_SECOND,
            runtime_secs: uint(&item, "RunTimeTicks").map(|t| t / TICKS_PER_SECOND),
            tracks,
        })
    }

    /// First item of `kind` matching the title; prefers the one with the same year.
    async fn search(
        &self,
        title: &str,
        kind: &str,
        year: Option<i32>,
        fields: &str,
    ) -> Result<Option<Value>, ArrError> {
        let rb = self.req(Method::GET, "/Items").query(&[
            ("searchTerm", title),
            ("IncludeItemTypes", kind),
            ("Recursive", "true"),
            ("Fields", fields),
            ("Limit", "10"),
        ]);
        let v = self.http.json(rb).await?;
        let items = array(&v, "Items");
        let exact = items.iter().find(|i| {
            str_of(i, "Name").is_some_and(|n| n.eq_ignore_ascii_case(title))
                && year.is_none_or(|y| int(i, "ProductionYear").is_none_or(|py| py == y as i64))
        });
        Ok(exact.or_else(|| items.first()).cloned())
    }

    pub async fn remote(&self, session_id: &str, cmd: RemoteCommand) -> Result<(), ArrError> {
        let (path, query) = match cmd {
            RemoteCommand::PlayPause => (format!("/Sessions/{session_id}/Playing/PlayPause"), None),
            RemoteCommand::Stop => (format!("/Sessions/{session_id}/Playing/Stop"), None),
            RemoteCommand::Seek { position_secs } => (
                format!("/Sessions/{session_id}/Playing/Seek"),
                Some((position_secs * TICKS_PER_SECOND).to_string()),
            ),
        };
        let mut rb = self.req(Method::POST, &path);
        if let Some(q) = query {
            rb = rb.query(&[("seekPositionTicks", q)]);
        }
        self.http.send(rb).await.map(|_| ())
    }
}
