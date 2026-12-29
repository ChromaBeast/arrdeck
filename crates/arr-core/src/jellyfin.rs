//! Jellyfin: server stats, who is watching, playback (resume, tracks, quality, segments),
//! per-user state (continue watching, played, favourite) and remote control.

use crate::{error::ArrError, http::Http, json::*, model::*};
use reqwest::{Method, RequestBuilder};
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    sync::{Arc, Mutex},
};

const TICKS_PER_SECOND: u64 = 10_000_000;
const TICKS: f64 = TICKS_PER_SECOND as f64;
/// Fields the player needs on an item.
const PLAY_FIELDS: &str = "MediaStreams,MediaSources,Chapters,Trickplay";
/// Fields for list rows.
const ROW_FIELDS: &str = "ProductionYear,PrimaryImageAspectRatio";
/// Jellyfin's default "max resume percentage": past this an item counts as played.
const PLAYED_AT: f64 = 0.9;
/// And below this (5 %) no resume position is kept.
const RESUME_FROM: f64 = 0.05;

/// The Jellyfin user ArrDeck acts as.
#[derive(Debug, Clone)]
struct UserCtx {
    id: String,
    /// The configured token belongs to this user (session reports update their data).
    /// `false` for an API key, where ArrDeck picked a user and writes user data itself.
    own_token: bool,
}

#[derive(Clone)]
pub(crate) struct JellyfinClient {
    pub id: String,
    pub name: String,
    http: Http,
    token: String,
    /// Optional user name to act as when the token is an API key.
    user_name: Option<String>,
    user: Arc<Mutex<Option<UserCtx>>>,
}

