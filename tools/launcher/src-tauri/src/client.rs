//! Downloading the WildStar client (final build 16042) from the Internet Archive.
//!
//! archive.org keeps the official, unmodified client as one ZIP (item
//! `wildstar_client`, 17 GB, ZIP64, Deflate). Its server sends byte ranges, so
//! the launcher reads the ZIP's central directory from the end of the file and
//! then fetches only the entries a player needs: the 64-bit client, the game
//! data and the chosen language packs. Each entry is unpacked while it arrives
//! into `<name>.part`, checked by its CRC-32 and then renamed. A file already in
//! place with the right size and CRC is skipped, so a stopped download goes on
//! with the next missing file (and the same run repairs a damaged install).

use crate::net;
use std::fs::File;
use std::io::{BufWriter, Read, Write};
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

pub const ZIP_URL: &str = "https://archive.org/download/wildstar_client/WildStar-16042.zip";
pub const ZIP_SIZE: u64 = 17_045_305_451;
pub const ITEM_PAGE: &str = "https://archive.org/details/wildstar_client";
pub const LANGS: [&str; 3] = ["en", "de", "fr"];

static CANCEL: AtomicBool = AtomicBool::new(false);
static RUNNING: AtomicBool = AtomicBool::new(false);

pub fn cancel() {
    CANCEL.store(true, Ordering::SeqCst);
}

#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    pub name: String,
    pub method: u16,
    pub crc: u32,
    pub csize: u64,
    pub usize: u64,
    pub offset: u64,
}

fn le16(b: &[u8], i: usize) -> u16 {
    u16::from_le_bytes([b[i], b[i + 1]])
}
fn le32(b: &[u8], i: usize) -> u32 {
    u32::from_le_bytes(b[i..i + 4].try_into().unwrap())
}
fn le64(b: &[u8], i: usize) -> u64 {
    u64::from_le_bytes(b[i..i + 8].try_into().unwrap())
}

/// Offset and size of the central directory, from the last bytes of the ZIP
/// (`tail` ends at byte `total`). ZIP64: the 32-bit fields hold 0xFFFFFFFF and
/// the real values are in the ZIP64 end record the locator points to.
pub fn find_central_dir(tail: &[u8], total: u64) -> Result<(u64, u64), String> {
    let bad = || "not a ZIP file (end record missing)".to_string();
    if tail.len() < 22 {
        return Err(bad());
    }
    let eocd = (0..=tail.len() - 22).rev().find(|&i| le32(tail, i) == 0x0605_4b50).ok_or_else(bad)?;
    let mut size = le32(tail, eocd + 12) as u64;
    let mut off = le32(tail, eocd + 16) as u64;
    if eocd >= 20 && le32(tail, eocd - 20) == 0x0706_4b50 {
        let z64 = le64(tail, eocd - 20 + 8);
        let base = total - tail.len() as u64;
        if z64 < base || (z64 - base) as usize + 56 > tail.len() {
            return Err("ZIP64 end record outside the read part".into());
        }
        let i = (z64 - base) as usize;
        if le32(tail, i) != 0x0606_4b50 {
            return Err("ZIP64 end record damaged".into());
        }
        size = le64(tail, i + 40);
        off = le64(tail, i + 48);
    }
    if off.checked_add(size).map(|e| e > total).unwrap_or(true) {
        return Err("ZIP directory outside the file".into());
    }
    Ok((off, size))
}

