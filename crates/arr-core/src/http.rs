use crate::error::ArrError;
use crate::model::{AddressKind, ServiceConfig};
use reqwest::{Client, Method, RequestBuilder, Response, StatusCode};
use serde_json::Value;
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc,
};
use std::time::{Duration, Instant};

/// How long the home address gets to answer before the remote address is tried.
/// Short, because off the home network a LAN address usually just never answers.
const HOME_PROBE: Duration = Duration::from_millis(2500);
/// Probe budget for a remote address (VPN / internet latency).
const REMOTE_PROBE: Duration = Duration::from_secs(8);
/// Failures slower than this were a slow server, not an unreachable one.
const CONNECT_FAILURE_LIMIT: Duration = Duration::from_secs(9);

/// One address of a service.
#[derive(Debug, Clone)]
struct Addr {
    kind: AddressKind,
    /// Base URL without trailing slash, including any URL base (e.g. `https://host/sonarr`).
    base: String,
    /// Scheme + host + port only, for absolute paths the server hands back.
    origin: String,
}

/// The addresses of one service (home first) and which one is in use.
/// Shared by every clone of the client so a switch is seen everywhere.
#[derive(Debug)]
struct Route {
    addrs: Vec<Addr>,
    active: AtomicUsize,
}

/// Thin wrapper around a per-service `reqwest::Client` that maps failures to [`ArrError`].
#[derive(Clone)]
pub(crate) struct Http {
    client: Client,
    route: Arc<Route>,
    pub service: String,
}

fn parse_addr(url: &str, kind: AddressKind, service: &str) -> Result<Addr, ArrError> {
    let parsed = url::Url::parse(url.trim())
        .map_err(|e| ArrError::config(format!("{service}: invalid server address ({e})")))?;
    if !matches!(parsed.scheme(), "http" | "https") {
        return Err(ArrError::config(format!(
            "{service}: URL must start with http:// or https://"
        )));
    }
    Ok(Addr {
        kind,
        origin: parsed.origin().ascii_serialization(),
        base: parsed.as_str().trim_end_matches('/').to_string(),
    })
}

impl Http {
    pub fn from_config(cfg: &ServiceConfig, cookies: bool) -> Result<Self, ArrError> {
        Self::new(&cfg.base_url, cfg.remote_url.as_deref(), &cfg.name, cookies)
    }

    /// `remote_url` is optional; blank or identical to `base_url` means single-address.
    pub fn new(
        base_url: &str,
        remote_url: Option<&str>,
        service: &str,
        cookies: bool,
    ) -> Result<Self, ArrError> {
        let mut addrs = vec![parse_addr(base_url, AddressKind::Home, service)?];
        if let Some(r) = remote_url.map(str::trim).filter(|r| !r.is_empty()) {
            let remote = parse_addr(r, AddressKind::Remote, service)?;
            if remote.base != addrs[0].base {
                addrs.push(remote);
            }
        }
        let client = Client::builder()
            .timeout(Duration::from_secs(45))
            .connect_timeout(Duration::from_secs(8))
            .cookie_store(cookies)
            .user_agent(concat!("ArrDeck/", env!("CARGO_PKG_VERSION")))
            .build()
            .map_err(|e| ArrError::config(format!("{service}: {e}")))?;
        Ok(Self {
            client,
            route: Arc::new(Route {
                addrs,
                active: AtomicUsize::new(0),
            }),
            service: service.to_string(),
        })
    }

    fn active(&self) -> &Addr {
        let i = self.route.active.load(Ordering::Relaxed);
        &self.route.addrs[i.min(self.route.addrs.len() - 1)]
    }

    /// Base URL of the address in use, including any URL base (e.g. `https://host/sonarr`).
    pub fn base(&self) -> String {
        self.active().base.clone()
    }

    /// Scheme + host + port of the address in use.
    pub fn origin(&self) -> String {
        self.active().origin.clone()
    }

    pub fn address_kind(&self) -> AddressKind {
        self.active().kind
    }