impl JellyfinClient {
    pub(crate) fn http(&self) -> &Http {
        &self.http
    }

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
            http: Http::from_config(cfg, false)?,
            token,
            user_name: cfg
                .username
                .as_deref()
                .map(str::trim)
                .filter(|u| !u.is_empty())
                .map(str::to_owned),
            user: Arc::default(),
        })
    }

    fn device_id(&self) -> String {
        format!("arrdeck-{}", self.id)
    }

    fn req(&self, method: Method, path: &str) -> RequestBuilder {
        let auth = format!(
            "MediaBrowser Client=\"ArrDeck\", Device=\"ArrDeck\", DeviceId=\"{}\", Version=\"{}\", Token=\"{}\"",
            self.device_id(),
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

    /// The user whose resume points and watched state ArrDeck reads and writes. A user token
    /// answers `/Users/Me`; for an API key, the configured user name, else the first admin.
    async fn user(&self) -> Result<UserCtx, ArrError> {
        if let Some(u) = self.user.lock().expect("user lock").clone() {
            return Ok(u);
        }
        let me = self
            .http
            .json(self.req(Method::GET, "/Users/Me"))
            .await
            .ok()
            .and_then(|v| str_of(&v, "Id"));
        let ctx = match me {
            Some(id) => UserCtx {
                id,
                own_token: true,
            },
            None => {
                let v = self.http.json(self.req(Method::GET, "/Users")).await?;
                let id = pick_user(array_of(&v), self.user_name.as_deref()).ok_or_else(|| {
                    ArrError::NotFound {
                        message: match &self.user_name {
                            Some(n) => format!("{} has no user called {n}", self.name),
                            None => format!("{} has no users", self.name),
                        },
                    }
                })?;
                UserCtx {
                    id,
                    own_token: false,
                }
            }
        };
        *self.user.lock().expect("user lock") = Some(ctx.clone());
        Ok(ctx)
    }

    // -- Now playing ----------------------------------------------------------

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
                Some(episode_label(item, &name)),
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
        let commands = {
            let direct = array(s, "SupportedCommands");
            let list = if direct.is_empty() {
                s.get("Capabilities")
                    .map(|c| array(c, "SupportedCommands"))
                    .unwrap_or(&[])
            } else {
                direct
            };
            list.iter()
                .filter_map(|c| c.as_str().map(str::to_owned))
                .collect()
        };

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
                    self.http.base(),
                    id
                )
            }),
            item_id: str_of(item, "Id"),
            audio_index: play
                .and_then(|p| int(p, "AudioStreamIndex"))
                .map(|i| i as i32),
            subtitle_index: play
                .and_then(|p| int(p, "SubtitleStreamIndex"))
                .map(|i| i as i32),
            volume: play
                .and_then(|p| int(p, "VolumeLevel"))
                .map(|v| v.clamp(0, 100) as u32),
            muted: play.and_then(|p| boolean(p, "IsMuted")).unwrap_or(false),
            play_method: play.and_then(|p| str_of(p, "PlayMethod")),
            supported_commands: commands,
        })
    }

    // -- Finding items --------------------------------------------------------

    /// Finds the Jellyfin item for a movie, or for one episode when `episode` is `(season, number)`.
    async fn find(
        &self,
        title: &str,
        year: Option<i32>,
        episode: Option<(i32, i32)>,
    ) -> Result<Value, ArrError> {
        let not_found = || ArrError::NotFound {
            message: format!("{title} isn't in {} yet", self.name),
        };
        let user = self.user().await.ok().map(|u| u.id);
        if let Some((season, number)) = episode {
            let series = self
                .search(title, "Series", year, user.as_deref())
                .await?
                .ok_or_else(not_found)?;
            let sid = str_of(&series, "Id").ok_or_else(not_found)?;
            let mut q = vec![
                ("ParentId", sid.as_str()),
                ("IncludeItemTypes", "Episode"),
                ("Recursive", "true"),
                ("Fields", "ProductionYear"),
            ];
            if let Some(u) = user.as_deref() {
                q.push(("userId", u));
            }
            let v = self
                .http
                .json(self.req(Method::GET, "/Items").query(&q))
                .await?;
            array(&v, "Items")
                .iter()
                .find(|e| {
                    int(e, "ParentIndexNumber") == Some(season as i64)
                        && int(e, "IndexNumber") == Some(number as i64)
                })
                .cloned()
                .ok_or_else(not_found)
        } else {
            self.search(title, "Movie", year, user.as_deref())
                .await?
                .ok_or_else(not_found)
        }
    }

    /// First item of `kind` matching the title; prefers the one with the same year.
    async fn search(
        &self,
        title: &str,
        kind: &str,
        year: Option<i32>,
        user: Option<&str>,
    ) -> Result<Option<Value>, ArrError> {
        let mut q = vec![
            ("searchTerm", title),
            ("IncludeItemTypes", kind),
            ("Recursive", "true"),
            ("Fields", ROW_FIELDS),
            ("Limit", "10"),
        ];
        if let Some(u) = user {
            q.push(("userId", u));
        }
        let v = self
            .http
            .json(self.req(Method::GET, "/Items").query(&q))
            .await?;
        let items = array(&v, "Items");
        let exact = items.iter().find(|i| {
            str_of(i, "Name").is_some_and(|n| n.eq_ignore_ascii_case(title))
                && year.is_none_or(|y| int(i, "ProductionYear").is_none_or(|py| py == y as i64))
        });
        Ok(exact.or_else(|| items.first()).cloned())
    }

    /// A movie or series by title, with the user's played / favourite state.
    pub async fn find_title(
        &self,
        title: &str,
        year: Option<i32>,
        series: bool,
    ) -> Result<Option<JellyfinItem>, ArrError> {
        let user = self.user().await?;
        let kind = if series { "Series" } else { "Movie" };
        Ok(self
            .search(title, kind, year, Some(&user.id))
            .await?
            .map(|v| self.item(&v)))
    }

    fn item(&self, v: &Value) -> JellyfinItem {
        let id = str_of(v, "Id").unwrap_or_default();
        let item_type = str_of(v, "Type").unwrap_or_default();
        let name = str_of(v, "Name").unwrap_or_default();
        let episode = item_type == "Episode";
        let ud = v.get("UserData");
        let provider = |k: &str| {
            v.get("ProviderIds")
                .and_then(|p| int(p, k))
                .filter(|id| *id > 0)
        };
        let img = |item: &str, kind: &str, size: &str| {
            format!("{}/Items/{item}/Images/{kind}?{size}", self.http.base())
        };
        let has_tag = |k: &str| v.get("ImageTags").and_then(|t| t.get(k)).is_some();
        let image_url = if has_tag("Thumb") {
            Some(img(&id, "Thumb", "maxWidth=640"))
        } else if episode && has_tag("Primary") {
            Some(img(&id, "Primary", "maxWidth=640"))
        } else if let Some(p) = str_of(v, "ParentThumbItemId") {
            Some(img(&p, "Thumb", "maxWidth=640"))
        } else if !array(v, "BackdropImageTags").is_empty() {
            Some(img(&id, "Backdrop", "maxWidth=640"))
        } else {
            str_of(v, "ParentBackdropItemId").map(|p| img(&p, "Backdrop", "maxWidth=640"))
        };
        let series_id = str_of(v, "SeriesId");
        let poster_url = Some(img(
            if episode {
                series_id.as_deref().unwrap_or(&id)
            } else {
                &id
            },
            "Primary",
            "maxHeight=360",
        ));
        JellyfinItem {
            service_id: self.id.clone(),
            item_type: item_type.clone(),
            title: if episode {
                str_of(v, "SeriesName").unwrap_or_else(|| name.clone())
            } else {
                name.clone()
            },
            subtitle: if episode {
                Some(episode_label(v, &name))
            } else {
                int(v, "ProductionYear").map(|y| y.to_string())
            },
            year: int(v, "ProductionYear").map(|y| y as i32),
            series_id,
            season: episode
                .then(|| int(v, "ParentIndexNumber"))
                .flatten()
                .map(|n| n as i32),
            number: episode
                .then(|| int(v, "IndexNumber"))
                .flatten()
                .map(|n| n as i32),
            image_url,
            poster_url,
            runtime_secs: uint(v, "RunTimeTicks").map(|t| t / TICKS_PER_SECOND),
            position_secs: ud
                .and_then(|u| uint(u, "PlaybackPositionTicks"))
                .unwrap_or(0)
                / TICKS_PER_SECOND,
            played: ud.and_then(|u| boolean(u, "Played")).unwrap_or(false),
            favorite: ud.and_then(|u| boolean(u, "IsFavorite")).unwrap_or(false),
            unplayed_count: ud
                .and_then(|u| uint(u, "UnplayedItemCount"))
                .map(|n| n as u32),
            tmdb_id: provider("Tmdb"),
            tvdb_id: provider("Tvdb"),
            item_id: id,
        }
    }

    // -- Playback -------------------------------------------------------------

    /// Finds a movie or episode by title and opens it at original quality.
    pub async fn playback(
        &self,
        title: &str,
        year: Option<i32>,
        episode: Option<(i32, i32)>,
    ) -> Result<PlaybackInfo, ArrError> {
        let item = self.find(title, year, episode).await?;
        let id = str_of(&item, "Id").ok_or_else(|| ArrError::NotFound {
            message: format!("{title} isn't in {} yet", self.name),
        })?;
        self.play_item(&id, &PlaybackOptions::default()).await
    }

    /// Asks the server how to play an item (direct play or an HLS transcode) for the given
    /// quality and tracks, and gathers what the player shows: tracks, chapters, segments, trickplay.
    pub async fn play_item(
        &self,
        item_id: &str,
        opts: &PlaybackOptions,
    ) -> Result<PlaybackInfo, ArrError> {
        let user = self.user().await.ok();
        let uid = user.as_ref().map(|u| u.id.clone());

        let mut rb = self
            .req(Method::GET, &format!("/Items/{item_id}"))
            .query(&[("Fields", PLAY_FIELDS)]);
        if let Some(u) = &uid {
            rb = rb.query(&[("userId", u)]);
        }
        let item_fut = self.http.json(rb);

        let mut body = json!({
            "DeviceProfile": device_profile(opts.max_bitrate),
            "MaxStreamingBitrate": opts.max_bitrate.unwrap_or(MAX_BITRATE),
            "EnableDirectPlay": opts.burn_subtitle.is_none(),
            "EnableDirectStream": opts.burn_subtitle.is_none(),
            "EnableTranscoding": true,
            "AllowVideoStreamCopy": true,
            "AllowAudioStreamCopy": true,
            "AutoOpenLiveStream": true,
            // Subtitles are the player's job unless one has to be burned in.
            "SubtitleStreamIndex": opts.burn_subtitle.unwrap_or(-1),
        });
        if let Some(u) = &uid {
            body["UserId"] = json!(u);
        }
        if let Some(a) = opts.audio_index {
            body["AudioStreamIndex"] = json!(a);
        }
        if let Some(m) = &opts.media_source_id {
            body["MediaSourceId"] = json!(m);
        }
        let mut rb = self
            .req(Method::POST, &format!("/Items/{item_id}/PlaybackInfo"))
            .json(&body);
        if let Some(u) = &uid {
            rb = rb.query(&[("userId", u)]);
        }
        let info_fut = self.http.json(rb);
        let seg_fut = self.segments(item_id);
        let (item, info, segments) = futures::join!(item_fut, info_fut, seg_fut);
        let item = item?;
        let info = info?;
        Ok(self.playback_info(item_id, &item, &info, opts, segments))
    }

    fn playback_info(
        &self,
        item_id: &str,
        item: &Value,
        info: &Value,
        opts: &PlaybackOptions,
        segments: Vec<MediaSegment>,
    ) -> PlaybackInfo {
        let sources = array(info, "MediaSources");
        let source = opts
            .media_source_id
            .as_deref()
            .and_then(|m| {
                sources
                    .iter()
                    .find(|s| str_of(s, "Id").as_deref() == Some(m))
            })
            .or_else(|| sources.first())
            .cloned()
            .unwrap_or(Value::Null);
        let msid = str_of(&source, "Id");
        let play_session_id = str_of(info, "PlaySessionId");

        let direct =
            boolean(&source, "SupportsDirectPlay").unwrap_or(true) && opts.burn_subtitle.is_none();
        let transcode_url = str_of(&source, "TranscodingUrl");
        let (play_method, stream_url) = match (&transcode_url, direct) {
            (Some(url), false) => {
                let method = if boolean(&source, "SupportsDirectStream").unwrap_or(false) {
                    PlayMethod::DirectStream
                } else {
                    PlayMethod::Transcode
                };
                (
                    method,
                    self.with_key(&format!("{}{}", self.http.base(), url)),
                )
            }
            _ => {
                let mut url = format!("{}/Videos/{item_id}/stream?static=true", self.http.base());
                if let Some(m) = &msid {
                    url.push_str(&format!("&MediaSourceId={m}"));
                }
                if let Some(p) = &play_session_id {
                    url.push_str(&format!("&PlaySessionId={p}"));
                }
                url.push_str(&format!("&api_key={}", self.token));
                (PlayMethod::DirectPlay, url)
            }
        };

        let streams = {
            let s = array(&source, "MediaStreams");
            if s.is_empty() {
                array(item, "MediaStreams")
            } else {
                s
            }
        };
        let tracks = self.tracks(
            item_id,
            msid.as_deref().unwrap_or(item_id),
            streams,
            play_method != PlayMethod::DirectPlay,
        );
        let video = streams
            .iter()
            .find(|s| str_of(s, "Type").as_deref() == Some("Video"));
        let audio_index = opts
            .audio_index
            .or_else(|| int(&source, "DefaultAudioStreamIndex").map(|i| i as i32))
            .or_else(|| {
                tracks
                    .iter()
                    .filter(|t| t.kind == TrackKind::Audio)
                    .find(|t| t.is_default)
                    .or_else(|| tracks.iter().find(|t| t.kind == TrackKind::Audio))
                    .map(|t| t.index)
            });

        let name = str_of(item, "Name").unwrap_or_default();
        let episode = str_of(item, "Type").as_deref() == Some("Episode");
        PlaybackInfo {
            service_id: self.id.clone(),
            item_id: item_id.to_string(),
            title: if episode {
                str_of(item, "SeriesName").unwrap_or_else(|| name.clone())
            } else {
                name.clone()
            },
            subtitle: episode.then(|| episode_label(item, &name)),
            stream_url,
            resume_secs: item
                .get("UserData")
                .and_then(|u| uint(u, "PlaybackPositionTicks"))
                .unwrap_or(0)
                / TICKS_PER_SECOND,
            runtime_secs: uint(item, "RunTimeTicks")
                .or_else(|| uint(&source, "RunTimeTicks"))
                .map(|t| t / TICKS_PER_SECOND),
            tracks,
            media_source_id: msid.clone(),
            play_session_id,
            play_method,
            audio_index,
            burned_subtitle: if play_method == PlayMethod::DirectPlay {
                None
            } else {
                opts.burn_subtitle
            },
            max_bitrate: opts.max_bitrate,
            bitrate: uint(&source, "Bitrate"),
            video_label: video.map(video_label),
            series_id: episode.then(|| str_of(item, "SeriesId")).flatten(),
            chapters: array(item, "Chapters")
                .iter()
                .map(|c| Chapter {
                    name: str_of(c, "Name").unwrap_or_default(),
                    start_secs: num(c, "StartPositionTicks").unwrap_or(0.0) / TICKS,
                })
                .collect(),
            segments,
            trickplay: self.trickplay(item_id, item, msid.as_deref()),
        }
    }

    /// Audio and subtitle tracks. `remote_stream`: the player gets an HLS stream, so even
    /// embedded text subtitles have to be loaded by URL.
    fn tracks(
        &self,
        item_id: &str,
        msid: &str,
        streams: &[Value],
        remote_stream: bool,
    ) -> Vec<MediaTrack> {
        let mut embedded_audio = 0;
        let mut embedded_subs = 0;
        let mut sorted: Vec<&Value> = streams.iter().collect();
        sorted.sort_by_key(|s| int(s, "Index").unwrap_or(0));
        sorted
            .into_iter()
            .filter_map(|s| {
                let kind = match str_of(s, "Type")?.as_str() {
                    "Audio" => TrackKind::Audio,
                    "Subtitle" => TrackKind::Subtitle,
                    _ => return None,
                };
                let index = int(s, "Index")? as i32;
                let external = boolean(s, "IsExternal").unwrap_or(false);
                let codec = str_of(s, "Codec").map(|c| c.to_ascii_lowercase());
                let is_text = boolean(s, "IsTextSubtitleStream")
                    .unwrap_or_else(|| codec.as_deref().is_some_and(is_text_codec));
                let position = if external {
                    None
                } else {
                    let counter = match kind {
                        TrackKind::Audio => &mut embedded_audio,
                        TrackKind::Subtitle => &mut embedded_subs,
                    };
                    *counter += 1;
                    Some(*counter - 1)
                };
                let url = (kind == TrackKind::Subtitle && is_text && (external || remote_stream))
                    .then(|| {
                        let ext = match codec.as_deref() {
                            Some("ass" | "ssa") => "ass",
                            Some("vtt" | "webvtt") => "vtt",
                            _ => "srt",
                        };
                        format!(
                            "{}/Videos/{item_id}/{msid}/Subtitles/{index}/0/Stream.{ext}?api_key={}",
                            self.http.base(), self.token
                        )
                    });
                Some(MediaTrack {
                    index,
                    kind,
                    label: str_of(s, "DisplayTitle")
                        .or_else(|| str_of(s, "Title"))
                        .or_else(|| str_of(s, "Language"))
                        .unwrap_or_else(|| "Track".into()),
                    language: str_of(s, "Language"),
                    is_default: boolean(s, "IsDefault").unwrap_or(false),
                    is_forced: boolean(s, "IsForced").unwrap_or(false),
                    is_external: external,
                    is_text,
                    codec,
                    position,
                    url,
                })
            })
            .collect()
    }

    fn trickplay(&self, item_id: &str, item: &Value, msid: Option<&str>) -> Option<Trickplay> {
        let manifest = item.get("Trickplay")?.as_object()?;
        let per_source = msid
            .and_then(|m| manifest.get(m))
            .or_else(|| manifest.values().next())?
            .as_object()?;
        // The resolution closest to 320 px wide.
        let (width, info) = per_source
            .iter()
            .filter_map(|(w, i)| Some((w.parse::<u32>().ok()?, i)))
            .min_by_key(|(w, _)| w.abs_diff(320))?;
        let n = |k: &str| uint(info, k).map(|x| x as u32);
        let mut url = format!(
            "{}/Videos/{item_id}/Trickplay/{width}/{{index}}.jpg?api_key={}",
            self.http.base(),
            self.token
        );
        if let Some(m) = msid {
            url.push_str(&format!("&MediaSourceId={m}"));
        }
        Some(Trickplay {
            width: n("Width").unwrap_or(width),
            height: n("Height")?,
            tile_width: n("TileWidth").filter(|x| *x > 0)?,
            tile_height: n("TileHeight").filter(|x| *x > 0)?,
            thumbnail_count: n("ThumbnailCount")?,
            interval_ms: n("Interval").filter(|x| *x > 0)?,
            url_template: url,
        })
    }

    /// Intro / credits / recap markers. Empty on servers before 10.10 or without segment providers.
    async fn segments(&self, item_id: &str) -> Vec<MediaSegment> {
        let Ok(v) = self
            .http
            .json(self.req(Method::GET, &format!("/MediaSegments/{item_id}")))
            .await
        else {
            return Vec::new();
        };
        let mut out: Vec<MediaSegment> = array(&v, "Items")
            .iter()
            .filter_map(|s| {
                let start = num(s, "StartTicks")? / TICKS;
                let end = num(s, "EndTicks")? / TICKS;
                (end > start).then(|| MediaSegment {
                    kind: match str_of(s, "Type").as_deref() {
                        Some("Intro") => SegmentKind::Intro,
                        Some("Recap") => SegmentKind::Recap,
                        Some("Preview") => SegmentKind::Preview,
                        Some("Outro") => SegmentKind::Outro,
                        Some("Commercial") => SegmentKind::Commercial,
                        _ => SegmentKind::Unknown,
                    },
                    start_secs: start,
                    end_secs: end,
                })
            })
            .collect();
        out.sort_by(|a, b| a.start_secs.total_cmp(&b.start_secs));
        out
    }

    /// Appends the token to a server-made URL unless it already carries one.
    fn with_key(&self, url: &str) -> String {
        let lower = url.to_ascii_lowercase();
        if lower.contains("api_key=") || lower.contains("apikey=") {
            url.to_string()
        } else {
            let sep = if url.contains('?') { '&' } else { '?' };
            format!("{url}{sep}api_key={}", self.token)
        }
    }

    /// Tells the server where local playback is. With an API key the session report can't move
    /// anyone's resume point, so the position is also written to the user's data.
    pub async fn report(&self, r: &PlaybackReport) -> Result<(), ArrError> {
        let ticks = (r.position_secs.max(0.0) * TICKS) as u64;
        let mut body = json!({
            "ItemId": r.item_id,
            "PositionTicks": ticks,
            "IsPaused": r.paused,
            "CanSeek": true,
            "PlayMethod": r.play_method.as_str(),
            "AudioStreamIndex": r.audio_index,
            "SubtitleStreamIndex": r.subtitle_index.unwrap_or(-1),
            "MediaSourceId": r.media_source_id,
            "PlaySessionId": r.play_session_id,
        });
        let path = match r.event {
            ReportEvent::Start => "/Sessions/Playing",
            ReportEvent::Progress => {
                body["EventName"] = json!("TimeUpdate");
                "/Sessions/Playing/Progress"
            }
            ReportEvent::Stopped => "/Sessions/Playing/Stopped",
        };
        let session = self
            .http
            .send(self.req(Method::POST, path).json(&body))
            .await
            .map(|_| ());
        let user = self.user().await;
        match user {
            Ok(u) if !u.own_token && r.event != ReportEvent::Start => {
                self.write_position(&u.id, r).await
            }
            _ => session,
        }
    }

    async fn write_position(&self, user_id: &str, r: &PlaybackReport) -> Result<(), ArrError> {
        let frac = r
            .runtime_secs
            .filter(|x| *x > 0)
            .map(|run| r.position_secs / run as f64)
            .unwrap_or(0.0);
        let data = if frac >= PLAYED_AT {
            if r.event != ReportEvent::Stopped {
                return Ok(());
            }
            json!({"Played": true, "PlaybackPositionTicks": 0})
        } else if frac < RESUME_FROM {
            json!({"PlaybackPositionTicks": 0})
        } else {
            json!({"PlaybackPositionTicks": (r.position_secs * TICKS) as u64})
        };
        let rb = self
            .req(Method::POST, &format!("/UserItems/{}/UserData", r.item_id))
            .query(&[("userId", user_id)])
            .json(&data);
        self.http.send(rb).await.map(|_| ())
    }

    // -- Per-user lists and state ---------------------------------------------

    pub async fn continue_watching(
        &self,
    ) -> Result<(Vec<JellyfinItem>, Vec<JellyfinItem>), ArrError> {
        let user = self.user().await?;
        let common = [
            ("userId", user.id.as_str()),
            ("limit", "12"),
            ("fields", ROW_FIELDS),
            ("enableImageTypes", "Primary,Backdrop,Thumb"),
            ("imageTypeLimit", "1"),
        ];
        let resume = self.http.json(
            self.req(Method::GET, "/UserItems/Resume")
                .query(&common)
                .query(&[("mediaTypes", "Video")]),
        );
        let next = self.http.json(
            self.req(Method::GET, "/Shows/NextUp")
                .query(&common)
                .query(&[("enableResumable", "false")]),
        );
        let (resume, next) = futures::join!(resume, next);
        let resume: Vec<JellyfinItem> = array(&resume?, "Items")
            .iter()
            .map(|v| self.item(v))
            .collect();
        let next: Vec<JellyfinItem> = array(&next?, "Items")
            .iter()
            .map(|v| self.item(v))
            .filter(|n| {
                !resume
                    .iter()
                    .any(|r| r.series_id.is_some() && r.series_id == n.series_id)
            })
            .collect();
        Ok((resume, next))
    }

    /// The newest movies and episodes, one per show, each with the date it was added.
    pub async fn recently_added(&self) -> Result<Vec<(String, JellyfinItem)>, ArrError> {
        const WANTED: usize = 12;
        const PAGE: usize = 100;
        let user = self.user().await?;
        let mut shows = HashSet::new();
        let mut out = Vec::new();
        // A whole show added at once can fill several pages with one title.
        for page in 0..5 {
            let rb = self.req(Method::GET, "/Items").query(&[
                ("userId", user.id.as_str()),
                ("IncludeItemTypes", "Movie,Episode"),
                ("Recursive", "true"),
                ("IsMissing", "false"),
                ("SortBy", "DateCreated"),
                ("SortOrder", "Descending"),
                ("StartIndex", &(page * PAGE).to_string()),
                ("Limit", &PAGE.to_string()),
                (
                    "Fields",
                    "ProductionYear,PrimaryImageAspectRatio,DateCreated",
                ),
                ("EnableImageTypes", "Primary,Backdrop,Thumb"),
                ("ImageTypeLimit", "1"),
            ]);
            let v = self.http.json(rb).await?;
            let found = array(&v, "Items");
            for x in found {
                let item = self.item(x);
                if item.series_id.clone().is_none_or(|id| shows.insert(id)) {
                    out.push((str_of(x, "DateCreated").unwrap_or_default(), item));
                }
            }
            if out.len() >= WANTED || found.len() < PAGE {
                break;
            }
        }
        out.truncate(WANTED);
        Ok(out)
    }

    /// Every movie or show with its database ids and the user's played / favourite state.
    pub async fn titles(&self, series: bool) -> Result<Vec<JellyfinItem>, ArrError> {
        let user = self.user().await?;
        let rb = self.req(Method::GET, "/Items").query(&[
            ("userId", user.id.as_str()),
            ("IncludeItemTypes", if series { "Series" } else { "Movie" }),
            ("Recursive", "true"),
            ("Fields", "ProviderIds,ProductionYear"),
            ("EnableImages", "false"),
        ]);
        let v = self.http.json(rb).await?;
        Ok(array(&v, "Items").iter().map(|x| self.item(x)).collect())
    }

    /// The episode after `item_id` in its series, if there is one.
    pub async fn next_episode(
        &self,
        series_id: &str,
        item_id: &str,
    ) -> Result<Option<JellyfinItem>, ArrError> {
        let user = self.user().await.ok();
        let mut rb = self
            .req(Method::GET, &format!("/Shows/{series_id}/Episodes"))
            .query(&[
                ("startItemId", item_id),
                ("limit", "2"),
                ("fields", ROW_FIELDS),
            ]);
        if let Some(u) = &user {
            rb = rb.query(&[("userId", u.id.as_str())]);
        }
        let v = self.http.json(rb).await?;
        let items = array(&v, "Items");
        // Older servers ignore startItemId; find the current one and take what follows.
        let at = items
            .iter()
            .position(|e| str_of(e, "Id").as_deref() == Some(item_id))
            .unwrap_or(0);
        Ok(items.get(at + 1).map(|e| self.item(e)))
    }

    pub async fn set_played(&self, item_id: &str, played: bool) -> Result<(), ArrError> {
        self.user_toggle("UserPlayedItems", item_id, played).await
    }

    pub async fn set_favorite(&self, item_id: &str, favorite: bool) -> Result<(), ArrError> {
        self.user_toggle("UserFavoriteItems", item_id, favorite)
            .await
    }

    async fn user_toggle(&self, what: &str, item_id: &str, on: bool) -> Result<(), ArrError> {
        let user = self.user().await?;
        let method = if on { Method::POST } else { Method::DELETE };
        let rb = self
            .req(method, &format!("/{what}/{item_id}"))
            .query(&[("userId", user.id.as_str())]);
        self.http.send(rb).await.map(|_| ())
    }

    /// Audio and subtitle tracks of an item, for controlling another session.
    pub async fn item_tracks(&self, item_id: &str) -> Result<Vec<MediaTrack>, ArrError> {
        let rb = self
            .req(Method::GET, &format!("/Items/{item_id}"))
            .query(&[("Fields", "MediaStreams")]);
        let v = self.http.json(rb).await?;
        let mut tracks = self.tracks(item_id, item_id, array(&v, "MediaStreams"), false);
        for t in &mut tracks {
            t.url = None;
        }
        Ok(tracks)
    }

    // -- Remote control -------------------------------------------------------

    pub async fn remote(&self, session_id: &str, cmd: RemoteCommand) -> Result<(), ArrError> {
        let playing = |c: &str| format!("/Sessions/{session_id}/Playing/{c}");
        let general = |name: &str, args: Value| {
            self.req(Method::POST, &format!("/Sessions/{session_id}/Command"))
                .json(&json!({"Name": name, "Arguments": args}))
        };
        let rb = match cmd {
            RemoteCommand::PlayPause => self.req(Method::POST, &playing("PlayPause")),
            RemoteCommand::Stop => self.req(Method::POST, &playing("Stop")),
            RemoteCommand::Next => self.req(Method::POST, &playing("NextTrack")),
            RemoteCommand::Previous => self.req(Method::POST, &playing("PreviousTrack")),
            RemoteCommand::Seek { position_secs } => {
                self.req(Method::POST, &playing("Seek")).query(&[(
                    "seekPositionTicks",
                    (position_secs * TICKS_PER_SECOND).to_string(),
                )])
            }
            RemoteCommand::ToggleMute => self.req(
                Method::POST,
                &format!("/Sessions/{session_id}/Command/ToggleMute"),
            ),
            RemoteCommand::SetVolume { level } => {
                general("SetVolume", json!({"Volume": level.min(100).to_string()}))
            }
            RemoteCommand::SetAudio { index } => {
                general("SetAudioStreamIndex", json!({"Index": index.to_string()}))
            }
            RemoteCommand::SetSubtitle { index } => general(
                "SetSubtitleStreamIndex",
                json!({"Index": index.to_string()}),
            ),
        };
        self.http.send(rb).await.map(|_| ())
    }
}

