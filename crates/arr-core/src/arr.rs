//! Sonarr (v3 API), Radarr (v3 API) and Lidarr (v1 API) share one client:
//! the endpoints line up and only field names differ.

use crate::{error::ArrError, http::Http, json::*, model::*};
use reqwest::{Method, RequestBuilder};
use serde_json::{json, Value};
use std::collections::HashMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Flavor {
    Sonarr,
    Radarr,
    Lidarr,
}

impl Flavor {
    fn api(self) -> &'static str {
        match self {
            Self::Sonarr | Self::Radarr => "/api/v3",
            Self::Lidarr => "/api/v1",
        }
    }

    fn resource(self) -> &'static str {
        match self {
            Self::Sonarr => "series",
            Self::Radarr => "movie",
            Self::Lidarr => "artist",
        }
    }

    /// Field on a queue record holding the series / movie / artist id.
    fn media_id_field(self) -> &'static str {
        match self {
            Self::Sonarr => "seriesId",
            Self::Radarr => "movieId",
            Self::Lidarr => "artistId",
        }
    }

    pub fn media_kind(self) -> MediaKind {
        match self {
            Self::Sonarr => MediaKind::Series,
            Self::Radarr => MediaKind::Movie,
            Self::Lidarr => MediaKind::Artist,
        }
    }
}

#[derive(Clone)]
pub(crate) struct ArrClient {
    pub id: String,
    pub name: String,
    pub flavor: Flavor,
    http: Http,
    api_key: String,
}

/// One series / movie an *arr already has, by its remote ids.
pub(crate) struct Owned {
    pub native_id: i64,
    pub tmdb_id: Option<i64>,
    pub tvdb_id: Option<i64>,
    pub has_files: bool,
}

/// A queue row plus the download-client id used to match it to qBittorrent / SABnzbd.
pub(crate) struct ArrQueueRecord {
    pub item: QueueItem,
    pub download_id: Option<String>,
}

impl ArrClient {
    pub(crate) fn http(&self) -> &Http {
        &self.http
    }

    pub fn new(cfg: &ServiceConfig, flavor: Flavor) -> Result<Self, ArrError> {
        let api_key = cfg
            .api_key
            .as_deref()
            .map(str::trim)
            .filter(|k| !k.is_empty())
            .ok_or_else(|| ArrError::config(format!("{} needs an API key", cfg.name)))?
            .to_string();
        Ok(Self {
            id: cfg.id.clone(),
            name: cfg.name.clone(),
            flavor,
            http: Http::from_config(cfg, false)?,
            api_key,
        })
    }

    fn req(&self, method: Method, path: &str) -> RequestBuilder {
        self.http
            .request(method, &format!("{}{}", self.flavor.api(), path))
            .header("X-Api-Key", self.api_key.as_str())
    }

    pub async fn version(&self) -> Result<String, ArrError> {
        let v = self
            .http
            .json(self.req(Method::GET, "/system/status"))
            .await?;
        Ok(str_of(&v, "version").unwrap_or_else(|| "unknown".into()))
    }

    // -- Library ------------------------------------------------------------

    pub async fn library(&self) -> Result<Vec<MediaItem>, ArrError> {
        let path = format!("/{}", self.flavor.resource());
        let (v, profiles, tags) = futures::join!(
            self.http.json(self.req(Method::GET, &path)),
            self.http.json(self.req(Method::GET, "/qualityprofile")),
            self.http.json(self.req(Method::GET, "/tag")),
        );
        let v = v?;
        let list = v
            .as_array()
            .ok_or_else(|| self.http.parse_err("expected a list"))?;
        // Only names for filters: the library still loads without them.
        let names = Names {
            profiles: names_by_id(&profiles.unwrap_or(Value::Null), "name"),
            tags: names_by_id(&tags.unwrap_or(Value::Null), "label"),
        };
        Ok(list
            .iter()
            .filter_map(|x| self.media_item(x, &names))
            .collect())
    }

