//! Nexus Launcher — WildStar launcher and addon manager for the Bezgelor server.
//! Part of Bezgelor (AGPL-3.0). Inspired by Octo Updater by rebasedkon (https://github.com/rebasedkon/octo-updater).

mod addons;
mod config;
mod creds;
mod game;
mod net;
mod portal;

use config::{server_host, server_url, Config};
use creds::Creds;
use serde_json::{json, Map, Value};
use std::sync::Mutex;
use tauri::{AppHandle, Manager, State};

struct AppState {
    config: Config,
    session: Mutex<Option<Creds>>,
}

/// Where config and portal profile live. Portable mode: a file `portable.txt`
/// (or `portable`) next to the executable puts everything into
/// `NexusLauncherData/` beside it, so the folder can be copied as a whole.
pub(crate) fn data_dir(app: &AppHandle) -> std::path::PathBuf {
    if let Some(dir) = portable_dir() {
        return dir;
    }
    app.path().app_local_data_dir().expect("app data dir")
}

fn portable_dir() -> Option<std::path::PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let dir = exe.parent()?;
    ["portable.txt", "portable"]
        .iter()
        .any(|m| dir.join(m).is_file())
        .then(|| dir.join("NexusLauncherData"))
}

fn os_name() -> &'static str {
    if cfg!(windows) {
        "windows"
    } else if cfg!(target_os = "macos") {
        "macos"
    } else {
        "linux"
    }
}

#[tauri::command]
fn app_info(app: AppHandle, state: State<AppState>) -> Value {
    let cfg = state.config.load();
    json!({
        "version": env!("CARGO_PKG_VERSION"),
        "os": os_name(),
        "data_dir": data_dir(&app),
        "portable": portable_dir().is_some(),
        "default_addons_dir": game::default_addons_dir(&cfg),
        "addons_dir": game::addons_dir(&cfg),
        "game_dir": game::detect_game_dir(&cfg),
        "game_exe": game::find_exe(&game::detect_game_dir(&cfg)),
        "client_langs": game::installed_langs(&game::detect_game_dir(&cfg)),
        "bezgelor_launcher": game::find_bezgelor_launcher(),
        "server": server_url(&cfg),
    })
}

#[tauri::command]
fn get_config(state: State<AppState>) -> Map<String, Value> {
    state.config.load()
}

/// Merges top-level keys; `null` removes a key.
#[tauri::command]
fn set_config(state: State<AppState>, patch: Map<String, Value>) -> Map<String, Value> {
    state.config.update(|m| {
        for (k, v) in patch {
            if k == "portal_login" {
                continue; // managed by creds_*
            }
            if v.is_null() {
                m.remove(&k);
            } else {
                m.insert(k, v);
            }
        }
    })
}

#[tauri::command]
async fn fetch_page(state: State<'_, AppState>, path: String) -> Result<String, String> {
    if !path.starts_with('/') || path.starts_with("//") {
        return Err("invalid path".into());
    }
    // Debug builds only: serve the site from local files (UI tests without network).
    #[cfg(debug_assertions)]
    if let Some(dir) = std::env::var_os("NEXUS_FAKE_SITE") {
        let name = match path.as_str() {
            "/" => "home.html".to_string(),
            p => format!("{}.html", p.trim_matches('/').replace('/', "_")),
        };
        return std::fs::read_to_string(std::path::Path::new(&dir).join(name))
            .map_err(|e| e.to_string());
    }
    let cfg = state.config.load();
    net::get_text(
        &format!("{}{}", server_url(&cfg), path),
        &[server_host(&cfg)],
    )
    .await
}

#[tauri::command]
fn game_check(dir: String) -> Option<String> {
    game::find_exe(&dir).map(|p| p.to_string_lossy().to_string())
}

/// async: on Linux it waits a few seconds to report a refused start, off the UI thread
#[tauri::command(async)]
fn launch_game(state: State<AppState>) -> Result<(), String> {
    game::launch(&state.config.load())
}

#[tauri::command]
fn addons_scan(state: State<AppState>) -> Value {
    let cfg = state.config.load();
    let dir = game::addons_dir(&cfg);
    json!({
        "dir": dir,
        "exists": dir.is_dir(),
        "installed": addons::scan(&dir),
        "sources": cfg.get("sources").cloned().unwrap_or(json!({})),
    })
}

#[tauri::command]
fn addons_ensure_dir(state: State<AppState>) -> Result<String, String> {
    let dir = game::addons_dir(&state.config.load());
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir.to_string_lossy().to_string())
}

