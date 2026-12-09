//! WildStar addons: scanning the addon folder (toc.xml), sources (Git, CurseForge,
//! plain zip URL), resolving their latest version, and installing an archive
//! safely (no path traversal, staged copy, atomic replace).

use crate::net;
use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::Read;
use std::path::{Component, Path, PathBuf};

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Source {
    /// "git" | "curseforge" | "url" | "collection"
    /// (collection: `url` = "<GitHub repo URL>#<addon name>", one entry of the repo's addons/manifest.json)
    pub kind: String,
    pub url: String,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub default_name: Option<String>,
}

#[derive(Serialize)]
pub struct Installed {
    pub folder: String,
    pub title: String,
    pub author: Option<String>,
}

pub struct Remote {
    pub reference: String,
    pub label: String,
    pub title: Option<String>,
    pub downloads: Vec<String>,
}

// ── toc.xml ──────────────────────────────────────────────────────────────────

fn toc_path(dir: &Path) -> Option<PathBuf> {
    fs::read_dir(dir).ok()?.flatten().find_map(|e| {
        let name = e.file_name().to_string_lossy().to_lowercase();
        (name == "toc.xml" && e.path().is_file()).then(|| e.path())
    })
}

pub fn read_toc(dir: &Path) -> Option<(Option<String>, Option<String>)> {
    let text = fs::read_to_string(toc_path(dir)?).ok()?;
    let text = text.trim_start_matches('\u{feff}');
    let doc = roxmltree::Document::parse(text).ok()?;
    let root = doc.root_element();
    let attr = |k: &str| {
        root.attribute(k)
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
    };
    Some((attr("Name"), attr("Author")))
}

pub fn scan(dir: &Path) -> Vec<Installed> {
    let mut out = Vec::new();
    let Ok(rd) = fs::read_dir(dir) else {
        return out;
    };
    for e in rd.flatten() {
        let p = e.path();
        let folder = e.file_name().to_string_lossy().to_string();
        if !p.is_dir() || folder.ends_with(".tmp_install") {
            continue;
        }
        let (name, author) = read_toc(&p).unwrap_or((None, None));
        out.push(Installed {
            title: name.unwrap_or_else(|| folder.clone()),
            folder,
            author,
        });
    }
    out.sort_by_key(|a| a.folder.to_lowercase());
    out
}

// ── sources ─────────────────────────────────────────────────────────────────

pub fn source_key(kind: &str, url: &str) -> String {
    let mut u = url.trim().trim_end_matches('/').to_lowercase();
    if u.ends_with(".git") {
        u.truncate(u.len() - 4);
    }
    format!("{kind}:{u}")
}

const GIT_HOSTS: &[&str] = &["github.com", "gitlab.com", "gitea.com", "codeberg.org"];

pub fn is_git_url(url: &str) -> bool {
    let Ok(u) = url::Url::parse(url.trim()) else {
        return false;
    };
    let host = u.host_str().unwrap_or("").to_lowercase();
    let segs = u
        .path_segments()
        .map(|s| s.filter(|x| !x.is_empty()).count())
        .unwrap_or(0);
    u.scheme() == "https"
        && segs >= 2
        && GIT_HOSTS
            .iter()
            .any(|h| host == *h || host.ends_with(&format!(".{h}")))
}

/// (kind, repo_url, owner, repo, api_base)
pub fn git_parts(url: &str) -> Result<(String, String, String, String, String), String> {
    if !is_git_url(url) {
        return Err("not a supported Git URL".into());
    }
    let u = url::Url::parse(url.trim()).map_err(|e| e.to_string())?;
    let host = u.host_str().unwrap_or("").to_lowercase();
    let segs: Vec<&str> = u
        .path_segments()
        .unwrap()
        .filter(|s| !s.is_empty())
        .collect();
    let owner = segs[0].to_string();
    let repo = segs[1].trim_end_matches(".git").to_string();
    let origin = format!("https://{host}");
    let repo_url = format!("{origin}/{owner}/{repo}");
    let (kind, api) = if host.ends_with("github.com") {
        ("github", "https://api.github.com".to_string())
    } else if host.ends_with("gitlab.com") {
        ("gitlab", format!("{origin}/api/v4"))
    } else {
        ("gitea", format!("{origin}/api/v1"))
    };
    Ok((kind.into(), repo_url, owner, repo, api))
}