    fn media_item(&self, v: &Value, names: &Names) -> Option<MediaItem> {
        let native_id = int(v, "id")?;
        let stats = v.get("statistics").cloned().unwrap_or(Value::Null);
        let title = match self.flavor {
            Flavor::Lidarr => str_of(v, "artistName"),
            _ => str_of(v, "title"),
        }?;
        let (have, total, size) = match self.flavor {
            Flavor::Sonarr => (
                uint(&stats, "episodeFileCount").unwrap_or(0),
                uint(&stats, "episodeCount").unwrap_or(0),
                uint(&stats, "sizeOnDisk").unwrap_or(0),
            ),
            Flavor::Radarr => {
                let has = boolean(v, "hasFile").unwrap_or(false);
                let size = uint(v, "sizeOnDisk")
                    .or_else(|| uint(&stats, "sizeOnDisk"))
                    .unwrap_or(0);
                (u64::from(has), 1, size)
            }
            Flavor::Lidarr => (
                uint(&stats, "trackFileCount").unwrap_or(0),
                uint(&stats, "trackCount").unwrap_or(0),
                uint(&stats, "sizeOnDisk").unwrap_or(0),
            ),
        };
        let completion = if total > 0 {
            (have as f64 / total as f64).clamp(0.0, 1.0)
        } else {
            0.0
        };
        Some(MediaItem {
            id: format!("{}:{}", self.id, native_id),
            service_id: self.id.clone(),
            native_id,
            kind: self.flavor.media_kind(),
            sort_title: str_of(v, "sortTitle")
                .or_else(|| str_of(v, "sortName"))
                .unwrap_or_else(|| title.to_lowercase()),
            title,
            year: int(v, "year").filter(|y| *y > 0).map(|y| y as i32),
            overview: str_of(v, "overview"),
            poster_url: self.image(v, &["poster"]),
            fanart_url: self.image(v, &["fanart", "banner"]),
            monitored: boolean(v, "monitored").unwrap_or(false),
            status: str_of(v, "status").unwrap_or_default(),
            size_on_disk: size,
            completion,
            have_count: have as u32,
            total_count: total as u32,
            network: str_of(v, "network").or_else(|| str_of(v, "studio")),
            added_at: timestamp(v, "added"),
            genres: strings(v, "genres"),
            certification: str_of(v, "certification"),
            original_language: language_of(v),
            rating: score(v),
            tmdb_id: int(v, "tmdbId").filter(|id| *id > 0),
            tvdb_id: int(v, "tvdbId").filter(|id| *id > 0),
            quality_profile: int(v, "qualityProfileId")
                .and_then(|id| names.profiles.get(&id).cloned()),
            root_folder: str_of(v, "rootFolderPath"),
            tags: array(v, "tags")
                .iter()
                .filter_map(|t| names.tags.get(&t.as_i64()?).cloned())
                .collect(),
            release_date: match self.flavor {
                Flavor::Sonarr => {
                    timestamp(v, "nextAiring").or_else(|| timestamp(v, "previousAiring"))
                }
                Flavor::Radarr => ["inCinemas", "digitalRelease", "physicalRelease"]
                    .iter()
                    .filter_map(|k| timestamp(v, k))
                    .min(),
                Flavor::Lidarr => None,
            },
        })
    }

    /// Picks the first image of the given cover types. Prefers the public remote URL
    /// (TMDB/TVDB/etc.) so phones can load it without the API key.
    fn image(&self, v: &Value, types: &[&str]) -> Option<String> {
        let images = array(v, "images");
        types.iter().find_map(|t| {
            images
                .iter()
                .find(|img| str_of(img, "coverType").as_deref() == Some(*t))
                .and_then(|img| {
                    str_of(img, "remoteUrl")
                        .or_else(|| str_of(img, "url").map(|u| self.local_url(&u)))
                })
        })
    }

    fn local_url(&self, path: &str) -> String {
        if path.starts_with("http://") || path.starts_with("https://") {
            return path.to_string();
        }
        // The *arr returns paths that already include its URL base, so join to the origin.
        let sep = if path.contains('?') { '&' } else { '?' };
        format!(
            "{}{}{}apikey={}",
            self.http.origin(),
            path,
            sep,
            self.api_key
        )
    }

    // -- Queue --------------------------------------------------------------

    pub async fn queue(&self) -> Result<Vec<ArrQueueRecord>, ArrError> {
        let includes: &[(&str, &str)] = match self.flavor {
            Flavor::Sonarr => &[("includeSeries", "true"), ("includeEpisode", "true")],
            Flavor::Radarr => &[("includeMovie", "true")],
            Flavor::Lidarr => &[("includeArtist", "true"), ("includeAlbum", "true")],
        };
        let rb = self
            .req(Method::GET, "/queue")
            .query(&[("page", "1"), ("pageSize", "250")])
            .query(includes);
        let v = self.http.json(rb).await?;
        // v3+ returns a paged object; very old versions return a bare array.
        let records = v
            .get("records")
            .map(array_of)
            .unwrap_or_else(|| array_of(&v));
        Ok(records
            .iter()
            .filter_map(|r| self.queue_record(r))
            .collect())
    }

