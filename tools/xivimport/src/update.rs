//! `--update`: the network and unpacking half of XIHQ's in-game updater (addon/xihq/lib/update.lua).
//! XIHQ runs this program hidden, as its own process, and follows the status file (--status), so a slow or
//! missing network never holds up the game. TLS is rustls with its own root certificates, so it works the
//! same on Windows and under Wine or Proton.
//!
//!   --update check <api url> <out file>
//!       GitHub's release list, as JSON, into <out file>. Done: "200".
//!   --update fetch <zip url> <sha256 url> <work folder> <add-on folder>
//!       The zip and its .sha256 into <work>\download, checked, unpacked (its xihq\ folder) into
//!       <work>\staging, with <work>\staging.txt listing what is there and <work>\current.txt what the add-on
//!       folder holds now. Done: the zip's SHA-256. Nothing in the add-on folder is changed: XIHQ swaps the
//!       files itself once this has exited.
//!
//! Failures say what kind in their first word, for XIHQ to put in its own words:
//!   net <why> | http <code> | rate <reset unix time> | hash <got> <want> | zip <why> | disk <why>

use std::fs;
use std::io::{self, Read, Write};
use std::path::{Component, Path, PathBuf};
use std::time::Duration;

use sha2::{Digest, Sha256};

/// Only these hosts are fetched from (GitHub's API, its release pages, and where release files are kept).
const HOSTS: &[&str] = &[
    "https://api.github.com/",
    "https://github.com/",
    "https://objects.githubusercontent.com/",
    "https://release-assets.githubusercontent.com/",
];
const MAX_JSON: u64 = 8 * 1024 * 1024;
const MAX_ZIP: u64 = 64 * 1024 * 1024;

/// Runs `--update ...` (args: what follows it). Returns the exit code.
pub fn run(args: &[String]) -> i32 {
    let r = match args.first().map(String::as_str) {
        Some("check") if args.len() == 3 => check(&args[1], Path::new(&args[2])),
        Some("fetch") if args.len() == 5 => fetch(&args[1], &args[2], Path::new(&args[3]), Path::new(&args[4])),
        _ => Err("usage: --update check <url> <out> | --update fetch <zip url> <sha url> <work> <addon>".into()),
    };
    match r {
        Ok(msg) => { crate::status("done", &msg); 0 }
        Err(msg) => { crate::status("failed", &msg); eprintln!("{msg}"); 1 }
    }
}

fn check(url: &str, out: &Path) -> Result<String, String> {
    crate::status("running", "checking");
    download(url, out, MAX_JSON, true)?;
    Ok("200".into())
}

fn fetch(zip_url: &str, sha_url: &str, work: &Path, addon: &Path) -> Result<String, String> {
    crate::status("running", "cleaning");
    clean(work)?;
    let dl = work.join("download");
    fs::create_dir_all(&dl).map_err(|e| format!("disk {e}"))?;
    let zip = dl.join("update.zip");
    let sha = dl.join("update.zip.sha256");
    crate::status("running", "downloading");
    download(sha_url, &sha, 4096, false)?;
    download(zip_url, &zip, MAX_ZIP, false)?;
    crate::status("running", "checking");
    let want = fs::read_to_string(&sha).ok().and_then(|t| parse_sha(&t))
        .ok_or_else(|| "hash - none".to_string())?;
    let got = sha256_file(&zip).map_err(|e| format!("disk {e}"))?;
    if got != want { return Err(format!("hash {got} {want}")); }
    crate::status("running", "unpacking");
    let staging = work.join("staging");
    let files = unpack(&zip, &staging)?;
    write_list(&work.join("staging.txt"), &files)?;
    let mut now = Vec::new();
    list(addon, addon, &mut now);
    now.sort();
    write_list(&work.join("current.txt"), &now)?;
    Ok(got)
}

/// Clears what an earlier run left: the download, the staging folder and old backups set aside (trash-*).
/// The live backup (work\backup) is kept.
fn clean(work: &Path) -> Result<(), String> {
    fs::create_dir_all(work).map_err(|e| format!("disk {e}"))?;
    for name in ["download", "staging"] {
        let p = work.join(name);
        if p.exists() { fs::remove_dir_all(&p).map_err(|e| format!("disk {}: {e}", p.display()))?; }
    }
    if let Ok(rd) = fs::read_dir(work) {
        for e in rd.flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            if n.starts_with("trash-") && e.path().is_dir() { let _ = fs::remove_dir_all(e.path()); }
        }
    }
    Ok(())
}

fn allowed(url: &str) -> bool {
    HOSTS.iter().any(|h| url.starts_with(h)) && !url.contains(['"', ' ', '\n', '\r'])
}