pub fn cf_slug(url: &str) -> Option<String> {
    let re = Regex::new(r"^https://(?:www\.)?curseforge\.com/wildstar/ws-addons/([A-Za-z0-9_\-]+)")
        .unwrap();
    re.captures(url.trim()).map(|c| c[1].to_string())
}

fn cf_download_urls(mod_id: i64, file_id: i64, name: &str) -> Vec<String> {
    let (a, b) = (file_id / 1000, file_id % 1000);
    let fname: String = url::form_urlencoded::byte_serialize(name.as_bytes())
        .collect::<String>()
        .replace('+', "%20");
    vec![
        format!("https://edge.forgecdn.net/files/{a}/{b}/{fname}"),
        format!("https://mediafilez.forgecdn.net/files/{a}/{b}/{fname}"),
        format!("https://www.curseforge.com/api/v1/mods/{mod_id}/files/{file_id}/download"),
    ]
}

// ── collections: a GitHub repo with addons/manifest.json + addons/<folder>/ ──

/// Folder of a collection repository that holds manifest.json and the addon folders.
pub const COLLECTION_DIR: &str = "addons";

/// "https://github.com/o/r#Name" → (repo_url, owner, repo, name)
pub fn collection_parts(url: &str) -> Result<(String, String, String, String), String> {
    let (repo_url, name) = url
        .split_once('#')
        .ok_or("collection URL without addon name")?;
    let (kind, repo_url, owner, repo, _) = git_parts(repo_url)?;
    if kind != "github" {
        return Err("collections must be on GitHub".into());
    }
    let name = url::form_urlencoded::parse(format!("n={name}").as_bytes())
        .next()
        .map(|(_, v)| v.into_owned())
        .unwrap_or_default();
    Ok((repo_url, owner, repo, name))
}

pub async fn collection_manifest(repo_url: &str, site_host: &str) -> Result<Value, String> {
    let (_, _, owner, repo, _) = git_parts(repo_url)?;
    let api = net::hosts(net::API_HOSTS, site_host);
    net::get_json(
        &format!(
            "https://raw.githubusercontent.com/{owner}/{repo}/HEAD/{COLLECTION_DIR}/manifest.json"
        ),
        &api,
    )
    .await
}

/// File paths (relative to `addons/`) of the blobs in a GitHub tree listing; symlinks are skipped.
pub fn tree_blobs(tree: &Value) -> Vec<String> {
    tree["tree"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter(|e| e["type"] == "blob" && e["mode"] != "120000")
                .filter_map(|e| e["path"].as_str().map(String::from))
                .collect()
        })
        .unwrap_or_default()
}

/// Latest commit of the collection repository and the files below its `addons/` folder.
/// Three GitHub API calls; kept for 10 minutes so installing several addons of the
/// collection does not run into the API limit.
async fn collection_tree(
    base: &str,
    owner: &str,
    repo: &str,
    api: &[String],
) -> Result<(String, Vec<String>), String> {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};
    static CACHE: Mutex<Option<(String, Instant, String, Vec<String>)>> = Mutex::new(None);
    let key = format!("{owner}/{repo}");
    if let Some((k, t, c, f)) = CACHE.lock().unwrap_or_else(|e| e.into_inner()).as_ref() {
        if *k == key && t.elapsed() < Duration::from_secs(600) {
            return Ok((c.clone(), f.clone()));
        }
    }
    let commit = net::get_json(&format!("{base}/repos/{owner}/{repo}/commits/HEAD"), api).await?;
    let sha = commit["sha"].as_str().ok_or("no commit found")?.to_string();
    let root_sha = commit["commit"]["tree"]["sha"]
        .as_str()
        .ok_or("no tree in commit")?;
    let root = net::get_json(
        &format!("{base}/repos/{owner}/{repo}/git/trees/{root_sha}"),
        api,
    )
    .await?;
    let dir_sha = root["tree"]
        .as_array()
        .and_then(|a| {
            a.iter()
                .find(|e| e["path"] == COLLECTION_DIR && e["type"] == "tree")
        })
        .and_then(|e| e["sha"].as_str())
        .ok_or("repository has no addons/ folder")?
        .to_string();
    let tree = net::get_json(
        &format!("{base}/repos/{owner}/{repo}/git/trees/{dir_sha}?recursive=1"),
        api,
    )
    .await?;
    if tree["truncated"].as_bool() == Some(true) {
        return Err("addon file list truncated by GitHub".into());
    }
    let files = tree_blobs(&tree);
    *CACHE.lock().unwrap_or_else(|e| e.into_inner()) =
        Some((key, Instant::now(), sha.clone(), files.clone()));
    Ok((sha, files))
}

