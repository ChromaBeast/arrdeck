//! qBittorrent WebUI API v2. Cookie session login, re-login once when the session expires.

use crate::{error::ArrError, http::Http, json::*, model::*};
use reqwest::{Method, RequestBuilder, Response};
use serde_json::Value;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};

/// qBittorrent reports "infinite" ETA as 100 days.
const ETA_INFINITE: u64 = 8_640_000;

#[derive(Clone)]
pub(crate) struct QbitClient {
    pub id: String,
    pub name: String,
    http: Http,
    username: Option<String>,
    password: String,
    logged_in: Arc<AtomicBool>,
}

impl QbitClient {
    pub(crate) fn http(&self) -> &Http {
        &self.http
    }

    pub fn new(cfg: &ServiceConfig) -> Result<Self, ArrError> {
        Ok(Self {
            id: cfg.id.clone(),
            name: cfg.name.clone(),
            http: Http::from_config(cfg, true)?,
            username: cfg.username.clone().filter(|u| !u.trim().is_empty()),
            password: cfg.password.clone().unwrap_or_default(),
            logged_in: Arc::new(AtomicBool::new(false)),
        })
    }

    async fn login(&self) -> Result<(), ArrError> {
        let Some(user) = &self.username else {
            return Ok(());
        };
        let rb = self
            .http
            .request(Method::POST, "/api/v2/auth/login")
            .form(&[
                ("username", user.as_str()),
                ("password", self.password.as_str()),
            ]);
        let text = self.http.text(rb).await?;
        if text.trim().eq_ignore_ascii_case("fails.") {
            return Err(ArrError::Auth {
                service: self.name.clone(),
            });
        }
        self.logged_in.store(true, Ordering::Relaxed);
        Ok(())
    }

    /// Sends an authenticated request, logging in first and retrying once on 403.
    async fn call<F>(&self, build: F) -> Result<Response, ArrError>
    where
        F: Fn(&Http) -> RequestBuilder,
    {
        if self.username.is_some() && !self.logged_in.load(Ordering::Relaxed) {
            self.login().await?;
        }
        match self.http.send(build(&self.http)).await {
            Err(ArrError::Auth { .. }) if self.username.is_some() => {
                self.logged_in.store(false, Ordering::Relaxed);
                self.login().await?;
                self.http.send(build(&self.http)).await
            }
            other => other,
        }
    }

    pub async fn version(&self) -> Result<String, ArrError> {
        let resp = self
            .call(|h| h.request(Method::GET, "/api/v2/app/version"))
            .await?;
        resp.text()
            .await
            .map(|t| t.trim().to_string())
            .map_err(|e| self.http.net(e))
    }

    pub async fn items(&self) -> Result<Vec<QueueItem>, ArrError> {
        let resp = self
            .call(|h| h.request(Method::GET, "/api/v2/torrents/info"))
            .await?;
        let v: Value = resp
            .json()
            .await
            .map_err(|e| self.http.parse_err(e.to_string()))?;
        Ok(array_of(&v).iter().filter_map(|t| self.item(t)).collect())
    }

    fn item(&self, t: &Value) -> Option<QueueItem> {
        let hash = str_of(t, "hash")?;
        let name = str_of(t, "name").unwrap_or_else(|| hash.clone());
        let state = str_of(t, "state").unwrap_or_default();
        let status = qbit_status(&state);
        Some(QueueItem {
            id: format!("{}:{}", self.id, hash),
            service_id: self.id.clone(),
            title: name.clone(),
            subtitle: str_of(t, "category"),
            release_name: Some(name),
            media_kind: None,
            poster_url: None,
            status,
            progress: num(t, "progress").unwrap_or(0.0).clamp(0.0, 1.0),
            size_bytes: uint(t, "size").unwrap_or(0),
            remaining_bytes: uint(t, "amount_left").unwrap_or(0),
            eta_seconds: uint(t, "eta").filter(|e| *e < ETA_INFINITE && status.is_active()),
            speed_bps: uint(t, "dlspeed"),
            transfer_protocol: Some(TransferProtocol::Torrent),
            client_name: Some(self.name.clone()),
            message: (status == QueueStatus::Failed).then(|| format!("qBittorrent state: {state}")),
            added_at: int(t, "added_on").filter(|t| *t > 0),
            arr_link: None,
            downloader_link: Some(DownloaderLink {
                service_id: self.id.clone(),
                native_id: hash,
            }),
        })
    }

    pub async fn pause(&self, hash: &str) -> Result<(), ArrError> {
        // qBittorrent 5 renamed pause/resume to stop/start.
        self.post_with_fallback(hash, "/api/v2/torrents/stop", "/api/v2/torrents/pause")
            .await
    }

    pub async fn resume(&self, hash: &str) -> Result<(), ArrError> {
        self.post_with_fallback(hash, "/api/v2/torrents/start", "/api/v2/torrents/resume")
            .await
    }

    async fn post_with_fallback(
        &self,
        hash: &str,
        path: &str,
        legacy: &str,
    ) -> Result<(), ArrError> {
        match self
            .call(|h| h.request(Method::POST, path).form(&[("hashes", hash)]))
            .await
        {
            Err(ArrError::Http { status: 404, .. }) => self
                .call(|h| h.request(Method::POST, legacy).form(&[("hashes", hash)]))
                .await
                .map(|_| ()),
            other => other.map(|_| ()),
        }
    }

    pub async fn remove(&self, hash: &str, delete_files: bool) -> Result<(), ArrError> {
        let delete = if delete_files { "true" } else { "false" };
        self.call(|h| {
            h.request(Method::POST, "/api/v2/torrents/delete")
                .form(&[("hashes", hash), ("deleteFiles", delete)])
        })
        .await
        .map(|_| ())
    }
}

fn qbit_status(state: &str) -> QueueStatus {
    match state {
        "downloading" | "forcedDL" | "metaDL" | "forcedMetaDL" => QueueStatus::Downloading,
        "stalledDL" => QueueStatus::Stalled,
        "queuedDL" => QueueStatus::Queued,
        "pausedDL" | "stoppedDL" => QueueStatus::Paused,
        "checkingDL" | "checkingUP" | "checkingResumeData" | "moving" | "allocating" => {
            QueueStatus::Checking
        }
        "uploading" | "stalledUP" | "forcedUP" | "pausedUP" | "stoppedUP" | "queuedUP" => {
            QueueStatus::Completed
        }
        "error" | "missingFiles" => QueueStatus::Failed,
        _ => QueueStatus::Unknown,
    }
}
