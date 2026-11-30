//! Jellyseerr / Overseerr (v1 API): list, approve and decline requests, search TMDB and request titles.

use crate::{error::ArrError, http::Http, json::*, model::*};
use futures::future::join_all;
use reqwest::{Method, RequestBuilder};
use serde_json::{json, Value};
use std::collections::HashMap;

const TMDB_POSTER: &str = "https://image.tmdb.org/t/p/w342";

#[derive(Clone)]
pub(crate) struct SeerrClient {
    pub id: String,
    pub name: String,
    http: Http,
    api_key: String,
}

impl SeerrClient {
    pub fn new(cfg: &ServiceConfig) -> Result<Self, ArrError> {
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
            http: Http::new(&cfg.base_url, &cfg.name, false)?,
            api_key,
        })
    }

    fn req(&self, method: Method, path: &str) -> RequestBuilder {
        self.http
            .request(method, &format!("/api/v1{path}"))
            .header("X-Api-Key", self.api_key.as_str())
    }

    pub async fn version(&self) -> Result<String, ArrError> {
        // /status is public, so also hit an endpoint that checks the key.
        let (status, me) = futures::join!(
            self.http.json(self.req(Method::GET, "/status")),
            self.http.json(self.req(Method::GET, "/auth/me")),
        );
        me?;
        Ok(str_of(&status?, "version").unwrap_or_else(|| "unknown".into()))
    }

    /// The 50 most recent requests, newest first, with titles and posters filled in from TMDB.
    pub async fn requests(&self) -> Result<Vec<MediaRequest>, ArrError> {
        let rb = self.req(Method::GET, "/request").query(&[
            ("take", "50"),
            ("skip", "0"),
            ("filter", "all"),
            ("sort", "added"),
        ]);
        let v = self.http.json(rb).await?;
        let results = array(&v, "results");

        // The request list carries only TMDB ids; look each title up once.
        let mut keys: Vec<(MediaKind, i64)> = results
            .iter()
            .filter_map(|r| {
                let media = r.get("media")?;
                Some((
                    media_kind(&str_of(r, "type").or_else(|| str_of(media, "mediaType"))?)?,
                    int(media, "tmdbId")?,
                ))
            })
            .collect();
        keys.sort_by_key(|(k, id)| (*k as u8, *id));
        keys.dedup();
        let details = join_all(keys.iter().map(|(k, id)| self.details(*k, *id))).await;
        let details: HashMap<(MediaKind, i64), Value> = keys
            .into_iter()
            .zip(details)
            .filter_map(|(k, d)| Some((k, d.ok()?)))
            .collect();

        Ok(results
            .iter()
            .filter_map(|r| self.request(r, &details))
            .collect())
    }

    fn request(
        &self,
        r: &Value,
        details: &HashMap<(MediaKind, i64), Value>,
    ) -> Option<MediaRequest> {
        let native_id = int(r, "id")?;
        let media = r.get("media")?;
        let kind = media_kind(&str_of(r, "type").or_else(|| str_of(media, "mediaType"))?)?;
        let tmdb_id = int(media, "tmdbId")?;
        let d = details.get(&(kind, tmdb_id));
        let user = r.get("requestedBy");
        Some(MediaRequest {
            id: format!("{}:{}", self.id, native_id),
            service_id: self.id.clone(),
            native_id,
            kind,
            tmdb_id,
            title: d
                .and_then(title_of)
                .unwrap_or_else(|| format!("TMDB {tmdb_id}")),
            year: d.and_then(year_of),
            poster_url: d.and_then(poster_of),
            status: match int(r, "status") {
                Some(2) => RequestStatus::Approved,
                Some(3) => RequestStatus::Declined,
                Some(4) => RequestStatus::Failed,
                Some(5) => RequestStatus::Completed,
                _ => RequestStatus::Pending,
            },
            availability: availability(int(media, "status")),
            requested_by: user
                .and_then(|u| {
                    str_of(u, "displayName")
                        .or_else(|| str_of(u, "username"))
                        .or_else(|| str_of(u, "jellyfinUsername"))
                        .or_else(|| str_of(u, "plexUsername"))
                        .or_else(|| str_of(u, "email"))
                })
                .unwrap_or_else(|| "Someone".into()),
            requested_at: timestamp(r, "createdAt"),
            seasons: array(r, "seasons")
                .iter()
                .filter_map(|s| int(s, "seasonNumber").map(|n| n as i32))
                .collect(),
            is_4k: boolean(r, "is4k").unwrap_or(false),
        })
    }

    async fn details(&self, kind: MediaKind, tmdb_id: i64) -> Result<Value, ArrError> {
        let path = match kind {
            MediaKind::Movie => format!("/movie/{tmdb_id}"),
            _ => format!("/tv/{tmdb_id}"),
        };
        self.http.json(self.req(Method::GET, &path)).await
    }

    pub async fn approve(&self, native_id: i64) -> Result<(), ArrError> {
        let path = format!("/request/{native_id}/approve");
        self.http
            .send(self.req(Method::POST, &path))
            .await
            .map(|_| ())
    }

    pub async fn decline(&self, native_id: i64) -> Result<(), ArrError> {
        let path = format!("/request/{native_id}/decline");
        self.http
            .send(self.req(Method::POST, &path))
            .await
            .map(|_| ())
    }

    pub async fn delete(&self, native_id: i64) -> Result<(), ArrError> {
        let path = format!("/request/{native_id}");
        self.http
            .send(self.req(Method::DELETE, &path))
            .await
            .map(|_| ())
    }

    /// Movies and shows matching `term` (people are skipped).
    pub async fn search(&self, term: &str) -> Result<Vec<DiscoverItem>, ArrError> {
        // Overseerr rejects '+' for spaces, so encode the query by hand (reqwest's .query uses '+').
        let path = format!("/search?query={}&page=1", encode(term));
        let v = self.http.json(self.req(Method::GET, &path)).await?;
        Ok(array(&v, "results")
            .iter()
            .filter_map(|x| {
                let kind = media_kind(&str_of(x, "mediaType")?)?;
                Some(DiscoverItem {
                    service_id: self.id.clone(),
                    kind,
                    tmdb_id: int(x, "id")?,
                    title: title_of(x)?,
                    year: year_of(x),
                    overview: str_of(x, "overview"),
                    poster_url: poster_of(x),
                    availability: availability(x.get("mediaInfo").and_then(|m| int(m, "status"))),
                })
            })
            .collect())
    }

    /// Requests a movie, or every season of a show.
    pub async fn request_media(&self, kind: MediaKind, tmdb_id: i64) -> Result<(), ArrError> {
        let body = match kind {
            MediaKind::Movie => json!({ "mediaType": "movie", "mediaId": tmdb_id }),
            MediaKind::Series => json!({ "mediaType": "tv", "mediaId": tmdb_id, "seasons": "all" }),
            MediaKind::Artist => {
                return Err(ArrError::unsupported("Jellyseerr can't request music"));
            }
        };
        self.http
            .send(self.req(Method::POST, "/request").json(&body))
            .await
            .map(|_| ())
    }
}

fn media_kind(t: &str) -> Option<MediaKind> {
    match t {
        "movie" => Some(MediaKind::Movie),
        "tv" => Some(MediaKind::Series),
        _ => None,
    }
}

fn availability(status: Option<i64>) -> Availability {
    match status {
        Some(2) => Availability::Pending,
        Some(3) => Availability::Processing,
        Some(4) => Availability::Partial,
        Some(5) => Availability::Available,
        _ => Availability::Unknown,
    }
}

fn title_of(v: &Value) -> Option<String> {
    str_of(v, "title").or_else(|| str_of(v, "name"))
}

fn year_of(v: &Value) -> Option<i32> {
    str_of(v, "releaseDate")
        .or_else(|| str_of(v, "firstAirDate"))
        .and_then(|d| d.get(..4)?.parse().ok())
}

fn poster_of(v: &Value) -> Option<String> {
    str_of(v, "posterPath").map(|p| format!("{TMDB_POSTER}{p}"))
}

/// RFC 3986 percent-encoding (spaces become %20).
fn encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_spaces_as_percent_20() {
        assert_eq!(encode("the bear & co"), "the%20bear%20%26%20co");
        assert_eq!(encode("Amélie"), "Am%C3%A9lie");
    }
}