/// Cap used when the user picks "Original": high enough that the server never transcodes for bitrate.
const MAX_BITRATE: u64 = 400_000_000;

/// What the player (mpv through media_kit) can take: any container and codec directly, HLS
/// transcodes otherwise. Text subtitles are fetched as files; there is deliberately no profile for
/// image subtitles, so asking for one in a transcode makes the server burn it in.
fn device_profile(max_bitrate: Option<u64>) -> Value {
    let max = max_bitrate.unwrap_or(MAX_BITRATE);
    let subtitles: Vec<Value> = [
        "srt", "subrip", "ass", "ssa", "vtt", "webvtt", "sub", "smi", "ttml",
    ]
    .iter()
    .map(|f| json!({"Format": f, "Method": "External"}))
    .collect();
    json!({
        "Name": "ArrDeck",
        "MaxStreamingBitrate": max,
        "MaxStaticBitrate": max,
        "MusicStreamingTranscodingBitrate": 320_000,
        "DirectPlayProfiles": [{"Type": "Video"}, {"Type": "Audio"}],
        "TranscodingProfiles": [{
            "Container": "ts",
            "Type": "Video",
            "VideoCodec": "h264,hevc",
            "AudioCodec": "aac,ac3,eac3,mp3,opus",
            "Protocol": "hls",
            "Context": "Streaming",
            "MaxAudioChannels": "6",
            "MinSegments": 1,
            "BreakOnNonKeyFrames": true
        }],
        "SubtitleProfiles": subtitles,
        "ContainerProfiles": [],
        "CodecProfiles": []
    })
}

