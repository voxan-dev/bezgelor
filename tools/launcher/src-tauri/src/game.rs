//! Finding and starting the WildStar client.
//!
//! WildStar64.exe reads the first word of its command line as `/auth`; with the
//! program name in front it starts the 32-bit patcher instead. So:
//! * Windows: `CreateProcessW` with the program as application name and a command
//!   line of the arguments only (what the server's own .bat does).
//! * Linux: Bezgelor's own setup (`bezgelor-launcher play`, Proton-GE via
//!   umu-launcher) with its starter program; Wine itself always puts the program
//!   name first.
//! * macOS (experimental): Bezgelor's `wildstar-wine.sh` with a configured Wine.

use crate::config::{get_str, server_host};
use serde_json::{Map, Value};
use std::path::{Path, PathBuf};

pub fn find_exe(dir: &str) -> Option<PathBuf> {
    if dir.trim().is_empty() {
        return None;
    }
    let d = Path::new(dir.trim());
    [
        d.join("Client64").join("WildStar64.exe"),
        d.join("WildStar64.exe"),
    ]
    .into_iter()
    .find(|p| p.is_file())
}

/// The folder holding Client64 (Bezgelor's "client folder").
pub fn client_dir_of(exe: &Path) -> PathBuf {
    let d = exe.parent().unwrap_or(exe);
    if d.file_name()
        .map(|n| n.to_string_lossy().eq_ignore_ascii_case("client64"))
        .unwrap_or(false)
    {
        d.parent().unwrap_or(d).to_path_buf()
    } else {
        d.to_path_buf()
    }
}

#[cfg_attr(not(any(windows, test)), allow(dead_code))]
/// Game languages installed in the client: `Patch/ClientData<EN|DE|FR>.archive`
/// and `.index` next to Client64. Empty when there is no Patch folder (unknown).
pub fn installed_langs(game_dir: &str) -> Vec<String> {
    let Some(exe) = find_exe(game_dir) else {
        return Vec::new();
    };
    let patch = client_dir_of(&exe).join("Patch");
    let Ok(rd) = std::fs::read_dir(&patch) else {
        return Vec::new();
    };
    let names: Vec<String> = rd
        .flatten()
        .map(|e| e.file_name().to_string_lossy().to_lowercase())
        .collect();
    ["en", "de", "fr"]
        .iter()
        .filter(|l| {
            names.contains(&format!("clientdata{l}.archive"))
                && names.contains(&format!("clientdata{l}.index"))
        })
        .map(|l| l.to_string())
        .collect()
}

#[cfg_attr(not(any(windows, test)), allow(dead_code))]
pub fn launch_args(host: &str, lang: &str) -> String {
    format!("/auth {host} /authNc {host} /lang {lang} /patcher {host} /SettingsKey WildStar /realmDataCenterId 9")
}

fn home() -> PathBuf {
    std::env::var_os("HOME")
        .or_else(|| std::env::var_os("USERPROFILE"))
        .map(PathBuf::from)
        .unwrap_or_default()
}

fn xdg(var: &str, default: &str) -> PathBuf {
    std::env::var_os(var)
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home().join(default))
}

