//! Where FFXIV is installed: the launchers' and Windows' own records first, then the folders it is
//! usually in. Under Wine or Proton (Linux, Steam Deck) the Linux side is drive Z:, so the places Linux
//! players keep it are looked at there too (Steam, XIVLauncher.Core, Lutris and Wine prefixes, Flatpak).
//!
//! A place counts only when FFXIV's files are in it: `<folder>\game\sqpack`. The result is that game
//! folder (what the importer reads).

use std::path::{Path, PathBuf};

/// The install folders FFXIV is put in, under a Steam library's steamapps\common.
const STEAM_NAMES: &[&str] = &["FINAL FANTASY XIV Online", "FINAL FANTASY XIV - A Realm Reborn"];
/// ... and under a Windows drive or a Wine prefix's drive_c.
const DRIVE_PLACES: &[&str] = &[
    r"Program Files (x86)\SquareEnix\FINAL FANTASY XIV - A Realm Reborn",
    r"Program Files\SquareEnix\FINAL FANTASY XIV - A Realm Reborn",
    r"SquareEnix\FINAL FANTASY XIV - A Realm Reborn",
    r"Games\SquareEnix\FINAL FANTASY XIV - A Realm Reborn",
    r"FINAL FANTASY XIV - A Realm Reborn",
    r"Program Files (x86)\Steam\steamapps\common\FINAL FANTASY XIV Online",
    r"Program Files\Steam\steamapps\common\FINAL FANTASY XIV Online",
    r"SteamLibrary\steamapps\common\FINAL FANTASY XIV Online",
    r"Steam\steamapps\common\FINAL FANTASY XIV Online",
];

/// A folder FFXIV is installed in (the one with `game\sqpack`) -> its game folder.
pub fn install_game(dir: &Path) -> Option<PathBuf> {
    let game = dir.join("game");
    game.join("sqpack").is_dir().then_some(game)
}

/// A folder someone typed: FFXIV's install folder or its game folder, a Windows path or (under Wine) a
/// Linux one. -> its game folder.
pub fn given(dir: &str) -> Option<PathBuf> {
    let dir = dir.trim().trim_matches('"').trim_end_matches(['\\', '/']);
    if dir.is_empty() { return None; }
    let p = to_path(dir);
    if let Some(g) = install_game(&p) { return Some(g); }
    p.join("sqpack").is_dir().then_some(p)
}

/// A path from a config file: a Linux one (/home/...) is on drive Z: under Wine.
pub fn to_path(s: &str) -> PathBuf {
    if s.starts_with('/') && cfg!(windows) {
        PathBuf::from(format!("Z:{}", s.replace('/', "\\")))
    } else {
        PathBuf::from(s)
    }
}

/// The quoted values after each `"key"` in a Valve .vdf or a JSON file, with `\\` made `\`.
pub fn quoted_after(text: &str, key: &str) -> Vec<String> {
    let needle = format!("\"{key}\"");
    let mut out = Vec::new();
    let mut rest = text;
    while let Some(at) = rest.find(&needle) {
        rest = &rest[at + needle.len()..];
        let after = rest.trim_start_matches(|c: char| c.is_whitespace() || c == ':');
        if let Some(body) = after.strip_prefix('"') {
            let mut val = String::new();
            let mut chars = body.chars();
            while let Some(c) = chars.next() {
                match c {
                    '\\' => { if let Some(n) = chars.next() { val.push(n); } }
                    '"' => break,
                    _ => val.push(c),
                }
            }
            if !val.is_empty() { out.push(val); }
        }
    }
    out
}

/// A Steam folder's libraries (itself and those in steamapps\libraryfolders.vdf) -> FFXIV's places in them.
fn steam_places(steam: &Path, tries: &mut Vec<PathBuf>) {
    let mut libs = vec![steam.to_path_buf()];
    for vdf in ["steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"] {
        if let Ok(t) = std::fs::read_to_string(steam.join(vdf)) {
            libs.extend(quoted_after(&t, "path").iter().map(|p| to_path(p)));
        }
    }
    for lib in libs {
        for name in STEAM_NAMES { tries.push(lib.join("steamapps").join("common").join(name)); }
    }
}

/// The Linux home folders, as Wine sees them (Z:\home\<user>): $HOME, else every folder in /home.
fn linux_homes() -> Vec<PathBuf> {
    let mut homes = Vec::new();
    if let Ok(h) = std::env::var("HOME") {
        if h.starts_with('/') { homes.push(to_path(&h)); }
    }
    if homes.is_empty() {
        for root in ["/home", "/var/home"] {
            if let Ok(rd) = std::fs::read_dir(to_path(root)) {
                homes.extend(rd.flatten().map(|e| e.path()).filter(|p| p.is_dir()));
            }
        }
    }
    homes
}