    /// Picks the address to use: home if it answers quickly, else remote.
    /// Any HTTP response counts as reachable (a 401 still proves the server is there).
    /// When neither answers, home stays selected. No-op for single-address services.
    pub async fn resolve(&self) -> AddressKind {
        if self.route.addrs.len() > 1 {
            for (i, a) in self.route.addrs.iter().enumerate() {
                let budget = match a.kind {
                    AddressKind::Home => HOME_PROBE,
                    AddressKind::Remote => REMOTE_PROBE,
                };
                if self
                    .client
                    .get(&a.base)
                    .timeout(budget)
                    .send()
                    .await
                    .is_ok()
                {
                    self.route.active.store(i, Ordering::Relaxed);
                    return a.kind;
                }
            }
            self.route.active.store(0, Ordering::Relaxed);
        }
        self.address_kind()
    }

    pub fn request(&self, method: Method, path: &str) -> RequestBuilder {
        self.client
            .request(method, format!("{}{}", self.active().base, path))
    }

    /// Sends the request; non-2xx responses become errors.
    pub async fn send(&self, rb: RequestBuilder) -> Result<Response, ArrError> {
        let resp = self.dispatch(rb).await?;
        let status = resp.status();
        if status == StatusCode::UNAUTHORIZED || status == StatusCode::FORBIDDEN {
            return Err(ArrError::Auth {
                service: self.service.clone(),
            });
        }
        if !status.is_success() {
            return Err(ArrError::Http {
                service: self.service.clone(),
                status: status.as_u16(),
                message: status.canonical_reason().unwrap_or("Request failed").into(),
            });
        }
        Ok(resp)
    }

    /// Sends the request; if the address in use cannot be connected to and the service has
    /// another address, replays the request there and keeps using whichever answers.
    async fn dispatch(&self, rb: RequestBuilder) -> Result<Response, ArrError> {
        let backup = if self.route.addrs.len() > 1 {
            rb.try_clone()
        } else {
            None
        };
        let started = Instant::now();
        let err = match rb.send().await {
            Ok(r) => return Ok(r),
            Err(e) => e,
        };
        let unreachable =
            err.is_connect() || (err.is_timeout() && started.elapsed() < CONNECT_FAILURE_LIMIT);
        let Some(backup) = backup.filter(|_| unreachable) else {
            return Err(self.net(err));
        };
        let Ok(req) = backup.build() else {
            return Err(self.net(err));
        };
        let tried = self.route.active.load(Ordering::Relaxed);
        for (i, a) in self.route.addrs.iter().enumerate() {
            if i == tried {
                continue;
            }
            let Some(url) = self.rebase(req.url(), a) else {
                continue;
            };
            let Some(mut next) = req.try_clone() else {
                break;
            };
            *next.url_mut() = url;
            if let Ok(r) = self.client.execute(next).await {
                self.route.active.store(i, Ordering::Relaxed);
                return Ok(r);
            }
        }
        Err(self.net(err))
    }

    /// Moves a request URL from whichever known address it starts with onto `to`.
    fn rebase(&self, url: &url::Url, to: &Addr) -> Option<url::Url> {
        let s = url.as_str();
        let from = self
            .route
            .addrs
            .iter()
            .filter(|a| s.starts_with(&a.base))
            .max_by_key(|a| a.base.len())?;
        url::Url::parse(&format!("{}{}", to.base, &s[from.base.len()..])).ok()
    }

    pub async fn json(&self, rb: RequestBuilder) -> Result<Value, ArrError> {
        let resp = self.send(rb).await?;
        resp.json::<Value>()
            .await
            .map_err(|e| self.parse_err(e.without_url().to_string()))
    }

    pub async fn text(&self, rb: RequestBuilder) -> Result<String, ArrError> {
        let resp = self.send(rb).await?;
        resp.text().await.map_err(|e| self.net(e))
    }

    pub fn net(&self, e: reqwest::Error) -> ArrError {
        ArrError::Network {
            service: self.service.clone(),
            message: describe(&e),
        }
    }

    pub fn parse_err(&self, message: impl Into<String>) -> ArrError {
        ArrError::Parse {
            service: self.service.clone(),
            message: message.into(),
        }
    }
}

fn describe(e: &reqwest::Error) -> String {
    use std::error::Error;
    if e.is_timeout() {
        return "timed out".into();
    }
    let mut src = e.source();
    while let Some(s) = src {
        let detail = s.to_string().to_ascii_lowercase();
        if detail.contains("certificate") {
            return "server TLS certificate could not be verified".into();
        }
        if detail.contains("tls") {
            return "TLS connection failed".into();
        }
        src = s.source();
    }
    if e.is_connect() {
        return "connection failed".into();
    }
    "request failed".into()
}
