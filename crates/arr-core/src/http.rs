use crate::error::ArrError;
use reqwest::{Client, Method, RequestBuilder, Response, StatusCode};
use serde_json::Value;
use std::time::Duration;

/// Thin wrapper around a per-service `reqwest::Client` that maps failures to [`ArrError`].
#[derive(Clone)]
pub(crate) struct Http {
    client: Client,
    /// Base URL without trailing slash, including any URL base (e.g. `https://host/sonarr`).
    pub base: String,
    /// Scheme + host + port only, for absolute paths the server hands back.
    pub origin: String,
    pub service: String,
}

impl Http {
    pub fn new(base_url: &str, service: &str, cookies: bool) -> Result<Self, ArrError> {
        let parsed = url::Url::parse(base_url.trim()).map_err(|e| {
            ArrError::config(format!("{service}: '{base_url}' isn't a valid URL ({e})"))
        })?;
        if !matches!(parsed.scheme(), "http" | "https") {
            return Err(ArrError::config(format!(
                "{service}: URL must start with http:// or https://"
            )));
        }
        let origin = parsed.origin().ascii_serialization();
        let base = parsed.as_str().trim_end_matches('/').to_string();
        let client = Client::builder()
            .timeout(Duration::from_secs(45))
            .connect_timeout(Duration::from_secs(8))
            .cookie_store(cookies)
            .user_agent(concat!("ArrDeck/", env!("CARGO_PKG_VERSION")))
            .build()
            .map_err(|e| ArrError::config(format!("{service}: {e}")))?;
        Ok(Self {
            client,
            base,
            origin,
            service: service.to_string(),
        })
    }

    pub fn request(&self, method: Method, path: &str) -> RequestBuilder {
        self.client
            .request(method, format!("{}{}", self.base, path))
    }

    /// Sends the request; non-2xx responses become errors.
    pub async fn send(&self, rb: RequestBuilder) -> Result<Response, ArrError> {
        let resp = rb.send().await.map_err(|e| self.net(e))?;
        let status = resp.status();
        if status == StatusCode::UNAUTHORIZED || status == StatusCode::FORBIDDEN {
            return Err(ArrError::Auth {
                service: self.service.clone(),
            });
        }
        if !status.is_success() {
            let body = resp.text().await.unwrap_or_default();
            return Err(ArrError::Http {
                service: self.service.clone(),
                status: status.as_u16(),
                message: truncate(body.trim(), 300),
            });
        }
        Ok(resp)
    }

    pub async fn json(&self, rb: RequestBuilder) -> Result<Value, ArrError> {
        let resp = self.send(rb).await?;
        resp.json::<Value>()
            .await
            .map_err(|e| self.parse_err(e.to_string()))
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
    let mut msg = if e.is_timeout() {
        "timed out".to_string()
    } else if e.is_connect() {
        "connection failed".to_string()
    } else {
        e.to_string()
    };
    let mut src = e.source();
    while let Some(s) = src {
        let part = s.to_string();
        if !msg.contains(&part) {
            msg.push_str(": ");
            msg.push_str(&part);
        }
        src = s.source();
    }
    msg
}

fn truncate(s: &str, max: usize) -> String {
    if s.chars().count() <= max {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max).collect();
        out.push('…');
        out
    }
}