/// `--wiki <url> <out>`: one page of a wiki's MediaWiki API (XIHQ's /wiki reader, lib/wiki.lua), any https
/// address (wikis are the player's choice), as asked: no crawling, nothing kept but <out>, which XIHQ reads
/// and deletes. Done: "200".
pub fn wiki(args: &[String]) -> i32 {
    let r = match args {
        [url, out] if url.starts_with("https://") && !url.contains(['"', ' ', '\n', '\r']) => {
            crate::status("running", "fetching");
            get(url, Path::new(out), MAX_PAGE, 30, WIKI_AGENT, &[("Accept", "application/json")]).map(|_| "200".to_string())
        }
        [url, _] => Err(format!("net not an https address: {url}")),
        _ => Err("usage: --wiki <https url> <out file>".into()),
    };
    match r {
        Ok(msg) => { crate::status("done", &msg); 0 }
        Err(msg) => { crate::status("failed", &msg); eprintln!("{msg}"); 1 }
    }
}

const MAX_PAGE: u64 = 4 * 1024 * 1024;

/// `--get <url> <out>`: one of the pictures the docs link (the Help Guide's, modules/ui/helppics.lua), from
/// GitHub's attachment addresses only (they redirect to GitHub's own file store). A GIF is kept as a PNG of
/// its first frame: the game's Direct3D 8 reads PNG and JPEG, not GIF. XIHQ keeps <out> in its config
/// folder. Done: "200".
pub fn picture(args: &[String]) -> i32 {
    let r = match args {
        [url, out] if picture_allowed(url) => {
            crate::status("running", "fetching");
            get(url, Path::new(out), MAX_PICTURE, 120, "xihq-guide", &[])
                .and_then(|_| gif_to_png(Path::new(out)))
                .map(|_| "200".to_string())
        }
        [url, _] => Err(format!("net not a GitHub picture address: {url}")),
        _ => Err("usage: --get <picture url> <out file>".into()),
    };
    match r {
        Ok(msg) => { crate::status("done", &msg); 0 }
        Err(msg) => { crate::status("failed", &msg); eprintln!("{msg}"); 1 }
    }
}

const PICTURE_HOSTS: &[&str] = &[
    "https://github.com/user-attachments/assets/",
    "https://user-images.githubusercontent.com/",
    "https://raw.githubusercontent.com/NaturalGhast/xihq/",
];
const MAX_PICTURE: u64 = 16 * 1024 * 1024;

/// A GIF at path made a PNG of its first frame, in place (any other file left as it is).
fn gif_to_png(path: &Path) -> Result<(), String> {
    let data = fs::read(path).map_err(|e| format!("disk {e}"))?;
    if !data.starts_with(b"GIF8") { return Ok(()); }
    let mut opts = gif::DecodeOptions::new();
    opts.set_color_output(gif::ColorOutput::RGBA);
    let mut dec = opts.read_info(io::Cursor::new(&data)).map_err(|e| format!("picture {e}"))?;
    let (w, h) = (dec.width() as usize, dec.height() as usize);
    if w == 0 || h == 0 { return Err("picture empty".into()); }
    let frame = dec.read_next_frame().map_err(|e| format!("picture {e}"))?.ok_or("picture no frame")?;
    // the frame on the picture's own canvas (it may be smaller and placed within it)
    let mut canvas = vec![0u8; w * h * 4];
    let (fw, fh, fl, ft) = (frame.width as usize, frame.height as usize, frame.left as usize, frame.top as usize);
    for y in 0..fh {
        if ft + y >= h { break; }
        for x in 0..fw {
            if fl + x >= w { break; }
            let s = (y * fw + x) * 4;
            let d = ((ft + y) * w + fl + x) * 4;
            canvas[d..d + 4].copy_from_slice(&frame.buffer[s..s + 4]);
        }
    }
    let part = PathBuf::from(format!("{}.png.part", path.display()));
    let r = (|| -> Result<(), String> {
        let file = fs::File::create(&part).map_err(|e| format!("disk {e}"))?;
        let mut enc = png::Encoder::new(io::BufWriter::new(file), w as u32, h as u32);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut wr = enc.write_header().map_err(|e| format!("disk {e}"))?;
        wr.write_image_data(&canvas).map_err(|e| format!("disk {e}"))?;
        wr.finish().map_err(|e| format!("disk {e}"))
    })();
    if let Err(e) = r { let _ = fs::remove_file(&part); return Err(e); }
    let _ = fs::remove_file(path);
    fs::rename(&part, path).map_err(|e| format!("disk {e}"))
}

fn picture_allowed(url: &str) -> bool {
    PICTURE_HOSTS.iter().any(|h| url.starts_with(h)) && !url.contains(['"', ' ', '\n', '\r'])
}

