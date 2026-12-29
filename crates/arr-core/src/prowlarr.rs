//! Prowlarr (v1 API): indexer health and stats, enable / disable, tests, and manual search.

use crate::{error::ArrError, http::Http, json::*, model::*};
use reqwest::{Method, RequestBuilder};
use serde_json::{json, Value};
use std::collections::HashMap;

#[derive(Clone)]
pub(crate) struct ProwlarrClient {
    pub id: String,
    pub name: String,
    http: Http,
    api_key: String,
}

impl ProwlarrClient {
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
        })
    }

    fn req(&self, method: Method, path: &str) -> RequestBuilder {
        self.http
            .request(method, &format!("/api/v1{path}"))
            .header("X-Api-Key", self.api_key.as_str())
    }

    pub async fn version(&self) -> Result<String, ArrError> {
        let v = self
            .http
            .json(self.req(Method::GET, "/system/status"))
            .await?;
        Ok(str_of(&v, "version").unwrap_or_else(|| "unknown".into()))
    }

    /// Indexers with their health (from `/indexerstatus`) and lifetime stats (from `/indexerstats`).
    /// Status and stats are optional: if either call fails the list still loads.
    pub async fn indexers(&self) -> Result<Vec<Indexer>, ArrError> {
        let (list, status, stats) = futures::join!(
            self.http.json(self.req(Method::GET, "/indexer")),
            self.http.json(self.req(Method::GET, "/indexerstatus")),
            self.http.json(self.req(Method::GET, "/indexerstats")),
        );
        let list = list?;
        let status: HashMap<i64, &Value> = status
            .as_ref()
            .map(|v| {
                array_of(v)
                    .iter()
                    .filter_map(|s| Some((int(s, "indexerId")?, s)))
                    .collect()
            })
            .unwrap_or_default();
        let stats: HashMap<i64, &Value> = stats
            .as_ref()
            .map(|v| {
                array(v, "indexers")
                    .iter()
                    .filter_map(|s| Some((int(s, "indexerId")?, s)))
                    .collect()
            })
            .unwrap_or_default();

        let mut out: Vec<Indexer> = array_of(&list)
            .iter()
            .filter_map(|x| {
                let native_id = int(x, "id")?;
                let st = status.get(&native_id);
                let sx = stats.get(&native_id);
                Some(Indexer {
                    id: format!("{}:{}", self.id, native_id),
                    service_id: self.id.clone(),
                    native_id,
                    name: str_of(x, "name").unwrap_or_else(|| format!("Indexer {native_id}")),
                    protocol: protocol(x),
                    enabled: boolean(x, "enable").unwrap_or(false),
                    privacy: str_of(x, "privacy").unwrap_or_else(|| "public".into()),
                    priority: int(x, "priority").unwrap_or(25) as i32,
                    disabled_until: st
                        .and_then(|s| timestamp(s, "disabledTill"))
                        .filter(|t| *t > now()),
                    last_failure: st.and_then(|s| timestamp(s, "mostRecentFailure")),
                    queries: sx.and_then(|s| uint(s, "numberOfQueries")).unwrap_or(0) as u32,
                    grabs: sx.and_then(|s| uint(s, "numberOfGrabs")).unwrap_or(0) as u32,
                    failed_queries: sx
                        .and_then(|s| uint(s, "numberOfFailedQueries"))
                        .unwrap_or(0) as u32,
                    avg_response_ms: sx
                        .and_then(|s| uint(s, "averageResponseTime"))
                        .map(|n| n as u32),
                })
            })
            .collect();
        out.sort_by(|a, b| {
            a.priority
                .cmp(&b.priority)
                .then(a.name.to_lowercase().cmp(&b.name.to_lowercase()))
        });
        Ok(out)
    }

    /// Prowlarr's PUT needs the whole resource, so read it, flip `enable`, and write it back.
    pub async fn set_enabled(&self, native_id: i64, enabled: bool) -> Result<(), ArrError> {
        let path = format!("/indexer/{native_id}");
        let mut body = self.http.json(self.req(Method::GET, &path)).await?;
        let obj = body
            .as_object_mut()
            .ok_or_else(|| self.http.parse_err("expected an indexer object"))?;
        obj.insert("enable".into(), Value::Bool(enabled));
        self.http
            .send(self.req(Method::PUT, &path).json(&body))
            .await
            .map(|_| ())
    }

    pub async fn test_all(&self) -> Result<Vec<IndexerTest>, ArrError> {
        // Prowlarr answers 400 when any indexer fails, with the same per-indexer body.
        let resp = self
            .req(Method::POST, "/indexer/testall")
            .send()
            .await
            .map_err(|e| self.http.net(e))?;
        let status = resp.status();
        if status.as_u16() == 401 || status.as_u16() == 403 {
            return Err(ArrError::Auth {
                service: self.name.clone(),
            });
        }
        let v: Value = resp
            .json()
            .await
            .map_err(|e| self.http.parse_err(e.to_string()))?;
        if !status.is_success() && !v.is_array() {
            return Err(ArrError::Http {
                service: self.name.clone(),
                status: status.as_u16(),
                message: v.to_string(),
            });
        }
        Ok(array_of(&v)
            .iter()
            .filter_map(|r| {
                let id = int(r, "id")?;
                let ok = boolean(r, "isValid").unwrap_or(false);
                let message = array(r, "validationFailures")
                    .iter()
                    .filter_map(|f| str_of(f, "errorMessage"))
                    .collect::<Vec<_>>()
                    .join(" · ");
                Some(IndexerTest {
                    indexer_id: format!("{}:{}", self.id, id),
                    ok,
                    message: Some(message).filter(|m| !m.is_empty()),
                })
            })
            .collect())
    }

    /// Searches every enabled indexer. Results come back newest first. `categories` are
    /// Newznab ids (none means all); `offset` skips results an earlier page returned.
    pub async fn search(
        &self,
        term: &str,
        categories: &[i32],
        offset: u32,
    ) -> Result<Vec<Release>, ArrError> {
        let categories: Vec<_> = categories.iter().map(|c| ("categories", *c)).collect();
        let rb = self
            .req(Method::GET, "/search")
            .query(&[("query", term), ("type", "search"), ("limit", "100")])
            .query(&[("offset", offset)])
            .query(&categories);
        let v = self.http.json(rb).await?;
        let mut out: Vec<Release> = array_of(&v)
            .iter()
            .filter_map(|x| {
                let age_hours = uint(x, "ageHours")
                    .or_else(|| num(x, "ageHours").map(|h| h.max(0.0) as u64))
                    .or_else(|| uint(x, "age").map(|d| d * 24))
                    .unwrap_or(0);
                Some(Release {
                    service_id: self.id.clone(),
                    guid: str_of(x, "guid")?,
                    indexer_id: int(x, "indexerId").unwrap_or(0),
                    title: str_of(x, "title").unwrap_or_default(),
                    // Prowlarr has no quality; the category is the most useful label.
                    quality: array(x, "categories")
                        .first()
                        .and_then(|c| str_of(c, "name"))
                        .unwrap_or_default(),
                    size_bytes: uint(x, "size").unwrap_or(0),
                    protocol: protocol(x),
                    seeders: uint(x, "seeders").map(|n| n as u32),
                    age_hours,
                    indexer: str_of(x, "indexer").unwrap_or_default(),
                    rejected: false,
                    rejections: Vec::new(),
                    payload: x.to_string(),
                })
            })
            .collect();
        out.sort_by_key(|r| r.age_hours);
        Ok(out)
    }

    /// Sends a search result to the download client configured in Prowlarr.
    pub async fn grab(&self, release: &Release) -> Result<(), ArrError> {
        let body = json!({ "guid": release.guid, "indexerId": release.indexer_id });
        self.http
            .send(self.req(Method::POST, "/search").json(&body))
            .await
            .map(|_| ())
    }
}

fn protocol(x: &Value) -> Option<TransferProtocol> {
    match str_of(x, "protocol").as_deref() {
        Some("torrent") => Some(TransferProtocol::Torrent),
        Some("usenet") => Some(TransferProtocol::Usenet),
        _ => None,
    }
}