/// Downloads only the files of `folders` from the collection's `addons/` folder
/// (file list from the GitHub API, files from raw.githubusercontent.com, pinned to
/// one commit) into `dest/addons/<folder>/` — not the whole repository.
pub async fn collection_fetch(
    repo_url: &str,
    folders: &[String],
    dest: &Path,
    site_host: &str,
) -> Result<(), String> {
    let (_, _, owner, repo, base) = git_parts(repo_url)?;
    if let Some(f) = folders.iter().find(|f| !is_plain_name(f)) {
        return Err(format!("invalid folder name {f}"));
    }
    let api = net::hosts(net::API_HOSTS, site_host);
    let (commit, files) = collection_tree(&base, &owner, &repo, &api).await?;
    for path in files.iter().filter(|p| {
        folders
            .iter()
            .any(|f| p.split('/').next() == Some(f.as_str()))
    }) {
        let rel = Path::new(path);
        if rel.components().any(|c| !matches!(c, Component::Normal(_))) {
            continue;
        }
        let mut u =
            url::Url::parse("https://raw.githubusercontent.com/").map_err(|e| e.to_string())?;
        u.path_segments_mut()
            .map_err(|_| "bad URL")?
            .pop_if_empty()
            .extend([
                owner.as_str(),
                repo.as_str(),
                commit.as_str(),
                COLLECTION_DIR,
            ])
            .extend(path.split('/'));
        let (bytes, _) = net::get(u.as_str(), &api, 60)
            .await
            .map_err(|e| format!("{path}: {e}"))?;
        let target = dest.join(COLLECTION_DIR).join(rel);
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        fs::write(&target, bytes).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn manifest_entry<'a>(manifest: &'a Value, name: &str) -> Option<&'a Value> {
    manifest["addons"]
        .as_array()?
        .iter()
        .find(|a| a["name"].as_str() == Some(name))
}

/// The folders a collection entry consists of, from the manifest.
pub fn manifest_folders(entry: &Value) -> Vec<String> {
    entry["folders"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|v| v.as_str())
                .filter(|f| is_plain_name(f))
                .map(String::from)
                .collect()
        })
        .unwrap_or_default()
}