/// The entries of a central directory, with ZIP64 sizes and offsets resolved.
pub fn parse_central_dir(cd: &[u8]) -> Result<Vec<Entry>, String> {
    let mut out = Vec::new();
    let mut p = 0;
    while p + 46 <= cd.len() && le32(cd, p) == 0x0201_4b50 {
        let (nl, el, cl) = (le16(cd, p + 28) as usize, le16(cd, p + 30) as usize, le16(cd, p + 32) as usize);
        let end = p + 46 + nl + el + cl;
        if end > cd.len() {
            return Err("ZIP directory cut off".into());
        }
        let mut e = Entry {
            name: String::from_utf8_lossy(&cd[p + 46..p + 46 + nl]).replace('\\', "/"),
            method: le16(cd, p + 10),
            crc: le32(cd, p + 16),
            csize: le32(cd, p + 20) as u64,
            usize: le32(cd, p + 24) as u64,
            offset: le32(cd, p + 42) as u64,
        };
        // ZIP64 extra field (id 1): the values that are 0xFFFFFFFF above follow in this order
        let (mut x, xend) = (p + 46 + nl, p + 46 + nl + el);
        while x + 4 <= xend {
            let (id, len) = (le16(cd, x), le16(cd, x + 2) as usize);
            let (mut q, qend) = (x + 4, (x + 4 + len).min(xend));
            if id == 1 {
                for v in [&mut e.usize, &mut e.csize, &mut e.offset] {
                    if *v == 0xFFFF_FFFF && q + 8 <= qend {
                        *v = le64(cd, q);
                        q += 8;
                    }
                }
            }
            x += 4 + len;
        }
        out.push(e);
        p = end;
    }
    if out.is_empty() {
        return Err("ZIP directory empty".into());
    }
    Ok(out)
}

/// What a Bezgelor player needs: the 64-bit client, the game data, the chosen
/// language packs, and the small Bootstrap folder and patcher of a retail install.
/// Left out: the 32-bit client and the old NCSOFT launcher.
pub fn wanted(e: &Entry, langs: &[String]) -> bool {
    let n = e.name.to_lowercase();
    if n.ends_with('/') {
        return false;
    }
    if let Some(f) = n.strip_prefix("patch/") {
        for l in LANGS {
            if f.starts_with(&format!("clientdata{l}.")) {
                return langs.iter().any(|x| x == l);
            }
        }
        return true;
    }
    n.starts_with("client64/") || n.starts_with("bootstrap/") || n == "wildstar.exe"
}

/// `dir` + the entry's name, refusing absolute paths and `..`.
pub fn target_path(dir: &Path, name: &str) -> Option<PathBuf> {
    let rel = Path::new(name);
    if name.contains(':') || !rel.components().all(|c| matches!(c, Component::Normal(_))) {
        return None;
    }
    Some(dir.join(rel))
}

/// Reads the ZIP's directory from archive.org. Returns the URL the file is
/// served from (archive.org redirects to one of its storage servers) and the entries.
pub async fn list() -> Result<(String, Vec<Entry>), String> {
    let tail_len = 65_536u64;
    let mut resp = net::range(ZIP_URL, &["archive.org".to_string()], ZIP_SIZE - tail_len, ZIP_SIZE - 1).await?;
    let url = resp.url().clone();
    let host = url.host_str().unwrap_or("").to_lowercase();
    if url.scheme() != "https" || !(host == "archive.org" || host.ends_with(".archive.org")) {
        return Err(format!("unexpected download server: {host}"));
    }
    let mut tail = Vec::with_capacity(tail_len as usize);
    while let Some(c) = net::chunk(&mut resp, 60).await? {
        tail.extend_from_slice(&c);
    }
    let (off, size) = find_central_dir(&tail, ZIP_SIZE)?;
    let base = ZIP_SIZE - tail.len() as u64;
    let cd = if off >= base {
        tail[(off - base) as usize..(off - base + size) as usize].to_vec()
    } else {
        read_range(url.as_str(), &host, off, size).await?
    };
    Ok((url.to_string(), parse_central_dir(&cd)?))
}

async fn read_range(url: &str, host: &str, start: u64, len: u64) -> Result<Vec<u8>, String> {
    let mut resp = net::range(url, &[host.to_string()], start, start + len - 1).await?;
    let mut out = Vec::with_capacity(len as usize);
    while let Some(c) = net::chunk(&mut resp, 60).await? {
        out.extend_from_slice(&c);
    }
    if out.len() as u64 != len {
        return Err("download cut off".into());
    }
    Ok(out)
}