/// SERVER / CLIENT_DIR / PREFIX from ~/.config/bezgelor/linux.conf, with the
/// installer's defaults (read as text, never sourced).
pub fn bezgelor_linux_conf() -> (String, PathBuf, PathBuf) {
    let data = xdg("XDG_DATA_HOME", ".local/share");
    let conf = xdg("XDG_CONFIG_HOME", ".config")
        .join("bezgelor")
        .join("linux.conf");
    let (mut server, mut client, mut prefix) = (String::new(), String::new(), String::new());
    if let Ok(text) = std::fs::read_to_string(conf) {
        let re = regex::Regex::new(r#"^(SERVER|CLIENT_DIR|PREFIX)="(.*)"\s*$"#).unwrap();
        for line in text.lines() {
            if let Some(c) = re.captures(line) {
                match &c[1] {
                    "SERVER" => server = c[2].to_string(),
                    "CLIENT_DIR" => client = c[2].to_string(),
                    _ => prefix = c[2].to_string(),
                }
            }
        }
    }
    let prefix = if prefix.is_empty() {
        data.join("bezgelor").join("prefix")
    } else {
        PathBuf::from(prefix)
    };
    let client = if client.is_empty() {
        data.join("bezgelor").join("client")
    } else {
        PathBuf::from(client)
    };
    (server, client, prefix)
}

pub fn find_bezgelor_launcher() -> Option<PathBuf> {
    if !cfg!(target_os = "linux") {
        return None;
    }
    let mut cands = vec![home().join(".local/bin/bezgelor-launcher")];
    if let Some(path) = std::env::var_os("PATH") {
        cands.extend(std::env::split_paths(&path).map(|p| p.join("bezgelor-launcher")));
    }
    cands.into_iter().find(|p| is_executable(p))
}

#[cfg(unix)]
fn is_executable(p: &Path) -> bool {
    use std::os::unix::fs::PermissionsExt;
    p.is_file()
        && std::fs::metadata(p)
            .map(|m| m.permissions().mode() & 0o111 != 0)
            .unwrap_or(false)
}
#[cfg(not(unix))]
fn is_executable(p: &Path) -> bool {
    p.is_file()
}

pub fn detect_game_dir(cfg: &Map<String, Value>) -> String {
    if let Some(d) = get_str(cfg, "game_dir") {
        return d;
    }
    let mut cands: Vec<PathBuf> = Vec::new();
    if cfg!(windows) {
        for d in [
            r"C:\Program Files (x86)\NCSOFT\WildStar",
            r"C:\Program Files\NCSOFT\WildStar",
            r"C:\Program Files (x86)\Steam\steamapps\common\WildStar",
            r"C:\Games\WildStar",
            r"D:\Games\WildStar",
        ] {
            cands.push(PathBuf::from(d));
        }
    } else if cfg!(target_os = "linux") {
        let (_, client, prefix) = bezgelor_linux_conf();
        cands.push(client);
        cands.push(prefix.join("drive_c/Program Files (x86)/NCSOFT/WildStar"));
        cands.push(home().join("Games/WildStar"));
    } else {
        if let Some(p) = get_str(cfg, "mac_prefix") {
            cands.push(PathBuf::from(p).join("drive_c/Program Files (x86)/NCSOFT/WildStar"));
        }
        cands.push(home().join("Games/WildStar"));
    }
    cands
        .into_iter()
        .find(|d| find_exe(&d.to_string_lossy()).is_some())
        .map(|d| d.to_string_lossy().to_string())
        .unwrap_or_default()
}

pub fn default_addons_dir(cfg: &Map<String, Value>) -> String {
    let p = if cfg!(windows) {
        std::env::var_os("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| home().join("AppData/Roaming"))
            .join("NCSOFT")
            .join("WildStar")
            .join("Addons")
    } else if cfg!(target_os = "linux") {
        // Proton runs the game as Windows user "steamuser" inside the prefix.
        bezgelor_linux_conf()
            .2
            .join("drive_c/users/steamuser/AppData/Roaming/NCSOFT/WildStar/Addons")
    } else {
        // CrossOver bottles use the Windows user "crossover".
        let prefix = get_str(cfg, "mac_prefix")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                home().join("Library/Application Support/CrossOver/Bottles/WildStar")
            });
        prefix.join("drive_c/users/crossover/AppData/Roaming/NCSOFT/WildStar/Addons")
    };
    p.to_string_lossy().to_string()
}

pub fn addons_dir(cfg: &Map<String, Value>) -> PathBuf {
    PathBuf::from(get_str(cfg, "addons_dir").unwrap_or_else(|| default_addons_dir(cfg)))
}

pub fn launch(cfg: &Map<String, Value>) -> Result<(), String> {
    let game_dir = detect_game_dir(cfg);
    let exe = find_exe(&game_dir).ok_or("WildStar64.exe not found")?;
    let lang = get_str(cfg, "client_lang").unwrap_or_else(|| "en".into());
    let langs = installed_langs(&game_dir);
    if !langs.is_empty() && !langs.contains(&lang) {
        // the client would not start; say so instead of failing silently
        return Err(format!("lang_missing:{lang}:{}", langs.join(",")));
    }
    let host = server_host(cfg);
    launch_platform(&exe, &host, &lang, cfg)
}