/// Where Linux players have FFXIV: Steam (native, Flatpak, Snap), XIVLauncher.Core, Lutris and Wine prefixes.
fn linux_places(tries: &mut Vec<PathBuf>) {
    let mut prefixes: Vec<PathBuf> = Vec::new();
    if let Ok(p) = std::env::var("WINEPREFIX") { prefixes.push(to_path(&p)); }
    for home in linux_homes() { home_places(&home, tries, &mut prefixes); }
    prefix_places(&prefixes, tries);
}

/// FFXIV's places in one Linux home folder; the Wine prefixes found there go to prefixes.
fn home_places(home: &Path, tries: &mut Vec<PathBuf>, prefixes: &mut Vec<PathBuf>) {
    {
        // XIVLauncher.Core: its setting, then its default folder
        if let Ok(ini) = std::fs::read_to_string(home.join(".xlcore").join("launcher.ini")) {
            for line in ini.lines() {
                if let Some(v) = line.trim().strip_prefix("GamePath=") { tries.push(to_path(v.trim())); }
            }
        }
        tries.push(home.join(".xlcore").join("ffxiv"));
        for steam in [".steam/steam", ".steam/root", ".local/share/Steam", ".steam/debian-installation",
            ".var/app/com.valvesoftware.Steam/.local/share/Steam", ".var/app/com.valvesoftware.Steam/data/Steam",
            "snap/steam/common/.local/share/Steam"] {
            let s = home.join(steam.replace('/', "\\"));
            if s.is_dir() { steam_places(&s, tries); }
        }
        // Wine prefixes: the default one, and Lutris' (~/Games/<game>, ~/.local/share/lutris/prefixes)
        prefixes.push(home.join(".wine"));
        for dir in ["Games", ".local\\share\\lutris\\prefixes", ".local\\share\\wineprefixes"] {
            if let Ok(rd) = std::fs::read_dir(home.join(dir)) {
                prefixes.extend(rd.flatten().map(|e| e.path()).filter(|p| p.is_dir()));
            }
        }
    }
}

/// FFXIV's usual folders inside Wine prefixes (their drive_c).
fn prefix_places(prefixes: &[PathBuf], tries: &mut Vec<PathBuf>) {
    for pfx in prefixes {
        let c = pfx.join("drive_c");
        if !c.is_dir() { continue; }
        for place in DRIVE_PLACES { tries.push(c.join(place)); }
    }
}

/// Every place to look, best first.
pub fn candidates() -> Vec<PathBuf> {
    let mut tries = Vec::new();
    // XIVLauncher keeps the folder it plays from
    if let Ok(appdata) = std::env::var("APPDATA") {
        if let Ok(t) = std::fs::read_to_string(Path::new(&appdata).join("XIVLauncher").join("launcherConfigV3.json")) {
            tries.extend(quoted_after(&t, "GamePath").iter().map(|p| to_path(p)));
        }
    }
    // Windows' list of installed programs: the Square Enix installer, and Steam's (app 39210)
    for p in win::uninstall_locations() { tries.push(PathBuf::from(p)); }
    // Steam's own folder and its libraries
    for s in win::steam_folders() { steam_places(&to_path(&s), &mut tries); }
    if win::under_wine() { linux_places(&mut tries); }
    // the usual folders on every fixed drive
    for d in win::fixed_drives() {
        for place in DRIVE_PLACES { tries.push(PathBuf::from(format!("{d}{place}"))); }
    }
    tries
}

/// FFXIV's game folder, if it is anywhere it is looked for.
pub fn find() -> Option<PathBuf> {
    candidates().iter().find_map(|c| install_game(c))
}

#[cfg(windows)]
mod win {
    use std::ffi::c_void;
    use std::ptr::null_mut;

    type Hkey = *mut c_void;
    const HKLM: isize = 0x80000002u32 as i32 as isize;
    const HKCU: isize = 0x80000001u32 as i32 as isize;
    const KEY_READ: u32 = 0x20019;
    const WOW64_64: u32 = 0x0100;
    const WOW64_32: u32 = 0x0200;

