//! TV shows to browse when nothing else lists them.
//!
//! Jellyseerr lists shows, but Radarr's Discover lists only have movies, so a Sonarr
//! user without Jellyseerr would see no TV at all. TVmaze's public schedule needs no
//! account or key: today's shows, ranked by TVmaze's popularity weight, with the
//! TVDB id Sonarr adds them by. Nothing about the user is sent.

use crate::{error::ArrError, http::Http, json::*, model::*};
use chrono::NaiveDate;
use reqwest::Method;
use serde_json::Value;
use std::collections::HashSet;

pub(crate) const TVMAZE: &str = "https://api.tvmaze.com";

/// Most titles in a row, as with the other Discover rows.
const ROW_MAX: usize = 40;
/// A show counts as new when it premiered within this many days of its airing episode.
const NEW_DAYS: i64 = 180;

#[derive(Clone)]
pub(crate) struct TvMazeClient {
    http: Http,
}

impl TvMazeClient {
    pub fn new(base: &str) -> Result<Self, ArrError> {
        Ok(Self {
            http: Http::new(base, None, "TVmaze", false)?,
        })
    }

    /// "Popular TV shows" and "New TV shows" from today's streaming and US broadcast
    /// schedules. Either schedule may fail on its own; rows with no shows are dropped.
    pub async fn discover_rows(&self) -> Result<Vec<DiscoverRow>, ArrError> {
        let (web, tv) = futures::join!(
            self.http
                .json(self.http.request(Method::GET, "/schedule/web")),
            self.http.json(
                self.http
                    .request(Method::GET, "/schedule")
                    .query(&[("country", "US")])
            ),
        );
        if let (Err(e), Err(_)) = (&web, &tv) {
            return Err(e.clone());
        }
        let episodes = [web.ok(), tv.ok()];
        let mut seen = HashSet::new();
        // (weight, is new, title) for every distinct show that Sonarr can add.
        let mut shows: Vec<(i64, bool, DiscoverTitle)> = Vec::new();
        for ep in episodes.iter().flatten().flat_map(array_of) {
            // Streaming episodes embed the show; broadcast ones carry it directly.
            let Some(show) = ep
                .get("show")
                .or_else(|| ep.get("_embedded").and_then(|e| e.get("show")))
            else {
                continue;
            };
            let Some(id) = int(show, "id") else { continue };
            if !seen.insert(id) {
                continue;
            }
            let Some(title) = show_title(show) else {
                continue;
            };
            let premiered = str_of(show, "premiered").and_then(|d| date(&d));
            let aired = str_of(ep, "airdate").and_then(|d| date(&d));
            let new =
                matches!((premiered, aired), (Some(p), Some(a)) if (a - p).num_days() <= NEW_DAYS);
            shows.push((int(show, "weight").unwrap_or(0), new, title));
        }
        // Heaviest first; ties keep schedule order.
        shows.sort_by_key(|s| std::cmp::Reverse(s.0));
        let popular: Vec<DiscoverTitle> = shows
            .iter()
            .take(ROW_MAX)
            .map(|(_, _, t)| t.clone())
            .collect();
        let fresh: Vec<DiscoverTitle> = shows
            .iter()
            .filter(|(_, new, _)| *new)
            .take(ROW_MAX)
            .map(|(_, _, t)| t.clone())
            .collect();
        Ok([
            ("tvmaze-popular", "Popular TV shows", popular),
            ("tvmaze-new", "New TV shows", fresh),
        ]
        .into_iter()
        .filter(|(_, _, items)| !items.is_empty())
        .map(|(id, title, items)| DiscoverRow {
            id: id.to_string(),
            title: title.to_string(),
            items,
        })
        .collect())
    }
}

fn date(s: &str) -> Option<NaiveDate> {
    NaiveDate::parse_from_str(s.get(..10)?, "%Y-%m-%d").ok()
}

/// A TVmaze show as a Discover title, or None without a TVDB id (Sonarr can't add it).
fn show_title(show: &Value) -> Option<DiscoverTitle> {
    let tvdb = show
        .get("externals")
        .and_then(|e| int(e, "thetvdb"))
        .filter(|id| *id > 0)?;
    let image = show.get("image");
    let poster = image.and_then(|i| str_of(i, "original").or_else(|| str_of(i, "medium")));
    Some(DiscoverTitle {
        kind: MediaKind::Series,
        // TVmaze doesn't know TMDB ids; Sonarr adds by TVDB id and Discover matches on it.
        tmdb_id: 0,
        tvdb_id: Some(tvdb),
        title: str_of(show, "name")?,
        year: str_of(show, "premiered")
            .and_then(|d| d.get(..4)?.parse::<i32>().ok())
            .filter(|y| *y > 0),
        overview: str_of(show, "summary")
            .map(|s| strip_html(&s))
            .filter(|s| !s.is_empty()),
        poster_url: poster,
        backdrop_url: None,
        rating: show
            .get("rating")
            .and_then(|r| num(r, "average"))
            .filter(|r| *r > 0.0),
        genres: strings(show, "genres"),
        certification: None,
        original_language: str_of(show, "language"),
        popularity: None,
        release_date: str_of(show, "premiered"),
        state: DiscoverState::Missing,
        library_id: None,
        seerr_id: None,
    })
}

/// TVmaze summaries are small HTML snippets ("<p><b>Show</b> is ...</p>").
fn strip_html(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut in_tag = false;
    for c in s.chars() {
        match c {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(c),
            _ => {}
        }
    }
    out.replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&nbsp;", " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strips_summary_html() {
        assert_eq!(
            strip_html("<p><b>Lowlight</b> follows  paramedics &amp; nurses.</p>"),
            "Lowlight follows paramedics & nurses."
        );
    }

    #[test]
    fn skips_shows_sonarr_cannot_add() {
        let show = serde_json::json!({"id": 1, "name": "No TVDB", "externals": {"thetvdb": null}});
        assert!(show_title(&show).is_none());
    }
}