#[cfg(windows)]
fn launch_platform(
    exe: &Path,
    host: &str,
    lang: &str,
    _cfg: &Map<String, Value>,
) -> Result<(), String> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::Threading::{
        CreateProcessW, PROCESS_INFORMATION, STARTUPINFOW,
    };

    fn wide(s: &std::ffi::OsStr) -> Vec<u16> {
        s.encode_wide().chain(std::iter::once(0)).collect()
    }
    let app = wide(exe.as_os_str());
    let mut cmdline = wide(std::ffi::OsStr::new(&launch_args(host, lang)));
    let cwd = wide(exe.parent().ok_or("no client folder")?.as_os_str());
    let mut si: STARTUPINFOW = unsafe { std::mem::zeroed() };
    si.cb = std::mem::size_of::<STARTUPINFOW>() as u32;
    let mut pi: PROCESS_INFORMATION = unsafe { std::mem::zeroed() };
    // SAFETY: all pointers refer to live, NUL-terminated buffers for the duration of the call;
    // cmdline is mutable as CreateProcessW requires.
    let ok = unsafe {
        CreateProcessW(
            app.as_ptr(),
            cmdline.as_mut_ptr(),
            std::ptr::null(),
            std::ptr::null(),
            0,
            0,
            std::ptr::null(),
            cwd.as_ptr(),
            &si,
            &mut pi,
        )
    };
    if ok == 0 {
        return Err(format!(
            "CreateProcess failed: {}",
            std::io::Error::last_os_error()
        ));
    }
    unsafe {
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
    }
    Ok(())
}

#[cfg(target_os = "linux")]
fn launch_platform(
    exe: &Path,
    host: &str,
    lang: &str,
    cfg: &Map<String, Value>,
) -> Result<(), String> {
    use std::os::unix::process::CommandExt;
    use std::time::{Duration, Instant};
    let launcher = find_bezgelor_launcher().ok_or("linux_no_launcher")?;
    let (conf_server, _, _) = bezgelor_linux_conf();
    let mut cmd = std::process::Command::new(launcher);
    cmd.arg("play");
    if let Some(h) = linux_server_arg(&crate::config::server_url(cfg), host, &conf_server) {
        cmd.args(["--server", &h]);
    }
    cmd.arg("--client-dir").arg(client_dir_of(exe));
    if lang != "en" {
        // bezgelor-launcher puts /lang en into its command line; a newer one replaces it with
        // a /lang given after --, an older one appends it
        cmd.args(["--", "/lang", lang]);
    }
    let (remove, set) = child_env_fixes(std::env::vars());
    for k in remove {
        cmd.env_remove(k);
    }
    cmd.envs(set);
    // Errors before bezgelor-launcher opens its own log go to stderr: keep them in a file.
    let err_path = std::env::temp_dir().join("nexus-launcher-play.err");
    let stderr = std::fs::File::create(&err_path)
        .map(std::process::Stdio::from)
        .unwrap_or_else(|_| std::process::Stdio::null());
    cmd.stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(stderr)
        .process_group(0);
    let log_file = bezgelor_log_file();
    let log_start = std::fs::metadata(&log_file).map(|m| m.len()).unwrap_or(0);
    let mut child = cmd.spawn().map_err(|e| e.to_string())?;
    // bezgelor-launcher checks the setup and then becomes umu-run (exec), which keeps running
    // with the game. An exit within the first seconds means it refused to start: say why.
    let t0 = Instant::now();
    while t0.elapsed() < Duration::from_secs(4) {
        match child.try_wait() {
            Ok(Some(st)) if st.success() => return Ok(()),
            Ok(Some(st)) => {
                let early = std::fs::read_to_string(&err_path).unwrap_or_default();
                // only what this start added to the log
                let log = std::fs::read(&log_file)
                    .ok()
                    .and_then(|b| b.get(log_start as usize..).map(|b| b.to_vec()))
                    .map(|b| String::from_utf8_lossy(&b).to_string())
                    .unwrap_or_default();
                return Err(play_failure(st.code(), &early, &log));
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(150)),
            Err(_) => break,
        }
    }
    // reap it when the game ends, so no zombie is left behind
    std::thread::spawn(move || {
        let _ = child.wait();
    });
    Ok(())
}

#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
/// The --server for bezgelor-launcher: the launcher's own server, unless that is the default
/// and the Linux installer's configuration names one (what `bezgelor-launcher play` uses alone).
fn linux_server_arg(server_url: &str, host: &str, conf_server: &str) -> Option<String> {
    if server_url == crate::config::DEFAULT_SERVER && !conf_server.trim().is_empty() {
        None
    } else {
        Some(host.to_string())
    }
}