    fn queue_record(&self, r: &Value) -> Option<ArrQueueRecord> {
        let id = int(r, "id")?;
        let release = str_of(r, "title").unwrap_or_default();
        let (title, detail, media) = self.describe(r);

        let size = uint(r, "size").unwrap_or(0);
        let left = uint(r, "sizeleft").unwrap_or(0);
        let progress = (if size > 0 {
            1.0 - left as f64 / size as f64
        } else {
            0.0
        })
        .clamp(0.0, 1.0);
        let eta = str_of(r, "timeleft")
            .and_then(|t| parse_timespan(&t))
            .or_else(|| timestamp(r, "estimatedCompletionTime").map(|t| (t - now()).max(0) as u64));
        let status = arr_status(
            &str_of(r, "status").unwrap_or_default(),
            &str_of(r, "trackedDownloadState").unwrap_or_default(),
            &str_of(r, "trackedDownloadStatus").unwrap_or_default(),
        );
        let message = str_of(r, "errorMessage").or_else(|| {
            let msgs: Vec<String> = array(r, "statusMessages")
                .iter()
                .flat_map(|m| {
                    array(m, "messages")
                        .iter()
                        .filter_map(|x| x.as_str().map(str::to_owned))
                })
                .collect();
            (!msgs.is_empty()).then(|| msgs.join(" · "))
        });
        let subtitle = detail.or_else(|| title.as_ref().map(|_| release.clone()));

        Some(ArrQueueRecord {
            download_id: str_of(r, "downloadId"),
            item: QueueItem {
                id: format!("{}:q{}", self.id, id),
                service_id: self.id.clone(),
                title: title.unwrap_or_else(|| release.clone()),
                subtitle,
                release_name: Some(release).filter(|s| !s.is_empty()),
                media_kind: Some(self.flavor.media_kind()),
                poster_url: media.and_then(|m| self.image(m, &["poster", "cover"])),
                status,
                progress,
                size_bytes: size,
                remaining_bytes: left,
                eta_seconds: eta,
                speed_bps: None,
                transfer_protocol: match str_of(r, "protocol").as_deref() {
                    Some("torrent") => Some(TransferProtocol::Torrent),
                    Some("usenet") => Some(TransferProtocol::Usenet),
                    _ => None,
                },
                client_name: str_of(r, "downloadClient"),
                message,
                added_at: timestamp(r, "added"),
                arr_link: Some(ArrLink {
                    service_id: self.id.clone(),
                    queue_id: id,
                    media_id: int(r, self.flavor.media_id_field()),
                    download_id: str_of(r, "downloadId"),
                    output_path: str_of(r, "outputPath"),
                }),
                downloader_link: None,
            },
        })
    }

