//! Jellyseerr / Overseerr (v1 API): list, approve and decline requests, search TMDB and request titles.

use crate::{error::ArrError, http::Http, json::*, model::*};
use futures::{future::join_all, stream, StreamExt};
use reqwest::{Method, RequestBuilder};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    sync::{Arc, Mutex},
};

const TMDB_POSTER: &str = "https://image.tmdb.org/t/p/w342";
const TMDB_BACKDROP: &str = "https://image.tmdb.org/t/p/w1280";

/// Rows of the Discover screen: id, title and Jellyseerr discover endpoint.
const SECTIONS: &[(&str, &str, &str)] = &[
    ("trending", "Trending now", "/discover/trending"),
    ("popular-movies", "Popular movies", "/discover/movies"),
    ("popular-series", "Popular series", "/discover/tv"),
    (
        "upcoming-movies",
        "Upcoming movies",
        "/discover/movies/upcoming",
    ),
    (
        "upcoming-series",
        "Upcoming series",
        "/discover/tv/upcoming",
    ),
    ("genre-movie-28", "Action", "/discover/movies/genre/28"),
    ("genre-movie-35", "Comedy", "/discover/movies/genre/35"),
    (
        "genre-tv-10765",
        "Sci-fi and fantasy series",
        "/discover/tv/genre/10765",
    ),
    (
        "genre-movie-99",
        "Documentaries",
        "/discover/movies/genre/99",
    ),
];

#[derive(Clone)]
pub(crate) struct SeerrClient {
    pub id: String,
    pub name: String,
    http: Http,
    api_key: String,
    /// Age ratings already looked up. They practically never change.
    ratings: Arc<Mutex<HashMap<(MediaKind, i64), Option<String>>>>,
}

impl SeerrClient {
    pub(crate) fn http(&self) -> &Http {
        &self.http
    }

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
            http: Http::from_config(cfg, false)?,
            api_key,
            ratings: Arc::default(),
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