fn is_text_codec(c: &str) -> bool {
    matches!(
        c,
        "srt"
            | "subrip"
            | "ass"
            | "ssa"
            | "vtt"
            | "webvtt"
            | "mov_text"
            | "smi"
            | "sami"
            | "ttml"
            | "text"
    )
}

/// "S01E04 · The Fog Bell".
fn episode_label(item: &Value, name: &str) -> String {
    format!(
        "S{:02}E{:02} · {}",
        int(item, "ParentIndexNumber").unwrap_or(0),
        int(item, "IndexNumber").unwrap_or(0),
        name
    )
}

/// "1080p HEVC", "4K H264".
fn video_label(v: &Value) -> String {
    let res = match (uint(v, "Width"), uint(v, "Height")) {
        (Some(w), _) if w >= 3200 => Some("4K".to_string()),
        (Some(w), _) if w >= 1800 => Some("1080p".to_string()),
        (Some(w), _) if w >= 1200 => Some("720p".to_string()),
        (_, Some(h)) if h > 0 => Some(format!("{h}p")),
        _ => None,
    };
    let codec = str_of(v, "Codec").map(|c| c.to_ascii_uppercase());
    [res, codec]
        .into_iter()
        .flatten()
        .collect::<Vec<_>>()
        .join(" ")
}