    /// Title, detail line ("S02E03 · Who Is Alive?", year or album) and the media object
    /// (for posters) of a queue or history record fetched with the include* flags.
    fn describe<'a>(&self, r: &'a Value) -> (Option<String>, Option<String>, Option<&'a Value>) {
        match self.flavor {
            Flavor::Sonarr => {
                let series = r.get("series");
                let ep = r.get("episode").map(|e| {
                    format!(
                        "S{:02}E{:02}{}",
                        int(e, "seasonNumber").unwrap_or(0),
                        int(e, "episodeNumber").unwrap_or(0),
                        str_of(e, "title")
                            .map(|t| format!(" · {t}"))
                            .unwrap_or_default()
                    )
                });
                (series.and_then(|s| str_of(s, "title")), ep, series)
            }
            Flavor::Radarr => {
                let movie = r.get("movie");
                (
                    movie.and_then(|m| str_of(m, "title")),
                    movie
                        .and_then(|m| int(m, "year"))
                        .filter(|y| *y > 0)
                        .map(|y| y.to_string()),
                    movie,
                )
            }
            Flavor::Lidarr => {
                let artist = r.get("artist");
                (
                    artist.and_then(|a| str_of(a, "artistName")),
                    r.get("album").and_then(|al| str_of(al, "title")),
                    artist,
                )
            }
        }
    }

    pub async fn remove_queue(&self, queue_id: i64, blocklist: bool) -> Result<(), ArrError> {
        let rb = self
            .req(Method::DELETE, &format!("/queue/{queue_id}"))
            .query(&[
                ("removeFromClient", "true"),
                ("blocklist", if blocklist { "true" } else { "false" }),
            ]);
        self.http.send(rb).await.map(|_| ())
    }

    /// Asks the *arr to try importing a finished download again.
    pub async fn retry_import(&self, link: &ArrLink) -> Result<(), ArrError> {
        let body = import_command(self.flavor, link).ok_or_else(|| {
            ArrError::unsupported(format!(
                "{} hasn't said where this download was saved, so the import can't be retried here",
                self.name
            ))
        })?;
        self.http
            .send(self.req(Method::POST, "/command").json(&body))
            .await
            .map(|_| ())
    }

    // -- History ------------------------------------------------------------

    /// Grabs, imports and failures recorded after `since`.
    pub async fn activity_since(&self, since: i64) -> Result<Vec<ActivityEvent>, ArrError> {
        let mut q = vec![("date", iso(since))];
        match self.flavor {
            Flavor::Sonarr => {
                q.push(("includeSeries", "true".into()));
                q.push(("includeEpisode", "true".into()));
            }
            Flavor::Radarr => q.push(("includeMovie", "true".into())),
            Flavor::Lidarr => {
                q.push(("includeArtist", "true".into()));
                q.push(("includeAlbum", "true".into()));
            }
        }
        let v = self
            .http
            .json(self.req(Method::GET, "/history/since").query(&q))
            .await?;
        Ok(array_of(&v)
            .iter()
            .filter_map(|r| {
                let kind = match str_of(r, "eventType")?.as_str() {
                    "grabbed" => ActivityKind::Grabbed,
                    // Sonarr / Radarr import a download folder; Lidarr reports the album.
                    "downloadFolderImported" | "downloadImported" => ActivityKind::Imported,
                    "downloadFailed" => ActivityKind::Failed,
                    _ => return None,
                };
                let at = timestamp(r, "date")?;
                if at <= since {
                    return None;
                }
                let id = int(r, "id")?;
                let release = str_of(r, "sourceTitle");
                let (title, detail, media) = self.describe(r);
                Some(ActivityEvent {
                    id: format!("{}:h{}", self.id, id),
                    service_id: self.id.clone(),
                    kind,
                    media_kind: self.flavor.media_kind(),
                    title: title
                        .or(release.clone())
                        .unwrap_or_else(|| "Unknown".into()),
                    subtitle: detail,
                    quality: r
                        .get("quality")
                        .and_then(|q| q.get("quality"))
                        .and_then(|q| str_of(q, "name")),
                    at,
                    poster_url: media.and_then(|m| self.image(m, &["poster", "cover"])),
                })
            })
            .collect())
    }

    // -- Wanted -------------------------------------------------------------

    /// Monitored items that are missing, or with `cutoff` set, on disk in a quality
    /// below the profile's cutoff. Sonarr and Lidarr give the newest 100.
    pub async fn wanted(&self, cutoff: bool) -> Result<Vec<WantedItem>, ArrError> {
        // Radarr's movie list has all this, on every version.
        if self.flavor == Flavor::Radarr {
            let v = self.http.json(self.req(Method::GET, "/movie")).await?;
            let list = v
                .as_array()
                .ok_or_else(|| self.http.parse_err("expected a list"))?;
            return Ok(list
                .iter()
                .filter(|x| boolean(x, "monitored").unwrap_or(false))
                .filter(|x| {
                    let has = boolean(x, "hasFile").unwrap_or(false);
                    if cutoff {
                        has && x
                            .get("movieFile")
                            .and_then(|f| boolean(f, "qualityCutoffNotMet"))
                            .unwrap_or(false)
                    } else {
                        !has && boolean(x, "isAvailable").unwrap_or(true)
                    }
                })
                .filter_map(|x| {
                    let id = int(x, "id")?;
                    Some(WantedItem {
                        id: format!("{}:w{}", self.id, id),
                        service_id: self.id.clone(),
                        kind: MediaKind::Movie,
                        title: str_of(x, "title")?,
                        subtitle: int(x, "year")
                            .filter(|y| *y > 0)
                            .map(|y| y.to_string())
                            .unwrap_or_default(),
                        date: timestamp(x, "digitalRelease")
                            .or_else(|| timestamp(x, "physicalRelease"))
                            .or_else(|| timestamp(x, "inCinemas")),
                        poster_url: self.image(x, &["poster"]),
                        target_id: id,
                    })
                })
                .collect());
        }
        let path = if cutoff {
            "/wanted/cutoff"
        } else {
            "/wanted/missing"
        };
        let (sort, include) = match self.flavor {
            Flavor::Sonarr => ("airDateUtc", "includeSeries"),
            _ => ("releaseDate", "includeArtist"),
        };
        let v = self
            .http
            .json(self.req(Method::GET, path).query(&[
                ("page", "1"),
                ("pageSize", "100"),
                ("sortKey", sort),
                ("sortDirection", "descending"),
                ("monitored", "true"),
                (include, "true"),
            ]))
            .await?;
        Ok(array(&v, "records")
            .iter()
            .filter_map(|x| {
                let id = int(x, "id")?;
                let parent = match self.flavor {
                    Flavor::Sonarr => x.get("series"),
                    _ => x.get("artist"),
                };
                let (title, subtitle, date) = if self.flavor == Flavor::Sonarr {
                    (
                        parent.and_then(|s| str_of(s, "title")),
                        format!(
                            "S{:02}E{:02}{}",
                            int(x, "seasonNumber").unwrap_or(0),
                            int(x, "episodeNumber").unwrap_or(0),
                            str_of(x, "title")
                                .map(|t| format!(" · {t}"))
                                .unwrap_or_default()
                        ),
                        timestamp(x, "airDateUtc"),
                    )
                } else {
                    (
                        parent.and_then(|a| str_of(a, "artistName")),
                        str_of(x, "title").unwrap_or_default(),
                        timestamp(x, "releaseDate"),
                    )
                };
                Some(WantedItem {
                    id: format!("{}:w{}", self.id, id),
                    service_id: self.id.clone(),
                    kind: self.flavor.media_kind(),
                    title: title.unwrap_or_else(|| "Unknown".into()),
                    subtitle,
                    date,
                    poster_url: parent.and_then(|p| self.image(p, &["poster"])),
                    target_id: id,
                })
            })
            .collect())
    }

    // -- Calendar -----------------------------------------------------------

    pub async fn calendar(
        &self,
        start: i64,
        end: i64,
        unmonitored: bool,
    ) -> Result<Vec<CalendarEntry>, ArrError> {
        let mut q = vec![
            ("start", iso(start)),
            ("end", iso(end)),
            ("unmonitored", unmonitored.to_string()),
        ];
        match self.flavor {
            Flavor::Sonarr => q.push(("includeSeries", "true".to_string())),
            Flavor::Lidarr => q.push(("includeArtist", "true".to_string())),
            Flavor::Radarr => {}
        }
        let v = self
            .http
            .json(self.req(Method::GET, "/calendar").query(&q))
            .await?;
        let list = v
            .as_array()
            .ok_or_else(|| self.http.parse_err("expected a list"))?;
        let mut out = Vec::new();
        for x in list {
            self.calendar_entries(x, start, end, &mut out);
        }
        Ok(out)
    }

    fn calendar_entries(&self, v: &Value, start: i64, end: i64, out: &mut Vec<CalendarEntry>) {
        let Some(native) = int(v, "id") else { return };
        match self.flavor {
            Flavor::Sonarr => {
                let Some(air) = timestamp(v, "airDateUtc") else {
                    return;
                };
                let series = v.get("series");
                out.push(CalendarEntry {
                    id: format!("{}:e{}", self.id, native),
                    service_id: self.id.clone(),
                    kind: MediaKind::Series,
                    title: series
                        .and_then(|s| str_of(s, "title"))
                        .unwrap_or_else(|| "Unknown series".into()),
                    subtitle: format!(
                        "S{:02}E{:02}{}",
                        int(v, "seasonNumber").unwrap_or(0),
                        int(v, "episodeNumber").unwrap_or(0),
                        str_of(v, "title")
                            .map(|t| format!(" · {t}"))
                            .unwrap_or_default()
                    ),
                    air_date: air,
                    has_file: boolean(v, "hasFile").unwrap_or(false),
                    poster_url: series.and_then(|s| self.image(s, &["poster"])),
                    media_id: int(v, "seriesId"),
                    monitored: boolean(v, "monitored").unwrap_or(true),
                });
            }
            Flavor::Radarr => {
                let title = str_of(v, "title").unwrap_or_else(|| "Unknown movie".into());
                for (key, label) in [
                    ("inCinemas", "In cinemas"),
                    ("digitalRelease", "Digital release"),
                    ("physicalRelease", "Physical release"),
                ] {
                    let Some(t) = timestamp(v, key) else { continue };
                    if t < start || t > end {
                        continue;
                    }
                    out.push(CalendarEntry {
                        id: format!("{}:m{}:{}", self.id, native, key),
                        service_id: self.id.clone(),
                        kind: MediaKind::Movie,
                        title: title.clone(),
                        subtitle: label.to_string(),
                        air_date: t,
                        has_file: boolean(v, "hasFile").unwrap_or(false),
                        poster_url: self.image(v, &["poster"]),
                        media_id: Some(native),
                        monitored: boolean(v, "monitored").unwrap_or(true),
                    });
                }
            }
            Flavor::Lidarr => {
                let Some(t) = timestamp(v, "releaseDate") else {
                    return;
                };
                let artist = v.get("artist");
                let stats = v.get("statistics");
                out.push(CalendarEntry {
                    id: format!("{}:a{}", self.id, native),
                    service_id: self.id.clone(),
                    kind: MediaKind::Artist,
                    title: artist
                        .and_then(|a| str_of(a, "artistName"))
                        .unwrap_or_else(|| "Unknown artist".into()),
                    subtitle: str_of(v, "title").unwrap_or_default(),
                    air_date: t,
                    has_file: stats
                        .and_then(|s| num(s, "percentOfTracks"))
                        .is_some_and(|p| p >= 100.0),
                    poster_url: self
                        .image(v, &["cover"])
                        .or_else(|| artist.and_then(|a| self.image(a, &["poster"]))),
                    media_id: int(v, "artistId"),
                    monitored: boolean(v, "monitored").unwrap_or(true),
                });
            }
        }
    }

    // -- Search & add -------------------------------------------------------

    pub async fn lookup(&self, term: &str) -> Result<Vec<SearchResult>, ArrError> {
        let path = format!("/{}/lookup", self.flavor.resource());
        let v = self
            .http
            .json(self.req(Method::GET, &path).query(&[("term", term)]))
            .await?;
        Ok(array_of(&v)
            .iter()
            .filter_map(|x| self.search_result(x))
            .collect())
    }

    fn search_result(&self, x: &Value) -> Option<SearchResult> {
        let title = match self.flavor {
            Flavor::Lidarr => str_of(x, "artistName"),
            _ => str_of(x, "title"),
        }?;
        let remote_id = match self.flavor {
            Flavor::Sonarr => int(x, "tvdbId").map(|i| i.to_string()),
            Flavor::Radarr => int(x, "tmdbId").map(|i| i.to_string()),
            Flavor::Lidarr => str_of(x, "foreignArtistId"),
        }
        .unwrap_or_default();
        Some(SearchResult {
            service_id: self.id.clone(),
            kind: self.flavor.media_kind(),
            title,
            year: int(x, "year").filter(|y| *y > 0).map(|y| y as i32),
            overview: str_of(x, "overview"),
            poster_url: self.image(x, &["poster", "cover"]),
            remote_id,
            already_added: int(x, "id").is_some_and(|id| id > 0),
            genres: strings(x, "genres"),
            certification: str_of(x, "certification"),
            original_language: language_of(x),
            rating: score(x),
            runtime_mins: uint(x, "runtime").filter(|m| *m > 0).map(|m| m as u32),
            status: str_of(x, "status"),
            payload: x.to_string(),
        })
    }

    /// Radarr's lookup of one movie by TMDB id, ready for [`ArrClient::add`].
    pub async fn lookup_movie(&self, tmdb_id: i64) -> Result<Option<SearchResult>, ArrError> {
        let rb = self
            .req(Method::GET, "/movie/lookup/tmdb")
            .query(&[("tmdbId", tmdb_id.to_string())]);
        let v = self.http.json(rb).await?;
        Ok(self.search_result(&v))
    }

    // -- Discover -----------------------------------------------------------

    /// Every series / movie in this *arr by TMDB and TVDB id, to mark titles the user already has.
    pub async fn owned(&self) -> Result<Vec<Owned>, ArrError> {
        let path = format!("/{}", self.flavor.resource());
        let v = self.http.json(self.req(Method::GET, &path)).await?;
        let list = v
            .as_array()
            .ok_or_else(|| self.http.parse_err("expected a list"))?;
        Ok(list
            .iter()
            .filter_map(|x| {
                let stats = x.get("statistics");
                Some(Owned {
                    native_id: int(x, "id")?,
                    tmdb_id: int(x, "tmdbId").filter(|id| *id > 0),
                    tvdb_id: int(x, "tvdbId").filter(|id| *id > 0),
                    has_files: match self.flavor {
                        Flavor::Radarr => boolean(x, "hasFile").unwrap_or(false),
                        Flavor::Sonarr => {
                            stats.and_then(|s| uint(s, "episodeFileCount")).unwrap_or(0) > 0
                        }
                        Flavor::Lidarr => {
                            stats.and_then(|s| uint(s, "trackFileCount")).unwrap_or(0) > 0
                        }
                    },
                })
            })
            .collect())
    }

    /// Radarr's own Discover lists: TMDB trending and popular (Radarr 5+), recommendations
    /// from the user's library, and the user's import lists. No key beyond Radarr's.
    pub async fn discover_rows(&self) -> Result<Vec<DiscoverRow>, ArrError> {
        if self.flavor != Flavor::Radarr {
            return Ok(Vec::new());
        }
        let rb = self.req(Method::GET, "/importlist/movie").query(&[
            ("includeRecommendations", "true"),
            ("includeTrending", "true"),
            ("includePopular", "true"),
        ]);
        let v = self.http.json(rb).await?;
        let mut rows: Vec<DiscoverRow> = [
            ("radarr-trending", "Trending movies"),
            ("radarr-popular", "Popular movies"),
            ("radarr-recommended", "Recommended for you"),
            ("radarr-lists", "From your lists"),
        ]
        .iter()
        .map(|(id, title)| DiscoverRow {
            id: (*id).to_string(),
            title: (*title).to_string(),
            items: Vec::new(),
        })
        .collect();
        for x in array_of(&v) {
            if boolean(x, "isExcluded").unwrap_or(false) {
                continue;
            }
            let Some(title) = self.discover_title(x) else {
                continue;
            };
            let flags = [
                boolean(x, "isTrending").unwrap_or(false),
                boolean(x, "isPopular").unwrap_or(false),
                boolean(x, "isRecommendation").unwrap_or(false),
            ];
            let from_list = !flags.contains(&true);
            for (row, on) in rows.iter_mut().zip(flags.into_iter().chain([from_list])) {
                if on && row.items.len() < 40 {
                    row.items.push(title.clone());
                }
            }
        }
        rows.retain(|r| !r.items.is_empty());
        Ok(rows)
    }

    fn discover_title(&self, x: &Value) -> Option<DiscoverTitle> {
        Some(DiscoverTitle {
            kind: MediaKind::Movie,
            tmdb_id: int(x, "tmdbId").filter(|id| *id > 0)?,
            tvdb_id: None,
            title: str_of(x, "title")?,
            year: int(x, "year").filter(|y| *y > 0).map(|y| y as i32),
            overview: str_of(x, "overview"),
            poster_url: str_of(x, "remotePoster").or_else(|| self.image(x, &["poster"])),
            backdrop_url: self.image(x, &["fanart"]),
            rating: score(x),
            genres: strings(x, "genres"),
            certification: str_of(x, "certification"),
            original_language: language_of(x),
            release_date: ["digitalRelease", "physicalRelease", "inCinemas"]
                .iter()
                .find_map(|k| str_of(x, k)?.get(..10).map(str::to_owned)),
            popularity: num(x, "popularity"),
            state: if boolean(x, "isExisting").unwrap_or(false) {
                DiscoverState::Wanted
            } else {
                DiscoverState::Missing
            },
            library_id: None,
            seerr_id: None,
        })
    }

    pub async fn add_context(&self) -> Result<AddContext, ArrError> {
        let (profiles, roots) = futures::try_join!(
            self.http.json(self.req(Method::GET, "/qualityprofile")),
            self.http.json(self.req(Method::GET, "/rootfolder")),
        )?;
        let metadata_profiles = if self.flavor == Flavor::Lidarr {
            profiles_of(
                &self
                    .http
                    .json(self.req(Method::GET, "/metadataprofile"))
                    .await?,
            )
        } else {
            Vec::new()
        };
        Ok(AddContext {
            quality_profiles: profiles_of(&profiles),
            metadata_profiles,
            root_folders: array_of(&roots)
                .iter()
                .filter_map(|x| {
                    Some(RootFolder {
                        id: int(x, "id")?,
                        path: str_of(x, "path")?,
                        free_space: uint(x, "freeSpace"),
                    })
                })
                .collect(),
        })
    }

    pub async fn add(&self, payload: &str, req: &AddRequest) -> Result<MediaItem, ArrError> {
        let mut body: Value = serde_json::from_str(payload)
            .map_err(|e| ArrError::config(format!("invalid search result payload: {e}")))?;
        let obj = body
            .as_object_mut()
            .ok_or_else(|| ArrError::config("search result payload is not an object"))?;
        let monitor = if req.monitored {
            req.monitor.as_deref().unwrap_or("all")
        } else {
            "none"
        };
        obj.insert("qualityProfileId".into(), json!(req.quality_profile_id));
        obj.insert("rootFolderPath".into(), json!(req.root_folder_path));
        obj.insert("monitored".into(), json!(req.monitored));
        match self.flavor {
            Flavor::Sonarr => {
                obj.insert("seasonFolder".into(), json!(true));
                obj.insert(
                    "addOptions".into(),
                    json!({ "monitor": monitor, "searchForMissingEpisodes": req.search_now }),
                );
            }
            Flavor::Radarr => {
                match req.minimum_availability.as_deref() {
                    Some(m) => {
                        obj.insert("minimumAvailability".into(), json!(m));
                    }
                    None => {
                        obj.entry("minimumAvailability")
                            .or_insert(json!("released"));
                    }
                }
                obj.insert(
                    "addOptions".into(),
                    json!({ "searchForMovie": req.search_now }),
                );
            }
            Flavor::Lidarr => {
                let mp = req
                    .metadata_profile_id
                    .ok_or_else(|| ArrError::config("Lidarr needs a metadata profile"))?;
                obj.insert("metadataProfileId".into(), json!(mp));
                obj.insert(
                    "addOptions".into(),
                    json!({ "monitor": monitor, "searchForMissingAlbums": req.search_now }),
                );
            }
        }
        let path = format!("/{}", self.flavor.resource());
        let created = self
            .http
            .json(self.req(Method::POST, &path).json(&body))
            .await?;
        self.media_item(&created, &Names::default())
            .ok_or_else(|| self.http.parse_err("unexpected response after adding"))
    }

    // -- Releases & episodes ------------------------------------------------

    /// Interactive search. `target_id` is an episode (Sonarr), movie (Radarr) or album (Lidarr) id.
    pub async fn releases(&self, target_id: i64) -> Result<Vec<Release>, ArrError> {
        let key = match self.flavor {
            Flavor::Sonarr => "episodeId",
            Flavor::Radarr => "movieId",
            Flavor::Lidarr => "albumId",
        };
        let rb = self
            .req(Method::GET, "/release")
            .query(&[(key, target_id.to_string())]);
        let v = self.http.json(rb).await?;
        Ok(array_of(&v)
            .iter()
            .filter_map(|x| {
                let age_hours = uint(x, "ageHours").or_else(|| uint(x, "age").map(|d| d * 24));
                Some(Release {
                    service_id: self.id.clone(),
                    guid: str_of(x, "guid")?,
                    indexer_id: int(x, "indexerId").unwrap_or(0),
                    title: str_of(x, "title").unwrap_or_default(),
                    quality: x
                        .get("quality")
                        .and_then(|q| q.get("quality"))
                        .and_then(|q| str_of(q, "name"))
                        .unwrap_or_default(),
                    size_bytes: uint(x, "size").unwrap_or(0),
                    protocol: match str_of(x, "protocol").as_deref() {
                        Some("torrent") => Some(TransferProtocol::Torrent),
                        Some("usenet") => Some(TransferProtocol::Usenet),
                        _ => None,
                    },
                    seeders: uint(x, "seeders").map(|n| n as u32),
                    age_hours: age_hours.unwrap_or(0),
                    indexer: str_of(x, "indexer").unwrap_or_default(),
                    rejected: boolean(x, "rejected").unwrap_or(false),
                    rejections: array(x, "rejections")
                        .iter()
                        .filter_map(|r| r.as_str().map(str::to_owned))
                        .collect(),
                    payload: x.to_string(),
                })
            })
            .collect())
    }

    pub async fn grab(&self, release: &Release) -> Result<(), ArrError> {
        let body = json!({ "guid": release.guid, "indexerId": release.indexer_id });
        self.http
            .send(self.req(Method::POST, "/release").json(&body))
            .await
            .map(|_| ())
    }

    pub async fn episodes(&self, series_id: i64) -> Result<Vec<Episode>, ArrError> {
        if self.flavor != Flavor::Sonarr {
            return Err(ArrError::unsupported("Only Sonarr has episodes"));
        }
        let rb = self
            .req(Method::GET, "/episode")
            .query(&[("seriesId", series_id.to_string())]);
        let v = self.http.json(rb).await?;
        Ok(array_of(&v)
            .iter()
            .filter_map(|x| {
                Some(Episode {
                    id: int(x, "id")?,
                    service_id: self.id.clone(),
                    series_id,
                    season: int(x, "seasonNumber").unwrap_or(0) as i32,
                    number: int(x, "episodeNumber").unwrap_or(0) as i32,
                    title: str_of(x, "title").unwrap_or_else(|| "TBA".into()),
                    air_date: timestamp(x, "airDateUtc").or_else(|| timestamp(x, "airDate")),
                    has_file: boolean(x, "hasFile").unwrap_or(false),
                    monitored: boolean(x, "monitored").unwrap_or(false),
                })
            })
            .collect())
    }

    /// Asks the *arr to search indexers for everything missing on this item.
    pub async fn search_item(&self, native_id: i64) -> Result<(), ArrError> {
        let body = match self.flavor {
            Flavor::Sonarr => json!({ "name": "SeriesSearch", "seriesId": native_id }),
            Flavor::Radarr => json!({ "name": "MoviesSearch", "movieIds": [native_id] }),
            Flavor::Lidarr => json!({ "name": "ArtistSearch", "artistId": native_id }),
        };
        self.http
            .send(self.req(Method::POST, "/command").json(&body))
            .await
            .map(|_| ())
    }
}