/// The latest version of a source and where to download it.
pub async fn resolve(src: &Source, site_host: &str) -> Result<Remote, String> {
    let api = net::hosts(net::API_HOSTS, site_host);
    match src.kind.as_str() {
        "git" => {
            let (kind, repo_url, owner, repo, base) = git_parts(&src.url)?;
            let sha = match kind.as_str() {
                "github" => net::get_json(
                    &format!("{base}/repos/{owner}/{repo}/commits?per_page=1"),
                    &api,
                )
                .await?
                .get(0)
                .and_then(|c| c["sha"].as_str().map(String::from)),
                "gitlab" => {
                    let proj: String =
                        url::form_urlencoded::byte_serialize(format!("{owner}/{repo}").as_bytes())
                            .collect();
                    net::get_json(
                        &format!("{base}/projects/{proj}/repository/commits?per_page=1"),
                        &api,
                    )
                    .await?
                    .get(0)
                    .and_then(|c| c["id"].as_str().map(String::from))
                }
                _ => net::get_json(
                    &format!("{base}/repos/{owner}/{repo}/commits?limit=1"),
                    &api,
                )
                .await?
                .get(0)
                .and_then(|c| c["sha"].as_str().map(String::from)),
            }
            .ok_or("no commits found")?;
            let zip = if kind == "gitlab" {
                format!("{repo_url}/-/archive/{sha}/{repo}-{sha}.zip")
            } else {
                format!("{repo_url}/archive/{sha}.zip")
            };
            Ok(Remote {
                label: sha[..8.min(sha.len())].to_string(),
                reference: sha,
                title: Some(repo),
                downloads: vec![zip],
            })
        }
        "curseforge" => {
            let slug = cf_slug(&src.url).ok_or("not a CurseForge WildStar project URL")?;
            let info = net::get_json(
                &format!("https://api.cfwidget.com/wildstar/ws-addons/{slug}"),
                &api,
            )
            .await?;
            let file = info
                .get("download")
                .filter(|f| f.is_object())
                .or_else(|| info["files"].get(0))
                .ok_or("no files on CurseForge")?;
            let file_id = file["id"].as_i64().ok_or("no file id")?;
            let name = file["name"].as_str().unwrap_or("addon.zip");
            Ok(Remote {
                reference: file_id.to_string(),
                label: file["display"].as_str().unwrap_or(name).to_string(),
                title: info["title"].as_str().map(String::from),
                downloads: cf_download_urls(info["id"].as_i64().unwrap_or(0), file_id, name),
            })
        }
        "collection" => {
            let (repo_url, _, _, name) = collection_parts(&src.url)?;
            let manifest = collection_manifest(&repo_url, site_host).await?;
            let entry = manifest_entry(&manifest, &name)
                .ok_or_else(|| format!("{name} is not in the collection"))?;
            let version = entry["version"].as_str().unwrap_or("").trim().to_string();
            let folders = manifest_folders(entry);
            let label = if version.is_empty() {
                "–".to_string()
            } else {
                version.clone()
            };
            Ok(Remote {
                // a change of version or of the folder list counts as an update
                reference: format!("{version}|{}", folders.join(",")),
                label,
                title: Some(name),
                // files are fetched one by one with collection_fetch, not as an archive
                downloads: Vec::new(),
            })
        }
        "url" => {
            let allowed = net::hosts(net::ZIP_HOSTS, site_host);
            let mut reference = None;
            if let Ok(h) = net::head(&src.url, &allowed).await {
                for k in ["x-checksum-sha256", "etag", "last-modified"] {
                    if let Some(v) = h.get(k).and_then(|v| v.to_str().ok()) {
                        reference = Some(v.trim_matches('"').to_string());
                        break;
                    }
                }
            }
            let reference = match reference {
                Some(r) => r,
                None => hex::encode(Sha256::digest(net::get(&src.url, &allowed, 60).await?.0)),
            };
            Ok(Remote {
                label: reference.chars().take(8).collect(),
                reference,
                title: None,
                downloads: vec![src.url.clone()],
            })
        }
        k => Err(format!("unknown source kind {k}")),
    }
}

pub async fn download(remote: &Remote, site_host: &str) -> Result<Vec<u8>, String> {
    let allowed = net::hosts(net::ZIP_HOSTS, site_host);
    let mut last = String::from("no download URL");
    for u in &remote.downloads {
        match net::get(u, &allowed, 180).await {
            Ok((b, _)) => return Ok(b),
            Err(e) => last = e,
        }
    }
    Err(last)
}

// ── install ─────────────────────────────────────────────────────────────────

fn sanitize(name: &str) -> String {
    let s: String = name
        .chars()
        .filter(|c| {
            !matches!(c, '<' | '>' | ':' | '"' | '/' | '\\' | '|' | '?' | '*') && !c.is_control()
        })
        .collect();
    let s = s.trim_matches(|c| c == ' ' || c == '.').to_string();
    if s.is_empty() {
        "Addon".into()
    } else {
        s
    }
}