    #[link(name = "advapi32")]
    unsafe extern "system" {
        fn RegOpenKeyExW(key: Hkey, sub: *const u16, opts: u32, sam: u32, out: *mut Hkey) -> i32;
        fn RegEnumKeyExW(key: Hkey, i: u32, name: *mut u16, len: *mut u32, res: *mut u32, class: *mut u16,
            class_len: *mut u32, time: *mut c_void) -> i32;
        fn RegQueryValueExW(key: Hkey, name: *const u16, res: *mut u32, ty: *mut u32, data: *mut u8, len: *mut u32) -> i32;
        fn RegCloseKey(key: Hkey) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetLogicalDrives() -> u32;
        fn GetDriveTypeW(root: *const u16) -> u32;
        fn GetModuleHandleA(name: *const u8) -> *mut c_void;
        fn GetProcAddress(module: *mut c_void, name: *const u8) -> *mut c_void;
    }

    fn wide(s: &str) -> Vec<u16> { s.encode_utf16().chain(Some(0)).collect() }

    struct Key(Hkey);
    impl Drop for Key {
        fn drop(&mut self) { unsafe { RegCloseKey(self.0); } }
    }

    fn open(root: isize, path: &str, view: u32) -> Option<Key> {
        let mut k: Hkey = null_mut();
        let r = unsafe { RegOpenKeyExW(root as Hkey, wide(path).as_ptr(), 0, KEY_READ | view, &mut k) };
        (r == 0).then(|| Key(k))
    }

    impl Key {
        fn string(&self, name: &str) -> Option<String> {
            let n = wide(name);
            let (mut ty, mut len) = (0u32, 0u32);
            if unsafe { RegQueryValueExW(self.0, n.as_ptr(), null_mut(), &mut ty, null_mut(), &mut len) } != 0 { return None; }
            if ty != 1 && ty != 2 { return None; }   // REG_SZ, REG_EXPAND_SZ
            let mut buf = vec![0u16; len as usize / 2 + 2];
            let mut blen = (buf.len() * 2) as u32;
            if unsafe { RegQueryValueExW(self.0, n.as_ptr(), null_mut(), &mut ty, buf.as_mut_ptr() as *mut u8, &mut blen) } != 0 {
                return None;
            }
            let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
            let s = String::from_utf16_lossy(&buf[..end]);
            (!s.trim().is_empty()).then_some(s)
        }

        fn subkeys(&self) -> Vec<String> {
            let mut out = Vec::new();
            for i in 0..10000 {
                let mut buf = [0u16; 256];
                let mut len = buf.len() as u32;
                let r = unsafe { RegEnumKeyExW(self.0, i, buf.as_mut_ptr(), &mut len, null_mut(), null_mut(), null_mut(), null_mut()) };
                if r != 0 { break; }
                out.push(String::from_utf16_lossy(&buf[..len as usize]));
            }
            out
        }
    }

    const UNINSTALL: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall";

    /// InstallLocation of FFXIV's entries in Windows' installed programs (64- and 32-bit views, and the user's).
    pub fn uninstall_locations() -> Vec<String> {
        let mut out = Vec::new();
        for (root, view) in [(HKLM, WOW64_64), (HKLM, WOW64_32), (HKCU, 0)] {
            let Some(list) = open(root, UNINSTALL, view) else { continue };
            // Steam's entry for FFXIV first
            if let Some(k) = open(root, &format!(r"{UNINSTALL}\Steam App 39210"), view) {
                if let Some(p) = k.string("InstallLocation") { out.push(p); }
            }
            for name in list.subkeys() {
                let Some(k) = open(root, &format!(r"{UNINSTALL}\{name}"), view) else { continue };
                let shown = k.string("DisplayName").unwrap_or_default().to_uppercase();
                if shown.contains("FINAL FANTASY XIV") {
                    if let Some(p) = k.string("InstallLocation") { out.push(p); }
                }
            }
        }
        out
    }

    /// Steam's own folder: the user's setting (SteamPath), then where it was installed.
    pub fn steam_folders() -> Vec<String> {
        let mut out = Vec::new();
        if let Some(p) = open(HKCU, r"Software\Valve\Steam", 0).and_then(|k| k.string("SteamPath")) { out.push(p); }
        for view in [WOW64_32, WOW64_64] {
            if let Some(p) = open(HKLM, r"SOFTWARE\Valve\Steam", view).and_then(|k| k.string("InstallPath")) { out.push(p); }
        }
        out
    }

    /// The fixed (not removable, not network) drives: "C:\", "D:\", ...
    pub fn fixed_drives() -> Vec<String> {
        let mask = unsafe { GetLogicalDrives() };
        (0..26u32).filter(|i| mask & (1 << i) != 0).map(|i| format!("{}:\\", (b'A' + i as u8) as char))
            .filter(|d| unsafe { GetDriveTypeW(wide(d).as_ptr()) } == 3)   // DRIVE_FIXED
            .collect()
    }