/// What a library item's ids stand for.
#[derive(Default)]
struct Names {
    profiles: HashMap<i64, String>,
    tags: HashMap<i64, String>,
}

fn names_by_id(v: &Value, key: &str) -> HashMap<i64, String> {
    array_of(v)
        .iter()
        .filter_map(|x| Some((int(x, "id")?, str_of(x, key)?)))
        .collect()
}

fn profiles_of(v: &Value) -> Vec<Profile> {
    array_of(v)
        .iter()
        .filter_map(|x| {
            Some(Profile {
                id: int(x, "id")?,
                name: str_of(x, "name")?,
            })
        })
        .collect()
}

/// The scan command that imports one finished download, as the *arr's own
/// "retry" does. `None` when the *arr gave no output path to scan.
fn import_command(flavor: Flavor, link: &ArrLink) -> Option<Value> {
    let path = link.output_path.as_deref().filter(|p| !p.is_empty())?;
    let name = match flavor {
        Flavor::Sonarr => "DownloadedEpisodesScan",
        Flavor::Radarr => "DownloadedMoviesScan",
        Flavor::Lidarr => "DownloadedAlbumsScan",
    };
    let mut body = json!({ "name": name, "path": path, "importMode": "Auto" });
    if let Some(id) = &link.download_id {
        body["downloadClientId"] = json!(id);
    }
    Some(body)
}

