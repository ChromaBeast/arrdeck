//! SABnzbd JSON API (`/api?mode=...&output=json&apikey=...`).

use crate::{error::ArrError, http::Http, json::*, model::*};
use reqwest::Method;
use serde_json::Value;

#[derive(Clone)]
pub(crate) struct SabClient {
    pub id: String,
    pub name: String,
    http: Http,
    api_key: String,
}

impl SabClient {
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

    async fn call(&self, params: &[(&str, &str)]) -> Result<Value, ArrError> {
        let rb = self
            .http
            .request(Method::GET, "/api")
            .query(&[("output", "json"), ("apikey", self.api_key.as_str())])
            .query(params);
        let v = self.http.json(rb).await?;
        // SABnzbd answers HTTP 200 with {"status": false, "error": "..."} on failure.
        if v.get("status").and_then(Value::as_bool) == Some(false) {
            let err = str_of(&v, "error").unwrap_or_else(|| "request failed".into());
            if err.to_ascii_lowercase().contains("api key") {
                return Err(ArrError::Auth {
                    service: self.name.clone(),
                });
            }
            return Err(ArrError::Http {
                service: self.name.clone(),
                status: 200,
                message: err,
            });
        }
        Ok(v)
    }

    pub async fn version(&self) -> Result<String, ArrError> {
        // mode=version doesn't check the key, so also hit an authenticated endpoint.
        let v = self.call(&[("mode", "version")]).await?;
        self.call(&[("mode", "queue"), ("limit", "1")]).await?;
        Ok(str_of(&v, "version").unwrap_or_else(|| "unknown".into()))
    }

    pub async fn items(&self) -> Result<Vec<QueueItem>, ArrError> {
        let v = self.call(&[("mode", "queue"), ("limit", "200")]).await?;
        let q = v.get("queue").cloned().unwrap_or(Value::Null);
        let speed = num(&q, "kbpersec")
            .map(|k| (k * 1024.0) as u64)
            .unwrap_or(0);
        let globally_paused = boolean(&q, "paused").unwrap_or(false);
        let mut speed_assigned = false;
        let mut out = Vec::new();

        for slot in array(&q, "slots") {
            let Some(nzo) = str_of(slot, "nzo_id") else {
                continue;
            };
            let name = str_of(slot, "filename").unwrap_or_else(|| nzo.clone());
            let mut status = sab_status(&str_of(slot, "status").unwrap_or_default());
            if globally_paused && status == QueueStatus::Queued {
                status = QueueStatus::Paused;
            }
            let mb = num(slot, "mb").unwrap_or(0.0);
            let mb_left = num(slot, "mbleft").unwrap_or(0.0);
            // SABnzbd only reports a global speed; attribute it to the active job.
            let speed_bps = if status == QueueStatus::Downloading && !speed_assigned {
                speed_assigned = true;
                Some(speed)
            } else {
                None
            };
            out.push(QueueItem {
                id: format!("{}:{}", self.id, nzo),
                service_id: self.id.clone(),
                title: name.clone(),
                subtitle: str_of(slot, "cat").filter(|c| c != "*"),
                release_name: Some(name),
                media_kind: None,
                poster_url: None,
                status,
                progress: (num(slot, "percentage").unwrap_or(0.0) / 100.0).clamp(0.0, 1.0),
                size_bytes: mb_to_bytes(mb),
                remaining_bytes: mb_to_bytes(mb_left),
                eta_seconds: if status == QueueStatus::Downloading {
                    str_of(slot, "timeleft").and_then(|t| parse_timespan(&t))
                } else {
                    None
                },
                speed_bps,
                transfer_protocol: Some(TransferProtocol::Usenet),
                client_name: Some(self.name.clone()),
                message: None,
                added_at: int(slot, "time_added").filter(|t| *t > 0),
                arr_link: None,
                downloader_link: Some(DownloaderLink {
                    service_id: self.id.clone(),
                    native_id: nzo,
                }),
            });
        }
        Ok(out)
    }

    pub async fn pause(&self, nzo_id: &str) -> Result<(), ArrError> {
        self.call(&[("mode", "queue"), ("name", "pause"), ("value", nzo_id)])
            .await
            .map(|_| ())
    }

    pub async fn resume(&self, nzo_id: &str) -> Result<(), ArrError> {
        self.call(&[("mode", "queue"), ("name", "resume"), ("value", nzo_id)])
            .await
            .map(|_| ())
    }

    pub async fn remove(&self, nzo_id: &str, delete_files: bool) -> Result<(), ArrError> {
        let del = if delete_files { "1" } else { "0" };
        self.call(&[
            ("mode", "queue"),
            ("name", "delete"),
            ("value", nzo_id),
            ("del_files", del),
        ])
        .await
        .map(|_| ())
    }
}

fn mb_to_bytes(mb: f64) -> u64 {
    if mb.is_finite() && mb > 0.0 {
        (mb * 1024.0 * 1024.0) as u64
    } else {
        0
    }
}

fn sab_status(s: &str) -> QueueStatus {
    match s.to_ascii_lowercase().as_str() {
        "downloading" | "fetching" | "grabbing" => QueueStatus::Downloading,
        "queued" => QueueStatus::Queued,
        "paused" => QueueStatus::Paused,
        "checking" | "quickcheck" | "verifying" | "repairing" | "extracting" | "moving"
        | "running" | "propagating" => QueueStatus::Checking,
        "completed" => QueueStatus::Completed,
        "failed" => QueueStatus::Failed,
        _ => QueueStatus::Unknown,
    }
}