    /// The `take` most recent requests, newest first, with titles and posters filled in from
    /// TMDB, and whether there are older ones.
    pub async fn requests(&self, take: u32) -> Result<(Vec<MediaRequest>, bool), ArrError> {
        let rb = self.req(Method::GET, "/request").query(&[
            ("take", take.to_string().as_str()),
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

        let total = v.get("pageInfo").and_then(|p| uint(p, "results"));
        Ok((
            results
                .iter()
                .filter_map(|r| self.request(r, &details))
                .collect(),
            total.is_some_and(|n| n > u64::from(take)),
        ))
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
            .filter(|x| !is_adult(x))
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
                    rating: num(x, "voteAverage").filter(|r| *r > 0.0),
                    original_language: language_of(x),
                    genres: genres_of(x),
                    certification: None,
                })
            })
            .collect())
    }

    /// Trending, popular, upcoming and genre rows from Jellyseerr's discover endpoints
    /// (TMDB data, so no key beyond Jellyseerr's own). Empty rows are dropped; fails only
    /// when every row failed.
    pub async fn discover_rows(&self) -> Result<Vec<DiscoverRow>, ArrError> {
        let results = join_all(SECTIONS.iter().map(|(_, _, path)| {
            self.http
                .json(self.req(Method::GET, path).query(&[("page", "1")]))
        }))
        .await;
        let mut rows = Vec::new();
        let mut first_error = None;
        for ((id, title, _), r) in SECTIONS.iter().zip(results) {
            match r {
                Ok(v) => {
                    let items: Vec<DiscoverTitle> = array(&v, "results")
                        .iter()
                        .filter_map(|x| self.discover_title(x))
                        .collect();
                    if !items.is_empty() {
                        rows.push(DiscoverRow {
                            id: (*id).to_string(),
                            title: (*title).to_string(),
                            items,
                        });
                    }
                }
                Err(e) => {
                    first_error.get_or_insert(e);
                }
            }
        }
        match first_error {
            Some(e) if rows.is_empty() => Err(e),
            _ => Ok(rows),
        }
    }

    /// One more page of the Discover row `row_id`.
    pub async fn discover_page(
        &self,
        row_id: &str,
        page: u32,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        let path = SECTIONS
            .iter()
            .find(|(id, _, _)| *id == row_id)
            .map(|(_, _, path)| *path)
            .ok_or_else(|| ArrError::unsupported("That list has no more pages"))?;
        let rb = self
            .req(Method::GET, path)
            .query(&[("page", page.to_string())]);
        let v = self.http.json(rb).await?;
        Ok(array(&v, "results")
            .iter()
            .filter_map(|x| self.discover_title(x))
            .collect())
    }

    /// One page of a filtered listing, straight from TMDB's whole catalogue.
    pub async fn browse(
        &self,
        q: &DiscoverQuery,
        page: u32,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        let movie = q.kind == MediaKind::Movie;
        let mut params = vec![("page", page.to_string())];
        if !q.genre.is_empty() {
            // Movies and shows have different genres; a missing one matches nothing.
            let Some(id) = genre_id(q.kind, &q.genre) else {
                return Ok(Vec::new());
            };
            params.push(("genre", id.to_string()));
        }
        if !q.language.is_empty() {
            params.push(("language", language_code(&q.language)));
        }
        if q.min_rating > 0 {
            params.push(("voteAverageGte", q.min_rating.to_string()));
        }
        let (from, until) = if movie {
            ("primaryReleaseDateGte", "primaryReleaseDateLte")
        } else {
            ("firstAirDateGte", "firstAirDateLte")
        };
        if q.since_year > 0 {
            params.push((from, format!("{}-01-01", q.since_year)));
        }
        let sort = match q.sort.as_str() {
            "rating" => {
                // A lone 10/10 vote shouldn't top the list.
                params.push(("voteCountGte", "100".into()));
                "vote_average.desc"
            }
            "newest" => {
                params.push((until, iso(now()).chars().take(10).collect()));
                if movie {
                    "primary_release_date.desc"
                } else {
                    "first_air_date.desc"
                }
            }
            "title" if movie => "original_title.asc",
            "title" => "name.asc",
            _ => "popularity.desc",
        };
        params.push(("sortBy", sort.into()));
        let path = if movie {
            "/discover/movies"
        } else {
            "/discover/tv"
        };
        let v = self
            .http
            .json(self.req(Method::GET, path).query(&params))
            .await?;
        Ok(array(&v, "results")
            .iter()
            .filter_map(|x| self.discover_title(x))
            .collect())
    }

    /// US age ratings by kind and TMDB id. Listings don't carry them, so each title is
    /// looked up once. Titles without one, or that couldn't be looked up, are left out.
    pub async fn certifications(
        &self,
        titles: impl Iterator<Item = (MediaKind, i64)>,
    ) -> HashMap<(MediaKind, i64), String> {
        let wanted: HashSet<_> = titles.collect();
        let missing: Vec<_> = {
            let known = self.ratings.lock().unwrap_or_else(|e| e.into_inner());
            wanted
                .iter()
                .filter(|k| !known.contains_key(*k))
                .copied()
                .collect()
        };
        let found: Vec<_> = stream::iter(missing)
            .map(|(kind, id)| async move { ((kind, id), self.details(kind, id).await) })
            .buffer_unordered(10)
            .collect()
            .await;
        let mut known = self.ratings.lock().unwrap_or_else(|e| e.into_inner());
        for (key, details) in found {
            if let Ok(v) = details {
                known.insert(key, certification_of(&v));
            }
        }
        wanted
            .into_iter()
            .filter_map(|k| Some((k, known.get(&k)?.clone()?)))
            .collect()
    }

    /// Which kinds can be requested in 4K on top of the normal request.
    pub async fn request_options(&self) -> Result<RequestOptions, ArrError> {
        let v = self
            .http
            .json(self.req(Method::GET, "/settings/public"))
            .await?;
        Ok(RequestOptions {
            movie_4k: boolean(&v, "movie4kEnabled").unwrap_or(false),
            series_4k: boolean(&v, "series4kEnabled").unwrap_or(false),
        })
    }

    fn discover_title(&self, x: &Value) -> Option<DiscoverTitle> {
        // Trending also lists people; only movies and shows can be added.
        let kind = media_kind(&str_of(x, "mediaType")?)?;
        if is_adult(x) {
            return None;
        }
        let info = x.get("mediaInfo");
        Some(DiscoverTitle {
            kind,
            tmdb_id: int(x, "id")?,
            tvdb_id: info.and_then(|m| int(m, "tvdbId")).filter(|id| *id > 0),
            title: title_of(x)?,
            year: year_of(x),
            overview: str_of(x, "overview"),
            poster_url: poster_of(x),
            backdrop_url: str_of(x, "backdropPath").map(|p| format!("{TMDB_BACKDROP}{p}")),
            rating: num(x, "voteAverage").filter(|r| *r > 0.0),
            genres: genres_of(x),
            certification: None,
            original_language: language_of(x),
            release_date: str_of(x, "releaseDate").or_else(|| str_of(x, "firstAirDate")),
            popularity: num(x, "popularity"),
            state: match availability(info.and_then(|m| int(m, "status"))) {
                Availability::Pending | Availability::Processing => DiscoverState::Requested,
                Availability::Partial | Availability::Available => DiscoverState::Available,
                Availability::Unknown => DiscoverState::Missing,
            },
            library_id: None,
            seerr_id: Some(self.id.clone()),
        })
    }

    /// The first or latest regular season (specials don't count).
    async fn season_number(&self, tmdb_id: i64, latest: bool) -> Result<i64, ArrError> {
        let v = self.details(MediaKind::Series, tmdb_id).await?;
        let numbers = array(&v, "seasons")
            .iter()
            .filter_map(|s| int(s, "seasonNumber"))
            .filter(|n| *n > 0);
        let found = if latest { numbers.max() } else { numbers.min() };
        found.ok_or_else(|| ArrError::config("Jellyseerr lists no seasons for this show"))
    }

    /// The TVDB id of a show, which Sonarr needs to add it.
    pub async fn tvdb_id(&self, tmdb_id: i64) -> Result<Option<i64>, ArrError> {
        let v = self.details(MediaKind::Series, tmdb_id).await?;
        Ok(v.get("externalIds")
            .and_then(|e| int(e, "tvdbId"))
            .filter(|id| *id > 0))
    }

    /// Requests a movie or a show. For a show, `seasons` is "first" or "latest";
    /// anything else asks for every season.
    pub async fn request_media(
        &self,
        kind: MediaKind,
        tmdb_id: i64,
        seasons: Option<&str>,
        is_4k: bool,
    ) -> Result<(), ArrError> {
        let mut body = match kind {
            MediaKind::Movie => json!({ "mediaType": "movie", "mediaId": tmdb_id }),
            MediaKind::Series => {
                let seasons = match seasons {
                    Some(which @ ("first" | "latest")) => {
                        json!([self.season_number(tmdb_id, which == "latest").await?])
                    }
                    _ => json!("all"),
                };
                json!({ "mediaType": "tv", "mediaId": tmdb_id, "seasons": seasons })
            }
            MediaKind::Artist => {
                return Err(ArrError::unsupported("Jellyseerr can't request music"));
            }
        };
        if is_4k {
            body["is4k"] = json!(true);
        }
        self.http
            .send(self.req(Method::POST, "/request").json(&body))
            .await
            .map(|_| ())
    }
}