/// The unpacked data's CRC-32 and length, counted on the way to the file.
struct CrcWriter {
    inner: BufWriter<File>,
    crc: crc32fast::Hasher,
    n: u64,
}

impl Write for CrcWriter {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        let n = self.inner.write(buf)?;
        self.crc.update(&buf[..n]);
        self.n += n as u64;
        Ok(n)
    }
    fn flush(&mut self) -> std::io::Result<()> {
        self.inner.flush()
    }
}

enum Sink {
    Stored(CrcWriter),
    Deflate(flate2::write::DeflateDecoder<CrcWriter>),
}

impl Sink {
    fn write_all(&mut self, b: &[u8]) -> std::io::Result<()> {
        match self {
            Sink::Stored(w) => w.write_all(b),
            Sink::Deflate(w) => w.write_all(b),
        }
    }
    fn finish(self) -> std::io::Result<CrcWriter> {
        let mut w = match self {
            Sink::Stored(w) => w,
            Sink::Deflate(d) => d.finish()?,
        };
        w.flush()?;
        Ok(w)
    }
}

/// True when `path` already holds the entry (size and CRC-32 match).
pub fn already_there(path: &Path, e: &Entry) -> bool {
    if std::fs::metadata(path).map(|m| m.len() != e.usize).unwrap_or(true) {
        return false;
    }
    let Ok(mut f) = File::open(path) else { return false };
    let mut h = crc32fast::Hasher::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        match f.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => h.update(&buf[..n]),
            Err(_) => return false,
        }
        if CANCEL.load(Ordering::SeqCst) {
            return false;
        }
    }
    h.finalize() == e.crc
}

/// Fetches one entry into `dest`. `progress` gets the compressed bytes as they arrive.
/// A dropped connection is retried from where it stopped (the unpacker keeps its state).
async fn fetch_entry(url: &str, host: &str, e: &Entry, dest: &Path, progress: &mut (dyn FnMut(u64) + Send)) -> Result<(), String> {
    if e.method != 0 && e.method != 8 {
        return Err(format!("{}: unsupported compression {}", e.name, e.method));
    }
    let lh = read_range(url, host, e.offset, 30).await?;
    if le32(&lh, 0) != 0x0403_4b50 {
        return Err(format!("{}: local header damaged", e.name));
    }
    let start = e.offset + 30 + le16(&lh, 26) as u64 + le16(&lh, 28) as u64;
    let end = start + e.csize;
    if let Some(d) = dest.parent() {
        std::fs::create_dir_all(d).map_err(|err| format!("{}: {err}", d.display()))?;
    }
    let part = PathBuf::from(format!("{}.part", dest.display()));
    let file = File::create(&part).map_err(|err| format!("{}: {err}", part.display()))?;
    let w = CrcWriter { inner: BufWriter::with_capacity(1 << 20, file), crc: crc32fast::Hasher::new(), n: 0 };
    let mut sink = if e.method == 8 { Sink::Deflate(flate2::write::DeflateDecoder::new(w)) } else { Sink::Stored(w) };
    let (mut pos, mut tries) = (start, 0u32);
    let io_err = |err: std::io::Error| format!("{}: {err}", e.name);
    while pos < end {
        if CANCEL.load(Ordering::SeqCst) {
            drop(sink);
            let _ = std::fs::remove_file(&part);
            return Err("cancelled".into());
        }
        let got = async {
            let mut resp = net::range(url, &[host.to_string()], pos, end - 1).await?;
            while let Some(c) = net::chunk(&mut resp, 60).await? {
                let c = &c[..c.len().min((end - pos) as usize)];
                sink.write_all(c).map_err(io_err)?;
                pos += c.len() as u64;
                progress(c.len() as u64);
                tries = 0;
                if CANCEL.load(Ordering::SeqCst) || pos >= end {
                    break;
                }
            }
            Ok::<(), String>(())
        }
        .await;
        match got {
            Ok(()) => {}
            // a disk error (full, no rights) does not get better by retrying
            Err(err) if err.starts_with(&format!("{}:", e.name)) => {
                drop(sink);
                let _ = std::fs::remove_file(&part);
                return Err(err);
            }
            Err(err) => {
                tries += 1;
                if tries > 8 {
                    drop(sink);
                    let _ = std::fs::remove_file(&part);
                    return Err(err);
                }
                tokio::time::sleep(Duration::from_secs((2u64 << tries).min(30))).await;
            }
        }
    }
    let w = sink.finish().map_err(io_err)?;
    let (crc, n) = (w.crc.clone().finalize(), w.n);
    drop(w);
    if crc != e.crc || n != e.usize {
        let _ = std::fs::remove_file(&part);
        return Err(format!("{}: checksum wrong after download", e.name));
    }
    std::fs::rename(&part, dest).map_err(|err| format!("{}: {err}", dest.display()))
}

