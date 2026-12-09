//! HTTPS-only networking with host allowlists (the same approach Octo Updater takes):
//! the first URL of every request must be HTTPS on an allowed host, redirects
//! must stay on HTTPS. TLS verification uses rustls with the webpki roots.

use reqwest::header::HeaderMap;
use reqwest::redirect::Policy;
use std::sync::OnceLock;
use std::time::Duration;

pub const UA: &str = concat!("NexusLauncher/", env!("CARGO_PKG_VERSION"));

/// Hosts addon archives may be downloaded from (plus the server's own host).
pub const ZIP_HOSTS: &[&str] = &[
    "github.com",
    "codeload.github.com",
    "gitlab.com",
    "gitea.com",
    "codeberg.org",
    "edge.forgecdn.net",
    "mediafilez.forgecdn.net",
    "www.curseforge.com",
];

/// Hosts JSON APIs are read from (plus the server's own host).
pub const API_HOSTS: &[&str] = &[
    "api.github.com",
    "raw.githubusercontent.com",
    "gitlab.com",
    "gitea.com",
    "codeberg.org",
    "api.cfwidget.com",
];

fn client() -> &'static reqwest::Client {
    static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
    CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .user_agent(UA)
            .https_only(true)
            .redirect(Policy::custom(|attempt| {
                if attempt.url().scheme() != "https" {
                    attempt.error("redirect to a non-HTTPS URL refused")
                } else if attempt.previous().len() > 10 {
                    attempt.stop()
                } else {
                    attempt.follow()
                }
            }))
            .connect_timeout(Duration::from_secs(10))
            .build()
            .expect("HTTP client")
    })
}

pub fn check_url(url: &str, allowed: &[String]) -> Result<url::Url, String> {
    let u = url::Url::parse(url).map_err(|e| format!("invalid URL: {e}"))?;
    if u.scheme() != "https" {
        return Err(format!("refusing non-HTTPS URL: {url}"));
    }
    let host = u.host_str().unwrap_or("").to_lowercase();
    if !allowed.iter().any(|h| h == &host) {
        return Err(format!("refusing unexpected host: {host}"));
    }
    Ok(u)
}

pub fn hosts(list: &[&str], extra: &str) -> Vec<String> {
    let mut v: Vec<String> = list.iter().map(|s| s.to_string()).collect();
    v.push(extra.to_lowercase());
    v
}

fn describe(e: reqwest::Error) -> String {
    if let Some(status) = e.status() {
        if status.as_u16() == 403 {
            return "HTTP 403 (rate limit? try again later)".into();
        }
        return format!("HTTP {}", status.as_u16());
    }
    if e.is_timeout() {
        return "network timeout".into();
    }
    if e.is_connect() {
        return "network error (no connection)".into();
    }
    format!("network error ({e})")
}

pub async fn get(
    url: &str,
    allowed: &[String],
    timeout_s: u64,
) -> Result<(Vec<u8>, HeaderMap), String> {
    let u = check_url(url, allowed)?;
    let resp = client()
        .get(u)
        .header("Accept-Language", "en")
        .timeout(Duration::from_secs(timeout_s))
        .send()
        .await
        .and_then(|r| r.error_for_status())
        .map_err(describe)?;
    let headers = resp.headers().clone();
    let bytes = resp.bytes().await.map_err(describe)?;
    Ok((bytes.to_vec(), headers))
}

pub async fn head(url: &str, allowed: &[String]) -> Result<HeaderMap, String> {
    let u = check_url(url, allowed)?;
    let resp = client()
        .head(u)
        .timeout(Duration::from_secs(15))
        .send()
        .await
        .and_then(|r| r.error_for_status())
        .map_err(describe)?;
    Ok(resp.headers().clone())
}

pub async fn get_json(url: &str, allowed: &[String]) -> Result<serde_json::Value, String> {
    let (bytes, _) = get(url, allowed, 20).await?;
    serde_json::from_slice(&bytes).map_err(|e| format!("invalid JSON: {e}"))
}

pub async fn get_text(url: &str, allowed: &[String]) -> Result<String, String> {
    let (bytes, _) = get(url, allowed, 20).await?;
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}