/// TMDB marks pornographic titles; they're never offered.
fn is_adult(x: &Value) -> bool {
    boolean(x, "adult").unwrap_or(false)
}

/// TMDB's genre ids, shared by every TMDB-backed listing.
fn genre_name(id: i64) -> Option<&'static str> {
    Some(match id {
        28 => "Action",
        12 => "Adventure",
        16 => "Animation",
        35 => "Comedy",
        80 => "Crime",
        99 => "Documentary",
        18 => "Drama",
        10751 => "Family",
        14 => "Fantasy",
        36 => "History",
        27 => "Horror",
        10402 => "Music",
        9648 => "Mystery",
        10749 => "Romance",
        878 => "Science Fiction",
        53 => "Thriller",
        10752 => "War",
        37 => "Western",
        10759 => "Action & Adventure",
        10762 => "Kids",
        10763 => "News",
        10764 => "Reality",
        10765 => "Sci-Fi & Fantasy",
        10766 => "Soap",
        10767 => "Talk",
        10768 => "War & Politics",
        10770 => "TV Movie",
        _ => return None,
    })
}

fn genres_of(x: &Value) -> Vec<String> {
    array(x, "genreIds")
        .iter()
        .filter_map(|g| genre_name(g.as_i64()?).map(str::to_owned))
        .collect()
}

