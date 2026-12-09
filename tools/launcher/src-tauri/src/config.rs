//! Launcher configuration: one JSON object in the app data folder, written
//! atomically (temp file + rename) under a lock.

use serde_json::{Map, Value};
use std::fs;
use std::path::PathBuf;
use std::sync::Mutex;

pub const DEFAULT_SERVER: &str = "https://bezgelor.com";

pub struct Config {
    path: PathBuf,
    lock: Mutex<()>,
}

impl Config {
    pub fn new(dir: PathBuf) -> Self {
        let _ = fs::create_dir_all(&dir);
        Config {
            path: dir.join("config.json"),
            lock: Mutex::new(()),
        }
    }

    fn read(&self) -> Map<String, Value> {
        fs::read_to_string(&self.path)
            .ok()
            .and_then(|s| serde_json::from_str::<Value>(&s).ok())
            .and_then(|v| v.as_object().cloned())
            .unwrap_or_default()
    }

    pub fn load(&self) -> Map<String, Value> {
        let _g = self.lock.lock().unwrap_or_else(|e| e.into_inner());
        self.read()
    }

    /// Read, change, write — one atomic step for every caller.
    pub fn update<F: FnOnce(&mut Map<String, Value>)>(&self, f: F) -> Map<String, Value> {
        let _g = self.lock.lock().unwrap_or_else(|e| e.into_inner());
        let mut cfg = self.read();
        f(&mut cfg);
        let tmp = self.path.with_extension("json.tmp");
        if let Ok(text) = serde_json::to_string_pretty(&Value::Object(cfg.clone())) {
            if fs::write(&tmp, text).is_ok() {
                let _ = fs::rename(&tmp, &self.path);
            }
        }
        cfg
    }
}

pub fn get_str(cfg: &Map<String, Value>, key: &str) -> Option<String> {
    cfg.get(key)
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(String::from)
}

/// The server's base URL: HTTPS only, no trailing slash; anything else falls back to the default.
pub fn server_url(cfg: &Map<String, Value>) -> String {
    match get_str(cfg, "server") {
        Some(s) if s.starts_with("https://") && url::Url::parse(&s).is_ok() => {
            s.trim_end_matches('/').to_string()
        }
        _ => DEFAULT_SERVER.to_string(),
    }
}

pub fn server_host(cfg: &Map<String, Value>) -> String {
    url::Url::parse(&server_url(cfg))
        .ok()
        .and_then(|u| u.host_str().map(|h| h.to_lowercase()))
        .unwrap_or_else(|| "bezgelor.com".into())
}