/// The configured user by name, else the first administrator, else the first user.
fn pick_user(users: &[Value], name: Option<&str>) -> Option<String> {
    let by_name = name.and_then(|n| {
        users
            .iter()
            .find(|u| str_of(u, "Name").is_some_and(|x| x.eq_ignore_ascii_case(n)))
    });
    if name.is_some() {
        return by_name.and_then(|u| str_of(u, "Id"));
    }
    users
        .iter()
        .find(|u| {
            u.get("Policy")
                .and_then(|p| boolean(p, "IsAdministrator"))
                .unwrap_or(false)
        })
        .or_else(|| users.first())
        .and_then(|u| str_of(u, "Id"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn client() -> JellyfinClient {
        JellyfinClient::new(&ServiceConfig {
            id: "jf".into(),
            kind: ServiceKind::Jellyfin,
            name: "Jellyfin".into(),
            base_url: "http://jf:8096/".into(),
            remote_url: None,
            api_key: Some("tok".into()),
            username: None,
            password: None,
        })
        .unwrap()
    }

    #[test]
    fn picks_named_user_then_admin_then_first() {
        let users = serde_json::json!([
            {"Id": "a", "Name": "kid", "Policy": {"IsAdministrator": false}},
            {"Id": "b", "Name": "Sam", "Policy": {"IsAdministrator": true}},
        ]);
        let u = array_of(&users);
        assert_eq!(pick_user(u, Some("KID")).as_deref(), Some("a"));
        assert_eq!(pick_user(u, Some("nobody")), None);
        assert_eq!(pick_user(u, None).as_deref(), Some("b"));
        assert_eq!(pick_user(&u[..1], None).as_deref(), Some("a"));
        assert_eq!(pick_user(&[], None), None);
    }

    #[test]
    fn tracks_number_embedded_streams_and_give_subtitle_urls() {
        let c = client();
        let streams = serde_json::json!([
            {"Index": 3, "Type": "Subtitle", "Codec": "PGSSUB", "DisplayTitle": "English PGS", "IsTextSubtitleStream": false},
            {"Index": 0, "Type": "Video", "Codec": "hevc"},
            {"Index": 1, "Type": "Audio", "DisplayTitle": "English 5.1", "Language": "eng", "IsDefault": true},
            {"Index": 2, "Type": "Audio", "DisplayTitle": "Commentary"},
            {"Index": 4, "Type": "Subtitle", "Codec": "subrip", "Language": "fre", "IsForced": true},
            {"Index": 5, "Type": "Subtitle", "Codec": "ass", "DisplayTitle": "Signs (external)", "IsExternal": true}
        ]);
        let direct = c.tracks("i", "m", array_of(&streams), false);
        assert_eq!(direct.len(), 5);
        assert_eq!(
            direct.iter().map(|t| t.index).collect::<Vec<_>>(),
            vec![1, 2, 3, 4, 5]
        );
        assert_eq!(direct[1].position, Some(1));
        assert_eq!(direct[2].position, Some(0)); // first embedded subtitle
        assert!(!direct[2].is_text && direct[2].url.is_none());
        assert_eq!(direct[3].position, Some(1));
        assert!(direct[3].is_forced && direct[3].url.is_none());
        assert_eq!(direct[3].label, "fre");
        assert_eq!(direct[4].position, None);
        assert_eq!(
            direct[4].url.as_deref(),
            Some("http://jf:8096/Videos/i/m/Subtitles/5/0/Stream.ass?api_key=tok")
        );
        // Over HLS the embedded text subtitle needs a URL too; the image one still can't have one.
        let hls = c.tracks("i", "m", array_of(&streams), true);
        assert!(hls[3]
            .url
            .as_deref()
            .unwrap()
            .ends_with("/4/0/Stream.srt?api_key=tok"));
        assert!(hls[2].url.is_none());
    }

    #[test]
    fn trickplay_picks_the_width_nearest_320() {
        let c = client();
        let item = serde_json::json!({"Trickplay": {"m1": {
            "320": {"Width": 320, "Height": 180, "TileWidth": 10, "TileHeight": 10, "ThumbnailCount": 250, "Interval": 10000},
            "640": {"Width": 640, "Height": 360, "TileWidth": 5, "TileHeight": 5, "ThumbnailCount": 250, "Interval": 10000}
        }}});
        let t = c.trickplay("i", &item, Some("m1")).unwrap();
        assert_eq!(
            (t.width, t.height, t.tile_width, t.interval_ms),
            (320, 180, 10, 10_000)
        );
        assert_eq!(
            t.url_template,
            "http://jf:8096/Videos/i/Trickplay/320/{index}.jpg?api_key=tok&MediaSourceId=m1"
        );
        assert!(c.trickplay("i", &serde_json::json!({}), None).is_none());
    }

    #[test]
    fn labels() {
        let v = serde_json::json!({"Width": 1920, "Height": 800, "Codec": "hevc"});
        assert_eq!(video_label(&v), "1080p HEVC");
        assert_eq!(video_label(&serde_json::json!({"Height": 480})), "480p");
        let c = client();
        assert_eq!(
            c.with_key("http://x/a.m3u8?ApiKey=z"),
            "http://x/a.m3u8?ApiKey=z"
        );
        assert_eq!(
            c.with_key("http://x/a.m3u8?b=1"),
            "http://x/a.m3u8?b=1&api_key=tok"
        );
    }
}