/// TMDB's id for a genre name, if it has that genre for this kind.
fn genre_id(kind: MediaKind, name: &str) -> Option<i64> {
    const BOTH: [i64; 8] = [16, 35, 80, 99, 18, 10751, 9648, 37];
    const MOVIE: [i64; 11] = [28, 12, 14, 36, 27, 10402, 10749, 878, 53, 10752, 10770];
    const TV: [i64; 8] = [10759, 10762, 10763, 10764, 10765, 10766, 10767, 10768];
    let own: &[i64] = if kind == MediaKind::Movie {
        &MOVIE
    } else {
        &TV
    };
    BOTH.iter()
        .chain(own)
        .copied()
        .find(|id| genre_name(*id) == Some(name))
}

/// The US age rating in a movie's or show's details.
fn certification_of(v: &Value) -> Option<String> {
    let us = |key: &str| {
        array(v.get(key)?, "results")
            .iter()
            .find(|r| str_of(r, "iso_3166_1").as_deref() == Some("US"))
    };
    us("contentRatings")
        .and_then(|r| str_of(r, "rating"))
        .or_else(|| {
            array(us("releases")?, "release_dates")
                .iter()
                .find_map(|d| str_of(d, "certification"))
        })
}

/// The English name of TMDB's two-letter language code, or the code if it's a rare one.
fn language_of(x: &Value) -> Option<String> {
    let code = str_of(x, "originalLanguage")?;
    Some(language_name(&code).map_or(code, str::to_owned))
}

/// The code behind a name from [`language_of`].
fn language_code(name: &str) -> String {
    [
        "en", "es", "fr", "de", "it", "pt", "ja", "ko", "zh", "hi", "ta", "te", "ru", "sv", "da",
        "no", "nl", "pl", "tr", "ar", "th",
    ]
    .iter()
    .find(|c| language_name(c) == Some(name))
    .map_or_else(|| name.to_owned(), |c| (*c).to_owned())
}

fn language_name(code: &str) -> Option<&'static str> {
    Some(match code {
        "en" => "English",
        "es" => "Spanish",
        "fr" => "French",
        "de" => "German",
        "it" => "Italian",
        "pt" => "Portuguese",
        "ja" => "Japanese",
        "ko" => "Korean",
        "zh" | "cn" => "Chinese",
        "hi" => "Hindi",
        "ta" => "Tamil",
        "te" => "Telugu",
        "ru" => "Russian",
        "sv" => "Swedish",
        "da" => "Danish",
        "no" => "Norwegian",
        "nl" => "Dutch",
        "pl" => "Polish",
        "tr" => "Turkish",
        "ar" => "Arabic",
        "th" => "Thai",
        _ => return None,
    })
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