/// Who is asking, as wikis ask bots to say (no player or PC details).
const WIKI_AGENT: &str = "XIHQ-wiki/1.0 (Final Fantasy XI add-on; https://github.com/NaturalGhast/xihq)";

/// GETs url into out (through out.part, so a broken download never looks finished).
fn download(url: &str, out: &Path, max: u64, api: bool) -> Result<(), String> {
    if !allowed(url) { return Err(format!("net not a GitHub address: {url}")); }
    let headers: &[(&str, &str)] = if api {
        &[("Accept", "application/vnd.github+json"), ("X-GitHub-Api-Version", "2022-11-28")]
    } else { &[] };
    get(url, out, max, if api { 45 } else { 240 }, "xihq-updater", headers)
}

fn get(url: &str, out: &Path, max: u64, secs: u64, agent_name: &str, headers: &[(&str, &str)]) -> Result<(), String> {
    // ureq is built without a crypto provider (Cargo.toml): ring's, once. (Deprecated only for having no
    // post-quantum key exchange; GitHub takes X25519.)
    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .timeout_connect(Some(Duration::from_secs(15)))
        .timeout_global(Some(Duration::from_secs(secs)))
        .http_status_as_error(false)
        .max_redirects(5)
        .user_agent(agent_name)
        .build()
        .into();
    let mut req = agent.get(url);
    for (k, v) in headers { req = req.header(*k, *v); }
    let mut resp = req.call().map_err(|e| format!("net {e}"))?;
    let code = resp.status().as_u16();
    if code != 200 {
        let h = resp.headers();
        let remaining = h.get("x-ratelimit-remaining").and_then(|v| v.to_str().ok()).unwrap_or("");
        let reset = h.get("x-ratelimit-reset").and_then(|v| v.to_str().ok()).unwrap_or("0");
        if (code == 403 || code == 429) && remaining == "0" { return Err(format!("rate {reset}")); }
        return Err(format!("http {code}"));
    }
    let part = PathBuf::from(format!("{}.part", out.display()));
    if let Some(d) = out.parent() { fs::create_dir_all(d).map_err(|e| format!("disk {e}"))?; }
    let r = (|| -> Result<(), String> {
        let mut f = fs::File::create(&part).map_err(|e| format!("disk {e}"))?;
        let mut body = resp.body_mut().with_config().limit(max).reader();
        io::copy(&mut body, &mut f).map_err(|e| format!("net {e}"))?;
        f.flush().map_err(|e| format!("disk {e}"))?;
        Ok(())
    })();
    if let Err(e) = r { let _ = fs::remove_file(&part); return Err(e); }
    let _ = fs::remove_file(out);
    fs::rename(&part, out).map_err(|e| format!("disk {e}"))
}

/// The hash in a .sha256 file: its first 64 hex digits (`<hash>  <name>`), lower case.
pub fn parse_sha(text: &str) -> Option<String> {
    let word = text.trim_start_matches('\u{feff}').split_whitespace().next()?;
    (word.len() == 64 && word.chars().all(|c| c.is_ascii_hexdigit())).then(|| word.to_ascii_lowercase())
}