#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
/// bezgelor-launcher's log (it writes there when not started from a terminal).
fn bezgelor_log_file() -> PathBuf {
    std::env::var_os("WILDSTAR_LOG_DIR")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| xdg("XDG_DATA_HOME", ".local/share").join("bezgelor/logs"))
        .join("launcher.log")
}

#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
/// The message for a bezgelor-launcher that exited early: its "Error:" line (from stderr, or
/// from what this start added to its log), else the last line it wrote, else the exit code.
fn play_failure(code: Option<i32>, early: &str, log: &str) -> String {
    let ansi = regex::Regex::new(r"\x1b\[[0-9;]*[A-Za-z]").unwrap();
    let text = ansi.replace_all(&format!("{early}\n{log}"), "").to_string();
    let lines: Vec<&str> = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    let pick = lines
        .iter()
        .rev()
        .find_map(|l| l.strip_prefix("Error:"))
        .map(|l| l.trim().to_string())
        .or_else(|| {
            lines
                .last()
                .filter(|l| !l.ends_with("---"))
                .map(|l| l.to_string())
        });
    let code = code.map(|c| c.to_string()).unwrap_or_else(|| "?".into());
    match pick {
        Some(m) => format!("bezgelor-launcher: {m}"),
        None => format!(
            "bezgelor-launcher exited (code {code}); log: {}",
            bezgelor_log_file().display()
        ),
    }
}

#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
/// The environment for bezgelor-launcher without what the AppImage runtime set for the launcher
/// itself: paths into the mounted image (PYTHONHOME, PYTHONPATH, LD_LIBRARY_PATH, GTK/GIO/GStreamer
/// modules, XDG_DATA_DIRS) and its own variables. umu-run is a Python program and Proton loads
/// system libraries, so these break the game start. Returns (variables to remove, to set).
fn child_env_fixes(
    vars: impl Iterator<Item = (String, String)>,
) -> (Vec<String>, Vec<(String, String)>) {
    let vars: Vec<(String, String)> = vars.collect();
    let appdir = vars
        .iter()
        .find(|(k, _)| k == "APPDIR")
        .map(|(_, v)| v.trim_end_matches('/').to_string())
        .filter(|v| v.len() > 1);
    let in_image = appdir.is_some() || vars.iter().any(|(k, _)| k == "APPIMAGE");
    let (mut remove, mut set) = (Vec::new(), Vec::new());
    for (k, v) in &vars {
        let own = matches!(
            k.as_str(),
            "APPDIR" | "APPIMAGE" | "ARGV0" | "OWD" | "GDK_BACKEND"
        ) || k.starts_with("APPIMAGE_");
        if in_image && own {
            remove.push(k.clone());
            continue;
        }
        let Some(dir) = &appdir else { continue };
        if !v.contains(dir.as_str()) {
            continue;
        }
        let kept: Vec<&str> = v
            .split(':')
            .filter(|p| !p.is_empty() && *p != dir && !p.starts_with(&format!("{dir}/")))
            .collect();
        if kept.is_empty() || !v.contains(':') {
            remove.push(k.clone());
        } else {
            set.push((k.clone(), kept.join(":")));
        }
    }
    (remove, set)
}