/// Extracts the archive into `dest`, skipping absolute paths and `..` (zip-slip).
fn safe_extract(data: &[u8], dest: &Path) -> Result<(), String> {
    let mut zip = zip::ZipArchive::new(std::io::Cursor::new(data))
        .map_err(|e| format!("corrupt archive: {e}"))?;
    for i in 0..zip.len() {
        let mut f = zip.by_index(i).map_err(|e| e.to_string())?;
        if f.is_dir() {
            continue;
        }
        let Some(rel) = f.enclosed_name() else {
            continue;
        };
        if rel.components().any(|c| !matches!(c, Component::Normal(_))) {
            continue;
        }
        let target = dest.join(rel);
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let mut buf = Vec::new();
        f.read_to_end(&mut buf).map_err(|e| e.to_string())?;
        fs::write(&target, buf).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn find_addon_roots(dir: &Path, out: &mut Vec<PathBuf>) {
    if toc_path(dir).is_some() {
        out.push(dir.to_path_buf());
        return;
    }
    let Ok(rd) = fs::read_dir(dir) else { return };
    let mut subdirs: Vec<PathBuf> = rd
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_dir())
        .collect();
    subdirs.sort();
    for d in subdirs {
        find_addon_roots(&d, out);
    }
}

fn copy_dir(src: &Path, dst: &Path) -> std::io::Result<()> {
    fs::create_dir_all(dst)?;
    for e in fs::read_dir(src)? {
        let e = e?;
        let p = e.path();
        if p.is_dir() {
            copy_dir(&p, &dst.join(e.file_name()))?;
        } else {
            fs::copy(&p, dst.join(e.file_name()))?;
        }
    }
    Ok(())
}

fn remove_dir_force(p: &Path) -> std::io::Result<()> {
    // clear read-only flags (Windows) before deleting
    if let Ok(rd) = fs::read_dir(p) {
        for e in rd.flatten() {
            let ep = e.path();
            if ep.is_dir() {
                let _ = remove_dir_force(&ep);
            } else if let Ok(meta) = fs::metadata(&ep) {
                let mut perm = meta.permissions();
                #[allow(clippy::permissions_set_readonly_false)]
                perm.set_readonly(false);
                let _ = fs::set_permissions(&ep, perm);
            }
        }
    }
    fs::remove_dir_all(p)
}

/// Installs every addon (folder with a toc.xml) in the archive into `addons_dir`.
/// A Git archive's top folder ("<repo>-<sha>") and an archive without folders are
/// named `default_name`. Folders of the previous install that are gone are removed.
pub fn install_archive(
    data: &[u8],
    is_git: bool,
    default_name: &str,
    old_folders: &[String],
    addons_dir: &Path,
) -> Result<Vec<String>, String> {
    fs::create_dir_all(addons_dir).map_err(|e| format!("cannot create addon folder: {e}"))?;
    let tmp = tempfile::tempdir().map_err(|e| e.to_string())?;
    safe_extract(data, tmp.path())?;
    let mut roots = Vec::new();
    find_addon_roots(tmp.path(), &mut roots);
    if roots.is_empty() {
        return Err("no addon (toc.xml) found in the archive".into());
    }
    let top: Vec<_> = fs::read_dir(tmp.path())
        .map_err(|e| e.to_string())?
        .flatten()
        .collect();
    let mut installed = Vec::new();
    for r in roots {
        let rel = r.strip_prefix(tmp.path()).unwrap_or(&r);
        let name = if rel.as_os_str().is_empty()
            || (is_git && top.len() == 1 && rel.components().count() == 1)
        {
            default_name.to_string()
        } else {
            r.file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_else(|| default_name.into())
        };
        let name = sanitize(&name);
        let dest = addons_dir.join(&name);
        let stage = addons_dir.join(format!("{name}.tmp_install"));
        if stage.exists() {
            remove_dir_force(&stage).map_err(|e| e.to_string())?;
        }
        copy_dir(&r, &stage).map_err(|e| format!("copy failed: {e}"))?;
        if dest.exists() {
            remove_dir_force(&dest).map_err(|e| format!("cannot replace {name}: {e}"))?;
        }
        fs::rename(&stage, &dest).map_err(|e| format!("cannot place {name}: {e}"))?;
        installed.push(name);
    }
    for old in old_folders {
        if !installed.contains(old) && is_plain_name(old) {
            let p = addons_dir.join(old);
            if p.is_dir() {
                let _ = remove_dir_force(&p);
            }
        }
    }
    Ok(installed)
}

/// Installs the given folders from `addons/` of a collection archive
/// ("<repo>-<ref>/addons/<folder>/"), replacing older copies.
#[cfg_attr(not(test), allow(dead_code))]
pub fn install_collection(
    data: &[u8],
    folders: &[String],
    old_folders: &[String],
    addons_dir: &Path,
) -> Result<Vec<String>, String> {
    if folders.is_empty() {
        return Err("no folders listed for this addon".into());
    }
    let tmp = tempfile::tempdir().map_err(|e| e.to_string())?;
    safe_extract(data, tmp.path())?;
    let root = [tmp.path().join(COLLECTION_DIR)]
        .into_iter()
        .chain(
            fs::read_dir(tmp.path())
                .map_err(|e| e.to_string())?
                .flatten()
                .map(|e| e.path().join(COLLECTION_DIR)),
        )
        .find(|p| p.is_dir())
        .ok_or("archive has no addons/ folder")?;
    install_collection_dir(&root, folders, old_folders, addons_dir)
}

/// Installs the given folders from a local copy of a collection's `addons/` folder
/// (`root`), replacing older copies.
pub fn install_collection_dir(
    root: &Path,
    folders: &[String],
    old_folders: &[String],
    addons_dir: &Path,
) -> Result<Vec<String>, String> {
    if folders.is_empty() {
        return Err("no folders listed for this addon".into());
    }
    fs::create_dir_all(addons_dir).map_err(|e| format!("cannot create addon folder: {e}"))?;
    for f in folders {
        if !is_plain_name(f) || toc_path(&root.join(f)).is_none() {
            return Err(format!("{f} missing in the collection archive"));
        }
    }
    let mut installed = Vec::new();
    for f in folders {
        let dest = addons_dir.join(f);
        let stage = addons_dir.join(format!("{f}.tmp_install"));
        if stage.exists() {
            remove_dir_force(&stage).map_err(|e| e.to_string())?;
        }
        copy_dir(&root.join(f), &stage).map_err(|e| format!("copy failed: {e}"))?;
        if dest.exists() {
            remove_dir_force(&dest).map_err(|e| format!("cannot replace {f}: {e}"))?;
        }
        fs::rename(&stage, &dest).map_err(|e| format!("cannot place {f}: {e}"))?;
        installed.push(f.clone());
    }
    for old in old_folders {
        if !installed.contains(old) && is_plain_name(old) {
            let p = addons_dir.join(old);
            if p.is_dir() {
                let _ = remove_dir_force(&p);
            }
        }
    }
    Ok(installed)
}

/// A single folder name: no separators, no `..`.
pub fn is_plain_name(name: &str) -> bool {
    !name.is_empty()
        && name != "."
        && name != ".."
        && !name.contains('/')
        && !name.contains('\\')
        && Path::new(name).components().count() == 1
}

pub fn remove_folder(addons_dir: &Path, folder: &str) -> Result<(), String> {
    if !is_plain_name(folder) {
        return Err("invalid folder name".into());
    }
    let p = addons_dir.join(folder);
    if p.is_dir() {
        remove_dir_force(&p).map_err(|e| e.to_string())?;
    }
    Ok(())
}

pub fn entry_json(src: &Source, remote: &Remote, title: &str, folders: &[String]) -> Value {
    let mut v = json!({
        "kind": src.kind, "url": src.url, "title": title,
        "ref": remote.reference, "label": remote.label, "folders": folders,
    });
    if let Some(d) = &src.default_name {
        v["default_name"] = json!(d);
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn mkzip(files: &[(&str, &str)]) -> Vec<u8> {
        let mut buf = std::io::Cursor::new(Vec::new());
        {
            let mut z = zip::ZipWriter::new(&mut buf);
            let opt = zip::write::SimpleFileOptions::default();
            for (n, c) in files {
                z.start_file(*n, opt).unwrap();
                z.write_all(c.as_bytes()).unwrap();
            }
            z.finish().unwrap();
        }
        buf.into_inner()
    }

    const TOC: &str = r#"<?xml version="1.0"?><Addon Author="Seb" APIVersion="11" Name="BezLFG"/>"#;

    #[test]
    fn installs_git_cf_multi_flat() {
        let d = tempfile::tempdir().unwrap();
        let a = d.path();
        assert_eq!(
            install_archive(
                &mkzip(&[("BezLFG-abc/toc.xml", TOC), ("BezLFG-abc/a.lua", "x")]),
                true,
                "BezLFG",
                &[],
                a
            )
            .unwrap(),
            vec!["BezLFG"]
        );
        assert_eq!(
            install_archive(
                &mkzip(&[("Medicate/toc.xml", TOC)]),
                false,
                "Medicate",
                &[],
                a
            )
            .unwrap(),
            vec!["Medicate"]
        );
        assert_eq!(
            install_archive(
                &mkzip(&[
                    ("F-1/ForgeUI/toc.xml", TOC),
                    ("F-1/ForgeUI_Bars/toc.xml", TOC)
                ]),
                true,
                "ForgeUI",
                &[],
                a
            )
            .unwrap(),
            vec!["ForgeUI", "ForgeUI_Bars"]
        );
        assert_eq!(
            install_archive(&mkzip(&[("toc.xml", TOC)]), false, "Flat", &[], a).unwrap(),
            vec!["Flat"]
        );
        assert!(
            install_archive(&mkzip(&[("../evil/toc.xml", TOC)]), false, "Evil", &[], a).is_err()
        );
        assert!(!a.parent().unwrap().join("evil").exists());
        let names: Vec<String> = scan(a)
            .into_iter()
            .map(|i| format!("{}={}", i.folder, i.title))
            .collect();
        assert!(names.contains(&"BezLFG=BezLFG".to_string()));
        // update removes folders that are gone
        assert_eq!(
            install_archive(
                &mkzip(&[("F-2/ForgeUI/toc.xml", TOC)]),
                true,
                "ForgeUI",
                &["ForgeUI".into(), "ForgeUI_Bars".into()],
                a
            )
            .unwrap(),
            vec!["ForgeUI"]
        );
        assert!(!a.join("ForgeUI_Bars").exists());
    }

    #[test]
    fn collection() {
        let d = tempfile::tempdir().unwrap();
        let z = mkzip(&[
            ("WildstarAddons-abc/manifest.json", "{}"),
            ("WildstarAddons-abc/addons/ForgeUI/toc.xml", TOC),
            ("WildstarAddons-abc/addons/ForgeUI_Bars/toc.xml", TOC),
            ("WildstarAddons-abc/addons/Other/toc.xml", TOC),
        ]);
        let got = install_collection(
            &z,
            &["ForgeUI".into(), "ForgeUI_Bars".into()],
            &[],
            d.path(),
        )
        .unwrap();
        assert_eq!(got, vec!["ForgeUI", "ForgeUI_Bars"]);
        assert!(!d.path().join("Other").exists());
        assert!(install_collection(&z, &["Missing".into()], &[], d.path()).is_err());
        assert!(install_collection(&z, &["../x".into()], &[], d.path()).is_err());
        let (repo, _, _, name) =
            collection_parts("https://github.com/jrimmer/bezgelor#ForgeUI").unwrap();
        assert_eq!(
            (repo.as_str(), name.as_str()),
            ("https://github.com/jrimmer/bezgelor", "ForgeUI")
        );
        let tree = serde_json::json!({ "tree": [
            { "path": "ForgeUI", "type": "tree", "mode": "040000" },
            { "path": "ForgeUI/toc.xml", "type": "blob", "mode": "100644" },
            { "path": "ForgeUI/link", "type": "blob", "mode": "120000" },
            { "path": "manifest.json", "type": "blob", "mode": "100644" },
        ]});
        assert_eq!(tree_blobs(&tree), vec!["ForgeUI/toc.xml", "manifest.json"]);
    }

    #[test]
    fn urls() {
        assert!(is_git_url("https://github.com/voxan-dev/BezLFG"));
        assert!(!is_git_url("http://github.com/a/b"));
        assert!(!is_git_url("https://evil.com/a/b"));
        assert_eq!(
            cf_slug("https://www.curseforge.com/wildstar/ws-addons/medicate/files/1").as_deref(),
            Some("medicate")
        );
        assert_eq!(
            cf_download_urls(1, 2261188, "Medicate 1.7.zip")[0],
            "https://edge.forgecdn.net/files/2261/188/Medicate%201.7.zip"
        );
        assert_eq!(
            cf_download_urls(1, 2260012, "a.zip")[0],
            "https://edge.forgecdn.net/files/2260/12/a.zip"
        );
        assert!(!is_plain_name("../x"));
        assert!(is_plain_name("BezLFG"));
    }
}