/// Sizes for the dialog: bytes to download and bytes on disk for these languages.
pub fn sizes(entries: &[Entry], langs: &[String]) -> (u64, u64) {
    entries.iter().filter(|e| wanted(e, langs)).fold((0, 0), |(c, u), e| (c + e.csize, u + e.usize))
}

#[derive(Clone, serde::Serialize)]
pub struct Progress {
    pub phase: &'static str, // "check" | "download"
    pub file: String,
    pub done: u64,
    pub total: u64,
}

/// Installs the client into `dir`. `report` is called a few times a second.
pub async fn install(dir: &Path, langs: &[String], report: &(dyn Fn(Progress) + Send + Sync)) -> Result<(), String> {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return Err("a client download is already running".into());
    }
    CANCEL.store(false, Ordering::SeqCst);
    let r = install_inner(dir, langs, report).await;
    RUNNING.store(false, Ordering::SeqCst);
    r
}

async fn install_inner(dir: &Path, langs: &[String], report: &(dyn Fn(Progress) + Send + Sync)) -> Result<(), String> {
    if langs.is_empty() {
        return Err("choose at least one language".into());
    }
    let (url, entries) = list().await?;
    let host = url::Url::parse(&url).ok().and_then(|u| u.host_str().map(String::from)).unwrap_or_default();
    let todo: Vec<&Entry> = entries.iter().filter(|e| wanted(e, langs)).collect();
    if !todo.iter().any(|e| e.name.eq_ignore_ascii_case("Client64/WildStar64.exe")) {
        return Err("WildStar64.exe is not in the archive".into());
    }
    let total: u64 = todo.iter().map(|e| e.csize).sum();
    let mut done = 0u64;
    let mut last = Instant::now() - Duration::from_secs(1);
    for e in todo {
        let dest = target_path(dir, &e.name).ok_or_else(|| format!("unsafe path in the archive: {}", e.name))?;
        report(Progress { phase: "check", file: e.name.clone(), done, total });
        let check = {
            let (dest, e) = (dest.clone(), e.clone());
            tauri::async_runtime::spawn_blocking(move || already_there(&dest, &e)).await.unwrap_or(false)
        };
        if CANCEL.load(Ordering::SeqCst) {
            return Err("cancelled".into());
        }
        if !check {
            let name = e.name.clone();
            let mut tick = |n: u64| {
                done += n;
                if last.elapsed() >= Duration::from_millis(250) {
                    last = Instant::now();
                    report(Progress { phase: "download", file: name.clone(), done, total });
                }
            };
            fetch_entry(&url, &host, e, &dest, &mut tick).await?;
        } else {
            done += e.csize;
        }
    }
    report(Progress { phase: "download", file: String::new(), done: total, total });
    Ok(())
}

