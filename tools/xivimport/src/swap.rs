//! The import is built in a folder beside the real one (xiv.new) and swapped in only once complete: the old
//! import is renamed aside (xiv.old), the new one renamed in, then the old one deleted. A half-written import
//! is never where XIHQ reads, and any failure leaves the old one as it was.

use std::fs;
use std::path::{Path, PathBuf};
use std::thread::sleep;
use std::time::Duration;

/// Tries for a rename an antivirus or the game may hold a moment (a file just written, being scanned).
const TRIES: u32 = 10;
const PAUSE: Duration = Duration::from_millis(300);

fn beside(dir: &Path, ext: &str) -> PathBuf {
    let name = dir.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| "xiv".into());
    dir.with_file_name(format!("{name}.{ext}"))
}

/// Where the import is built: <out>.new, emptied first; a <out>.old left from an earlier run is deleted.
pub fn prepare(out: &Path) -> Result<PathBuf, String> {
    let work = beside(out, "new");
    let _ = fs::remove_dir_all(beside(out, "old"));
    if work.exists() {
        fs::remove_dir_all(&work).map_err(|e| format!("Can't clear {}: {e}", work.display()))?;
    }
    fs::create_dir_all(&work).map_err(|e| format!("Can't make {}: {e}", work.display()))?;
    Ok(work)
}

fn rename(from: &Path, to: &Path) -> std::io::Result<()> {
    let mut last = None;
    for i in 0..TRIES {
        match fs::rename(from, to) {
            Ok(()) => return Ok(()),
            Err(e) => last = Some(e),
        }
        if i + 1 < TRIES { sleep(PAUSE); }
    }
    Err(last.unwrap())
}

/// The finished import (work) put in place of out. On failure out is as it was and work is deleted.
pub fn commit(work: &Path, out: &Path) -> Result<(), String> {
    let old = beside(out, "old");
    let had = out.exists();
    if had {
        if let Err(e) = rename(out, &old) {
            let _ = fs::remove_dir_all(work);
            return Err(format!("The old import is in use ({e}); it was kept. Try again."));
        }
    }
    if let Err(e) = rename(work, out) {
        if had { let _ = rename(&old, out); }
        let _ = fs::remove_dir_all(work);
        return Err(format!("Can't put the new import in place ({e}); the old one was kept. Try again."));
    }
    let _ = fs::remove_dir_all(&old);   // (left for the next run to delete if something holds it)
    Ok(())
}

/// A failed import: its half-built folder deleted, the real one untouched.
pub fn abandon(work: &Path) {
    let _ = fs::remove_dir_all(work);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("xihq-swap-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn swaps_in_only_when_committed() {
        let root = tmp("ok");
        let out = root.join("xiv");
        fs::create_dir_all(&out).unwrap();
        fs::write(out.join("parts.lua"), "old").unwrap();
        fs::create_dir_all(root.join("xiv.old")).unwrap();   // left from an earlier run
        let work = prepare(&out).unwrap();
        assert_eq!(work, root.join("xiv.new"));
        assert!(!root.join("xiv.old").exists(), "an old leftover deleted");
        fs::write(work.join("parts.lua"), "new").unwrap();
        assert_eq!(fs::read_to_string(out.join("parts.lua")).unwrap(), "old", "untouched while building");
        commit(&work, &out).unwrap();
        assert_eq!(fs::read_to_string(out.join("parts.lua")).unwrap(), "new");
        assert!(!work.exists() && !root.join("xiv.old").exists(), "nothing left beside it");
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn a_first_import_and_a_failed_one() {
        let root = tmp("first");
        let out = root.join("xiv");
        let work = prepare(&out).unwrap();
        fs::write(work.join("a"), "1").unwrap();
        commit(&work, &out).unwrap();
        assert!(out.join("a").exists(), "no old one: put in place");
        // a failed run: the half-built folder goes, the import stays
        let work = prepare(&out).unwrap();
        fs::write(work.join("a"), "half").unwrap();
        abandon(&work);
        assert!(!work.exists());
        assert_eq!(fs::read_to_string(out.join("a")).unwrap(), "1");
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn a_stale_half_import_is_cleared() {
        let root = tmp("stale");
        let out = root.join("xiv");
        fs::create_dir_all(root.join("xiv.new")).unwrap();
        fs::write(root.join("xiv.new").join("junk"), "x").unwrap();
        let work = prepare(&out).unwrap();
        assert!(!work.join("junk").exists());
        let _ = fs::remove_dir_all(&root);
    }
}