#[cfg(target_os = "macos")]
fn launch_platform(
    exe: &Path,
    host: &str,
    lang: &str,
    cfg: &Map<String, Value>,
) -> Result<(), String> {
    use std::os::unix::process::CommandExt;
    let script = get_str(cfg, "mac_script").ok_or("mac_no_script")?;
    let wine = get_str(cfg, "mac_wine").ok_or("mac_no_wine")?;
    let prefix = get_str(cfg, "mac_prefix").ok_or("mac_no_prefix")?;
    let mut cmd = std::process::Command::new("/bin/bash");
    cmd.arg(script).arg(host);
    if lang != "en" {
        cmd.args(["/lang", lang]);
    }
    cmd.env("WILDSTAR_WINE", wine)
        .env("WILDSTAR_PREFIX", prefix)
        .env("WILDSTAR_CLIENT_DIR", client_dir_of(exe))
        .env(
            "WILDSTAR_WINE_ARGS",
            get_str(cfg, "mac_wine_args").unwrap_or_default(),
        )
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .process_group(0);
    cmd.spawn().map(|_| ()).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn args_and_dirs() {
        assert_eq!(
            launch_args("bezgelor.com", "de"),
            "/auth bezgelor.com /authNc bezgelor.com /lang de /patcher bezgelor.com /SettingsKey WildStar /realmDataCenterId 9"
        );
        let t = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(t.path().join("WS/Client64")).unwrap();
        std::fs::write(t.path().join("WS/Client64/WildStar64.exe"), b"").unwrap();
        let exe = find_exe(&t.path().join("WS").to_string_lossy()).unwrap();
        assert_eq!(client_dir_of(&exe), t.path().join("WS"));
        assert!(installed_langs(&t.path().join("WS").to_string_lossy()).is_empty());
        std::fs::create_dir_all(t.path().join("WS/Patch")).unwrap();
        for f in [
            "ClientDataEN.archive",
            "ClientDataEN.index",
            "ClientDataDE.archive",
            "ClientDataDE.index",
            "ClientDataFR.index",
        ] {
            std::fs::write(t.path().join("WS/Patch").join(f), b"").unwrap();
        }
        assert_eq!(
            installed_langs(&t.path().join("WS").to_string_lossy()),
            vec!["en", "de"]
        );
        let exe2 = find_exe(&t.path().join("WS/Client64").to_string_lossy()).unwrap();
        assert_eq!(client_dir_of(&exe2), t.path().join("WS"));
    }

    #[test]
    fn linux_server_choice() {
        let d = crate::config::DEFAULT_SERVER;
        assert_eq!(linux_server_arg(d, "bezgelor.com", "my.server"), None);
        assert_eq!(
            linux_server_arg(d, "bezgelor.com", ""),
            Some("bezgelor.com".into())
        );
        assert_eq!(
            linux_server_arg("https://other.example", "other.example", "my.server"),
            Some("other.example".into())
        );
    }

    #[test]
    fn appimage_env_is_cleaned() {
        let v = |a: &str, b: &str| (a.to_string(), b.to_string());
        let (remove, set) = child_env_fixes(
            vec![
                v("APPDIR", "/tmp/.mount_NexusX"),
                v("APPIMAGE", "/home/s/Nexus.AppImage"),
                v("GDK_BACKEND", "x11"),
                v("PYTHONHOME", "/tmp/.mount_NexusX/usr"),
                v("LD_LIBRARY_PATH", "/tmp/.mount_NexusX/usr/lib:/opt/x"),
                v(
                    "XDG_DATA_DIRS",
                    "/tmp/.mount_NexusX/usr/share:/usr/local/share:/usr/share",
                ),
                v("HOME", "/home/s"),
                v("PROTONPATH", "GE-Proton"),
            ]
            .into_iter(),
        );
        for k in ["APPDIR", "APPIMAGE", "GDK_BACKEND", "PYTHONHOME"] {
            assert!(remove.contains(&k.to_string()), "{k}");
        }
        assert!(set.contains(&v("LD_LIBRARY_PATH", "/opt/x")));
        assert!(set.contains(&v("XDG_DATA_DIRS", "/usr/local/share:/usr/share")));
        assert_eq!(remove.len() + set.len(), 6);
        // outside an AppImage nothing changes (GDK_BACKEND is the user's own then)
        let (r, s) =
            child_env_fixes(vec![v("GDK_BACKEND", "wayland"), v("HOME", "/h")].into_iter());
        assert!(r.is_empty() && s.is_empty());
    }

    #[test]
    fn play_failure_message() {
        let log = "\n--- 2026-12-06 11:00:00 ---\nNo client folder is set; using /x\n\x1b[31mError:\x1b[0m umu-run not found. Run: bezgelor-launcher doctor\n";
        assert_eq!(
            play_failure(Some(1), "", log),
            "bezgelor-launcher: umu-run not found. Run: bezgelor-launcher doctor"
        );
        assert_eq!(
            play_failure(Some(1), "Error: 'x y' is not a valid server address.\n", ""),
            "bezgelor-launcher: 'x y' is not a valid server address."
        );
        assert!(play_failure(Some(2), "", "").contains("code 2"));
    }
}