/// Where a new client goes by default.
pub fn default_dir() -> PathBuf {
    if cfg!(windows) {
        PathBuf::from(r"C:\Games\WildStar")
    } else if cfg!(target_os = "linux") {
        // where Bezgelor's Linux setup (bezgelor-launcher) looks for the client
        crate::game::bezgelor_linux_conf().1
    } else {
        std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default().join("Games/WildStar")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn zip_bytes() -> Vec<u8> {
        let mut buf = std::io::Cursor::new(Vec::new());
        {
            let mut z = zip::ZipWriter::new(&mut buf);
            let deflate = zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
            let big = deflate.large_file(true);
            z.add_directory("Patch/", deflate).unwrap();
            z.start_file("Patch/ClientData.archive", big).unwrap();
            z.write_all(&vec![7u8; 100_000]).unwrap();
            z.start_file("Patch/ClientDataDE.archive", deflate).unwrap();
            z.write_all(b"de").unwrap();
            z.start_file("Client64/WildStar64.exe", deflate).unwrap();
            z.write_all(b"exe").unwrap();
            z.start_file("Client/WildStar32.exe", deflate).unwrap();
            z.write_all(b"x").unwrap();
            z.finish().unwrap();
        }
        buf.into_inner()
    }

    #[test]
    fn reads_directory_and_unpacks_entries() {
        let data = zip_bytes();
        let total = data.len() as u64;
        let tail = &data[data.len().saturating_sub(65_536)..];
        let (off, size) = find_central_dir(tail, total).unwrap();
        let entries = parse_central_dir(&data[off as usize..(off + size) as usize]).unwrap();
        assert_eq!(entries.len(), 5);
        let big = entries.iter().find(|e| e.name == "Patch/ClientData.archive").unwrap();
        assert_eq!(big.usize, 100_000);
        assert!(big.csize < 100_000);
        // unpack it the way fetch_entry does: data after the local header, through the decoder
        let o = big.offset as usize;
        let start = o + 30 + le16(&data, o + 26) as usize + le16(&data, o + 28) as usize;
        let t = tempfile::tempdir().unwrap();
        let f = File::create(t.path().join("x")).unwrap();
        let w = CrcWriter { inner: BufWriter::new(f), crc: crc32fast::Hasher::new(), n: 0 };
        let mut sink = Sink::Deflate(flate2::write::DeflateDecoder::new(w));
        for piece in data[start..start + big.csize as usize].chunks(333) {
            sink.write_all(piece).unwrap();
        }
        let w = sink.finish().unwrap();
        assert_eq!((w.crc.clone().finalize(), w.n), (big.crc, 100_000));
        drop(w);
        assert!(already_there(&t.path().join("x"), big));
    }

    #[test]
    fn picks_client64_data_and_chosen_languages() {
        let data = zip_bytes();
        let (off, size) = find_central_dir(&data, data.len() as u64).unwrap();
        let entries = parse_central_dir(&data[off as usize..(off + size) as usize]).unwrap();
        let names = |langs: &[&str]| -> Vec<String> {
            let l: Vec<String> = langs.iter().map(|s| s.to_string()).collect();
            entries.iter().filter(|e| wanted(e, &l)).map(|e| e.name.clone()).collect()
        };
        assert_eq!(names(&["en"]), vec!["Patch/ClientData.archive", "Client64/WildStar64.exe"]);
        assert_eq!(names(&["en", "de"]), vec!["Patch/ClientData.archive", "Patch/ClientDataDE.archive", "Client64/WildStar64.exe"]);
    }

    #[test]
    fn refuses_unsafe_names() {
        let d = Path::new("/games/ws");
        assert_eq!(target_path(d, "Patch/a.index"), Some(d.join("Patch/a.index")));
        assert!(target_path(d, "../evil").is_none());
        assert!(target_path(d, "/etc/x").is_none());
        assert!(target_path(d, "C:/x").is_none());
    }
}