fn arr_status(status: &str, state: &str, tracked: &str) -> QueueStatus {
    match state {
        "imported" => return QueueStatus::Completed,
        "failedPending" | "failed" => return QueueStatus::Failed,
        _ => {}
    }
    // A blocked import ("No files found are eligible for import") is reported as
    // importPending/importBlocked plus a warning, so the warning has to win.
    match tracked {
        "error" => return QueueStatus::Failed,
        "warning" => return QueueStatus::Warning,
        _ => {}
    }
    if matches!(state, "importPending" | "importing" | "importBlocked") {
        return QueueStatus::Importing;
    }
    match status.to_ascii_lowercase().as_str() {
        "downloading" => QueueStatus::Downloading,
        "paused" => QueueStatus::Paused,
        "queued" | "delay" | "downloadclientunavailable" => QueueStatus::Queued,
        "completed" => QueueStatus::Completed,
        "failed" => QueueStatus::Failed,
        "warning" => QueueStatus::Warning,
        _ => QueueStatus::Unknown,
    }
}

fn language_of(v: &Value) -> Option<String> {
    v.get("originalLanguage").and_then(|l| str_of(l, "name"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn link(path: Option<&str>) -> ArrLink {
        ArrLink {
            service_id: "sonarr".into(),
            queue_id: 1,
            media_id: Some(7),
            download_id: Some("ABC".into()),
            output_path: path.map(Into::into),
        }
    }

    #[test]
    fn blocked_imports_are_warnings_not_importing() {
        assert_eq!(
            arr_status("completed", "importPending", "warning"),
            QueueStatus::Warning
        );
        assert_eq!(
            arr_status("completed", "importBlocked", "warning"),
            QueueStatus::Warning
        );
        assert_eq!(
            arr_status("completed", "importPending", "ok"),
            QueueStatus::Importing
        );
        assert_eq!(
            arr_status("completed", "importing", "error"),
            QueueStatus::Failed
        );
        assert_eq!(
            arr_status("completed", "imported", "warning"),
            QueueStatus::Completed
        );
        assert_eq!(
            arr_status("downloading", "downloading", "ok"),
            QueueStatus::Downloading
        );
    }

    #[test]
    fn import_command_scans_the_download_folder() {
        let body = import_command(Flavor::Radarr, &link(Some("/dl/Movie.2024"))).unwrap();
        assert_eq!(body["name"], "DownloadedMoviesScan");
        assert_eq!(body["path"], "/dl/Movie.2024");
        assert_eq!(body["downloadClientId"], "ABC");
        assert_eq!(body["importMode"], "Auto");
        assert_eq!(
            import_command(Flavor::Sonarr, &link(Some("/x"))).unwrap()["name"],
            "DownloadedEpisodesScan"
        );
        assert!(import_command(Flavor::Sonarr, &link(None)).is_none());
        assert!(import_command(Flavor::Sonarr, &link(Some(""))).is_none());
    }
}