/// Opens the addon folder (created if missing) in the system file manager.
#[tauri::command]
fn addons_open_dir(app: AppHandle, state: State<AppState>) -> Result<(), String> {
    use tauri_plugin_opener::OpenerExt;
    let dir = game::addons_dir(&state.config.load());
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    app.opener()
        .open_path(dir.to_string_lossy(), None::<&str>)
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn addon_latest(state: State<'_, AppState>, src: addons::Source) -> Result<String, String> {
    let host = server_host(&state.config.load());
    Ok(addons::resolve(&src, &host).await?.reference)
}

#[tauri::command]
async fn addon_install(state: State<'_, AppState>, src: addons::Source) -> Result<Value, String> {
    let cfg = state.config.load();
    let host = server_host(&cfg);
    if src.kind == "url" && !src.url.starts_with(&server_url(&cfg)) {
        return Err("zip downloads are only allowed from the server".into());
    }
    let key = addons::source_key(&src.kind, &src.url);
    let old: Vec<String> = cfg
        .get("sources")
        .and_then(|s| s.get(&key))
        .and_then(|e| e["folders"].as_array())
        .map(|a| {
            a.iter()
                .filter_map(|v| v.as_str().map(String::from))
                .collect()
        })
        .unwrap_or_default();
    let remote = addons::resolve(&src, &host).await?;
    let default_name = match src.kind.as_str() {
        "url" => src.default_name.clone().unwrap_or_else(|| "Addon".into()),
        _ => remote
            .title
            .clone()
            .or_else(|| addons::cf_slug(&src.url))
            .unwrap_or_else(|| "Addon".into()),
    };
    let dir = game::addons_dir(&cfg);
    let is_git = src.kind == "git";
    // collections: only the addon's own folders are fetched, file by file;
    // everything else: one archive download
    enum Payload {
        Collection(tempfile::TempDir, Vec<String>),
        Archive(std::sync::Arc<Vec<u8>>),
    }
    let payload = if src.kind == "collection" {
        let (repo_url, _, _, name) = addons::collection_parts(&src.url)?;
        let manifest = addons::collection_manifest(&repo_url, &host).await?;
        let entry = manifest["addons"]
            .as_array()
            .and_then(|a| {
                a.iter()
                    .find(|e| e["name"].as_str() == Some(name.as_str()))
                    .cloned()
            })
            .ok_or("addon not in the collection")?;
        let folders = addons::manifest_folders(&entry);
        let tmp = tempfile::tempdir().map_err(|e| e.to_string())?;
        addons::collection_fetch(&repo_url, &folders, tmp.path(), &host).await?;
        Payload::Collection(tmp, folders)
    } else {
        Payload::Archive(download_cached(&remote, &host).await?)
    };
    let folders = tauri::async_runtime::spawn_blocking({
        let (default_name, dir) = (default_name.clone(), dir.clone());
        move || match payload {
            Payload::Collection(tmp, f) => addons::install_collection_dir(
                &tmp.path().join(addons::COLLECTION_DIR),
                &f,
                &old,
                &dir,
            ),
            Payload::Archive(data) => {
                addons::install_archive(&data, is_git, &default_name, &old, &dir)
            }
        }
    })
    .await
    .map_err(|e| e.to_string())??;
    let title = src
        .title
        .clone()
        .or(remote.title.clone())
        .unwrap_or(default_name);
    let entry = addons::entry_json(&src, &remote, &title, &folders);
    state.config.update(|m| {
        let sources = m.entry("sources").or_insert_with(|| json!({}));
        if !sources.is_object() {
            *sources = json!({});
        }
        sources[&key] = entry.clone();
    });
    Ok(json!({ "folders": folders, "ref": remote.reference, "title": title }))
}

/// Archives are kept for 10 minutes (repeated installs of the same version).
async fn download_cached(
    remote: &addons::Remote,
    host: &str,
) -> Result<std::sync::Arc<Vec<u8>>, String> {
    use std::sync::Arc;
    use std::time::{Duration, Instant};
    static CACHE: Mutex<Option<(String, Instant, Arc<Vec<u8>>)>> = Mutex::new(None);
    let key = remote.downloads.first().cloned().unwrap_or_default();
    if let Some((k, t, d)) = CACHE.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        if *k == key && t.elapsed() < Duration::from_secs(600) {
            return Ok(d.clone());
        }
    }
    let data = Arc::new(addons::download(remote, host).await?);
    *CACHE.lock().unwrap_or_else(|e| e.into_inner()) = Some((key, Instant::now(), data.clone()));
    Ok(data)
}

/// The manifest of an addon collection repository (recommended addons).
#[tauri::command]
async fn collection_manifest(state: State<'_, AppState>, url: String) -> Result<Value, String> {
    #[cfg(debug_assertions)]
    if let Some(dir) = std::env::var_os("NEXUS_FAKE_SITE") {
        let text =
            std::fs::read_to_string(std::path::Path::new(&dir).join("collection_manifest.json"))
                .map_err(|e| e.to_string())?;
        return serde_json::from_str(&text).map_err(|e| e.to_string());
    }
    let host = server_host(&state.config.load());
    addons::collection_manifest(&url, &host).await
}