pub fn sha256_file(path: &Path) -> io::Result<String> {
    let mut f = fs::File::open(path)?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 { break; }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Where a zip entry goes under the staging folder: only what is under xihq/, never outside it.
pub fn entry_target(name: &str) -> Option<PathBuf> {
    let name = name.replace('\\', "/");
    let rest = name.strip_prefix("xihq/")?;
    if rest.is_empty() || rest.ends_with('/') { return None; }
    let p = Path::new(rest);
    p.components().all(|c| matches!(c, Component::Normal(_))).then(|| p.to_path_buf())
}

/// Unpacks the zip's xihq/ folder into dir. Returns the files, relative, with forward slashes.
pub fn unpack(zip: &Path, dir: &Path) -> Result<Vec<String>, String> {
    let f = fs::File::open(zip).map_err(|e| format!("disk {e}"))?;
    let mut z = zip::ZipArchive::new(f).map_err(|e| format!("zip {e}"))?;
    fs::create_dir_all(dir).map_err(|e| format!("disk {e}"))?;
    let mut files = Vec::new();
    for i in 0..z.len() {
        let mut e = z.by_index(i).map_err(|e| format!("zip {e}"))?;
        if e.is_dir() { continue; }
        let Some(rel) = e.name().ok().and_then(|n| entry_target(&n)) else { continue };
        let to = dir.join(&rel);
        if let Some(d) = to.parent() { fs::create_dir_all(d).map_err(|e| format!("disk {e}"))?; }
        let mut out = fs::File::create(&to).map_err(|e| format!("disk {e}"))?;
        io::copy(&mut e, &mut out).map_err(|e| format!("zip {}: {e}", rel.display()))?;
        files.push(rel.to_string_lossy().replace('\\', "/"));
    }
    if files.is_empty() { return Err("zip no xihq folder in it".into()); }
    files.sort();
    Ok(files)
}

/// Every file under dir, relative to root, with forward slashes.
fn list(root: &Path, dir: &Path, out: &mut Vec<String>) {
    let Ok(rd) = fs::read_dir(dir) else { return };
    for e in rd.flatten() {
        let p = e.path();
        let Ok(t) = e.file_type() else { continue };
        if t.is_dir() { list(root, &p, out); }
        else if t.is_file() {
            if let Ok(rel) = p.strip_prefix(root) { out.push(rel.to_string_lossy().replace('\\', "/")); }
        }
    }
}

fn write_list(path: &Path, files: &[String]) -> Result<(), String> {
    let mut text = files.join("\n");
    text.push('\n');
    fs::write(path, text).map_err(|e| format!("disk {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sha_files() {
        let h = "ab".repeat(32);
        assert_eq!(parse_sha(&format!("{h}  xihq-0.9.1.zip\r\n")), Some(h.clone()));
        assert_eq!(parse_sha(&format!("\u{feff}{}", h.to_uppercase())), Some(h.clone()));
        assert_eq!(parse_sha("abc  x.zip"), None);
        assert_eq!(parse_sha(""), None);
        assert_eq!(parse_sha(&format!("{}zz", &h[..62])), None);
    }

    #[test]
    fn entries_stay_inside() {
        assert_eq!(entry_target("xihq/xihq.lua"), Some(PathBuf::from("xihq.lua")));
        assert_eq!(entry_target("xihq/lib/update.lua"), Some(PathBuf::from("lib/update.lua")));
        assert_eq!(entry_target("xihq/"), None);
        assert_eq!(entry_target("xihq/lib/"), None);
        assert_eq!(entry_target("other/xihq.lua"), None);
        assert_eq!(entry_target("xihq/../evil.lua"), None);
        assert_eq!(entry_target("xihq/lib/../../evil.lua"), None);
        assert_eq!(entry_target("xihq//abs.lua"), None);
        assert_eq!(entry_target("xihq/C:/evil.lua"), None);
    }

    #[test]
    fn wiki_needs_https_and_two_arguments() {
        let s = |v: &[&str]| v.iter().map(|x| x.to_string()).collect::<Vec<_>>();
        assert_eq!(wiki(&s(&["http://wiki.example/api.php", "out.json"])), 1);
        assert_eq!(wiki(&s(&["https://wiki.example/a b", "out.json"])), 1);
        assert_eq!(wiki(&s(&["https://wiki.example/api.php"])), 1);
        assert!(!Path::new("out.json").exists());
    }

    #[test]
    fn only_github() {
        assert!(allowed("https://api.github.com/repos/NaturalGhast/xihq/releases"));
        assert!(allowed("https://github.com/NaturalGhast/xihq/releases/download/v0.9.1/xihq-0.9.1.zip"));
        assert!(!allowed("http://github.com/x"));
        assert!(!allowed("https://evil.example/x"));
        assert!(!allowed("https://github.com/x\" --other"));
    }

    #[test]
    fn hash_and_unpack() {
        let dir = std::env::temp_dir().join(format!("xihq-update-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let zp = dir.join("t.zip");
        {
            let mut w = zip::ZipWriter::new(fs::File::create(&zp).unwrap());
            let o = zip::write::SimpleFileOptions::default();
            w.start_file("xihq/xihq.lua", o).unwrap();
            w.write_all(b"addon.version = '0.9.1';").unwrap();
            w.start_file("xihq/lib/a.lua", o).unwrap();
            w.write_all(b"return 1").unwrap();
            w.start_file("xihq/../../evil.lua", o).unwrap();
            w.write_all(b"no").unwrap();
            w.start_file("readme.txt", o).unwrap();
            w.write_all(b"no").unwrap();
            w.finish().unwrap();
        }
        let files = unpack(&zp, &dir.join("staging")).unwrap();
        assert_eq!(files, vec!["lib/a.lua".to_string(), "xihq.lua".to_string()]);
        assert_eq!(fs::read_to_string(dir.join("staging/lib/a.lua")).unwrap(), "return 1");
        assert!(!dir.join("evil.lua").exists());
        let mut l = Vec::new();
        list(&dir.join("staging"), &dir.join("staging"), &mut l);
        l.sort();
        assert_eq!(l, files);
        fs::write(dir.join("abc"), b"abc").unwrap();
        assert_eq!(sha256_file(&dir.join("abc")).unwrap(),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        let _ = fs::remove_dir_all(&dir);
    }
}