    /// Running under Wine or Proton (ntdll has wine_get_version).
    pub fn under_wine() -> bool {
        unsafe {
            let ntdll = GetModuleHandleA(c"ntdll.dll".as_ptr() as *const u8);
            !ntdll.is_null() && !GetProcAddress(ntdll, c"wine_get_version".as_ptr() as *const u8).is_null()
        }
    }
}

#[cfg(not(windows))]
mod win {
    pub fn uninstall_locations() -> Vec<String> { Vec::new() }
    pub fn steam_folders() -> Vec<String> { Vec::new() }
    pub fn fixed_drives() -> Vec<String> { Vec::new() }
    pub fn under_wine() -> bool { false }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vdf_and_json_values() {
        let vdf = "\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"C:\\\\Program Files (x86)\\\\Steam\"\n\t}\n\t\"1\" { \"path\" \"/home/deck/.local/share/Steam\" }\n}";
        assert_eq!(quoted_after(vdf, "path"), vec![r"C:\Program Files (x86)\Steam", "/home/deck/.local/share/Steam"]);
        let json = "{ \"GamePath\": \"D:\\\\Games\\\\FFXIV\", \"Other\": 1 }";
        assert_eq!(quoted_after(json, "GamePath"), vec![r"D:\Games\FFXIV"]);
    }

    #[test]
    fn linux_paths_are_on_z() {
        assert_eq!(to_path("/home/deck/.xlcore/ffxiv"), PathBuf::from(r"Z:\home\deck\.xlcore\ffxiv"));
        assert_eq!(to_path(r"C:\Games"), PathBuf::from(r"C:\Games"));
    }

    #[test]
    fn linux_homes_steam_xlcore_lutris() {
        let home = std::env::temp_dir().join(format!("xifui-home-{}", std::process::id()));
        let lib = home.join("SteamLib2");
        let mk = |p: PathBuf| std::fs::create_dir_all(p.join("game").join("sqpack")).unwrap();
        // a second Steam library, listed in the Flatpak Steam's libraryfolders.vdf
        let flat = home.join(".var\\app\\com.valvesoftware.Steam\\.local\\share\\Steam\\steamapps");
        std::fs::create_dir_all(&flat).unwrap();
        std::fs::write(flat.join("libraryfolders.vdf"),
            format!("\"libraryfolders\" {{ \"1\" {{ \"path\" \"{}\" }} }}", lib.to_string_lossy().replace('\\', "\\\\"))).unwrap();
        mk(lib.join("steamapps\\common\\FINAL FANTASY XIV Online"));
        let tries_of = |home: &Path| {
            let (mut t, mut pf) = (Vec::new(), Vec::new());
            home_places(home, &mut t, &mut pf);
            prefix_places(&pf, &mut t);
            t.iter().filter_map(|c| install_game(c)).collect::<Vec<_>>()
        };
        assert_eq!(tries_of(&home), vec![lib.join("steamapps\\common\\FINAL FANTASY XIV Online\\game")], "Flatpak Steam's library");
        // XIVLauncher.Core's default folder comes first
        mk(home.join(".xlcore\\ffxiv"));
        assert_eq!(tries_of(&home)[0], home.join(".xlcore\\ffxiv\\game"), "XIVLauncher.Core");
        // a Lutris prefix (~/Games/<game>/drive_c/...)
        let lutris = home.join("Games\\final-fantasy-xiv-online\\drive_c\\Program Files (x86)\\SquareEnix\\FINAL FANTASY XIV - A Realm Reborn");
        mk(lutris.clone());
        assert_eq!(tries_of(&home).contains(&lutris.join("game")), true, "Lutris");
        let _ = std::fs::remove_dir_all(&home);
    }

    #[test]
    fn only_folders_with_game_sqpack() {
        let root = std::env::temp_dir().join(format!("xifui-detect-{}", std::process::id()));
        let inst = root.join("FFXIV");
        std::fs::create_dir_all(inst.join("game").join("sqpack")).unwrap();
        std::fs::create_dir_all(root.join("Empty")).unwrap();
        assert_eq!(install_game(&inst), Some(inst.join("game")));
        assert_eq!(install_game(&root.join("Empty")), None);
        assert_eq!(install_game(&inst.join("game")), None, "detection wants the install folder");
        let typed = inst.to_string_lossy().to_string();
        assert_eq!(given(&format!(" \"{typed}\\\" ")), Some(inst.join("game")), "typed: install folder");
        assert_eq!(given(&inst.join("game").to_string_lossy()), Some(inst.join("game")), "typed: its game folder");
        assert_eq!(given(&root.join("Empty").to_string_lossy()), None);
        assert_eq!(given(""), None);
        let _ = std::fs::remove_dir_all(&root);
    }
}