#[tauri::command]
fn addon_remove_source(state: State<AppState>, key: String) -> Result<(), String> {
    let cfg = state.config.load();
    let dir = game::addons_dir(&cfg);
    if let Some(folders) = cfg
        .get("sources")
        .and_then(|s| s.get(&key))
        .and_then(|e| e["folders"].as_array())
    {
        for f in folders.iter().filter_map(|v| v.as_str()) {
            addons::remove_folder(&dir, f)?;
        }
    }
    state.config.update(|m| {
        if let Some(s) = m.get_mut("sources").and_then(|s| s.as_object_mut()) {
            s.remove(&key);
        }
    });
    Ok(())
}

#[tauri::command]
fn addon_remove_folder(state: State<AppState>, folder: String) -> Result<(), String> {
    addons::remove_folder(&game::addons_dir(&state.config.load()), &folder)
}

#[tauri::command]
fn creds_status(state: State<AppState>) -> Value {
    let session = state
        .session
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clone();
    creds::status(&state.config, &session)
}

/// Sets the session credentials; with `remember`, also saves them in the system store.
#[tauri::command]
fn creds_set(
    state: State<AppState>,
    email: String,
    password: String,
    remember: bool,
) -> Result<Value, String> {
    let c = Creds {
        email: email.trim().to_string(),
        password,
    };
    if c.email.is_empty() || c.password.is_empty() {
        return Err("email and password required".into());
    }
    *state.session.lock().unwrap_or_else(|e| e.into_inner()) = Some(c.clone());
    let saved = if remember {
        creds::save(&state.config, &c).map(|_| true)?
    } else {
        creds::clear_saved(&state.config);
        false
    };
    Ok(json!({ "email": c.email, "saved": saved }))
}

#[tauri::command]
async fn creds_clear(app: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    *state.session.lock().unwrap_or_else(|e| e.into_inner()) = None;
    creds::clear_saved(&state.config);
    if let Some(w) = app.get_webview_window(portal::LABEL) {
        // ends the site session stored in the portal profile
        let cfg = state.config.load();
        if let Ok(u) = url::Url::parse(&format!("{}/logout", server_url(&cfg))) {
            let _ = w.navigate(u);
        }
    }
    Ok(())
}

// Async on purpose: creating a window from a synchronous command deadlocks on
// Windows (WebView2), leaving a blank window that cannot be closed.
#[tauri::command]
async fn portal_open(
    app: AppHandle,
    state: State<'_, AppState>,
    path: String,
) -> Result<(), String> {
    if !path.starts_with('/') || path.starts_with("//") {
        return Err("invalid path".into());
    }
    let cfg = state.config.load();
    let server = server_url(&cfg);
    let url = url::Url::parse(&format!("{server}{path}")).map_err(|e| e.to_string())?;
    let creds = state
        .session
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clone()
        .or_else(|| creds::load_saved(&state.config));
    portal::open(&app, url, creds, &server, true)
}

/// Checks the session credentials in a hidden portal window (sign-in from the launcher).
#[tauri::command]
async fn portal_verify(app: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    let cfg = state.config.load();
    let server = server_url(&cfg);
    let url = url::Url::parse(&format!("{server}/dashboard")).map_err(|e| e.to_string())?;
    let creds = state
        .session
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clone();
    if creds.is_none() {
        return Err("no credentials".into());
    }
    portal::open(&app, url, creds, &server, false)
}

/// The only command the portal window (server pages) may call.
#[tauri::command]
fn portal_report(app: AppHandle, status: String, message: String) {
    portal::report(&app, &status, &message);
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .setup(|app| {
            let dir = data_dir(app.handle());
            app.manage(AppState {
                config: Config::new(dir),
                session: Mutex::new(None),
            });
            app.manage(Mutex::new(portal::PortalState::default()));
            Ok(())
        })
        .on_window_event(|window, event| {
            if window.label() == "main" {
                if let tauri::WindowEvent::Destroyed = event {
                    window.app_handle().exit(0);
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            app_info,
            get_config,
            set_config,
            fetch_page,
            game_check,
            launch_game,
            addons_scan,
            addons_ensure_dir,
            addons_open_dir,
            addon_install,
            addon_latest,
            collection_manifest,
            addon_remove_source,
            addon_remove_folder,
            creds_status,
            creds_set,
            creds_clear,
            portal_open,
            portal_verify,
            portal_report,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Nexus Launcher");
}
