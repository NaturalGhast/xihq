//! xifui-xivimport: copies FFXIV interface textures from your own installed FFXIV client into a local
//! folder, so xifui can draw its windows with FFXIV's look.
//!
//! It reads the client's files (never changes them) and writes PNGs plus a `parts.lua` that says which
//! rectangle of which texture each interface piece is. The output goes to Ashita's config folder for xifui;
//! it is not part of xifui and is never committed or shipped.
//!
//! Usage: xifui-xivimport <ffxiv game folder> <output folder> [theme] [addon ...]
//!   theme: dark (default), light, classic, clear
//!   addon: interface names to read (each is ui/uld/<name>.uld); a built-in list when none are given.

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};

use physis::resource::{ResourceResolver, SqPackResource};
use physis::tex::Texture;

/// Interfaces whose textures and parts xifui uses (windows, bars, lists, buttons, icons' frames).
const DEFAULT_ADDONS: &[&str] = &[
    "Character", "CharacterStatus", "CharacterProfile", "CharacterClass", "Inventory", "InventoryGrid",
    "InventoryLarge", "InventoryExpansion", "ArmouryBoard", "ActionMenu", "ActionMenuActionSetting",
    "ActionBar", "ActionCross", "PartyList", "TargetInfo", "TargetInfoMainTarget", "TargetInfoCastBar",
    "TargetInfoBuffDebuff", "FocusTargetInfo", "Parameter", "MainCommand", "Money", "Exp", "Status",
    "NaviMap", "AreaMap", "ContextMenu", "ContextIconMenu", "ContextMenuTitle", "ToolTipS", "TooltipS",
    "ItemDetail", "ActionDetail", "ConfigSystem", "ConfigCharacter", "Social", "SocialList", "LinkShell",
    "PartyMemberList", "ToDoList", "Journal", "JournalDetail", "SelectString", "CastBar", "EnemyList",
    "Currency", "Macro", "ChatLog", "ChatLogPanel", "DTR", "Emote", "JobHudNotice", "ItemSearch",
    "LetterList", "ScenarioTree", "HudLayout", "RetainerList",
];

fn theme_dir(theme: &str) -> &'static str {
    match theme {
        "light" => "light/",
        "classic" => "third/",
        "clear" => "fourth/",
        _ => "",
    }
}

fn u16_at(b: &[u8], o: usize) -> Option<u16> { b.get(o..o + 2).map(|s| u16::from_le_bytes([s[0], s[1]])) }
fn u32_at(b: &[u8], o: usize) -> Option<u32> { b.get(o..o + 4).map(|s| u32::from_le_bytes([s[0], s[1], s[2], s[3]])) }

fn find(b: &[u8], magic: &[u8]) -> Option<usize> { b.windows(magic.len()).position(|w| w == magic) }

struct Asset { id: u32, path: String, themed: bool }
struct Part { tex: u32, u: u16, v: u16, w: u16, h: u16 }

/// The asset list ("ashd") and part lists ("tphd") of a .uld. Only the first block of each is read: that is
/// the interface's own (later ones belong to widgets).
fn parse_uld(b: &[u8]) -> (Vec<Asset>, BTreeMap<u32, Vec<Part>>) {
    let mut assets = Vec::new();
    let mut parts = BTreeMap::new();
    if let Some(at) = find(b, b"ashd") {
        let ver = &b[at + 4..at + 8];
        let count = u32_at(b, at + 8).unwrap_or(0) as usize;
        let size = if ver == b"0101" { 56 } else { 52 };
        let mut o = at + 16;
        for _ in 0..count.min(512) {
            let Some(id) = u32_at(b, o) else { break };
            let raw = &b[o + 4..(o + 48).min(b.len())];
            let end = raw.iter().position(|&c| c == 0).unwrap_or(raw.len());
            let path = String::from_utf8_lossy(&raw[..end]).to_string();
            let themed = size == 56 && u32_at(b, o + 52).unwrap_or(0) != 0;
            assets.push(Asset { id, path, themed });
            o += size;
        }
    }
    if let Some(at) = find(b, b"tphd") {
        let count = u32_at(b, at + 8).unwrap_or(0) as usize;
        let mut o = at + 16;
        for _ in 0..count.min(4096) {
            let (Some(id), Some(n), Some(len)) = (u32_at(b, o), u32_at(b, o + 4), u32_at(b, o + 8)) else { break };
            let mut list = Vec::new();
            let mut p = o + 12;
            for _ in 0..n.min(512) {
                let (Some(tex), Some(u), Some(v), Some(w), Some(h)) =
                    (u32_at(b, p), u16_at(b, p + 4), u16_at(b, p + 6), u16_at(b, p + 8), u16_at(b, p + 10)) else { break };
                list.push(Part { tex, u, v, w, h });
                p += 12;
            }
            parts.insert(id, list);
            if len < 12 { break; }
            o += len as usize;
        }
    }
    (assets, parts)
}

fn write_png(path: &Path, w: u32, h: u32, rgba: &[u8]) -> std::io::Result<()> {
    let file = fs::File::create(path)?;
    let mut enc = png::Encoder::new(std::io::BufWriter::new(file), w, h);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    let mut writer = enc.write_header().map_err(std::io::Error::other)?;
    writer.write_image_data(rgba).map_err(std::io::Error::other)?;
    Ok(())
}

/// Writes the texture on a power-of-two canvas (Direct3D 8 would stretch it otherwise), top-left aligned.
/// Returns its own size and the canvas size.
fn export_texture(res: &mut ResourceResolver, game_path: &str, out: &Path) -> Option<(u32, u32, u32, u32)> {
    let tex: Texture = res.parsed::<Texture>(game_path).ok()?;
    let rgba = tex.decode(0, 0)?;
    let (w, h) = (rgba.width as u32, rgba.height as u32);
    let (pw, ph) = (w.next_power_of_two(), h.next_power_of_two());
    let mut canvas = vec![0u8; (pw * ph * 4) as usize];
    for y in 0..h as usize {
        let src = &rgba.data[y * w as usize * 4..(y + 1) * w as usize * 4];
        canvas[y * pw as usize * 4..y * pw as usize * 4 + w as usize * 4].copy_from_slice(src);
    }
    write_png(out, pw, ph, &canvas).ok()?;
    Some((w, h, pw, ph))
}

fn lua_str(s: &str) -> String { format!("{:?}", s) }

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("usage: xifui-xivimport <ffxiv game folder> <output folder> [dark|light|classic|clear] [addon ...]");
        std::process::exit(2);
    }
    let out = PathBuf::from(&args[2]);
    let theme = args.get(3).map(String::as_str).unwrap_or("dark");
    let addons: Vec<String> = if args.len() > 4 { args[4..].to_vec() } else { DEFAULT_ADDONS.iter().map(|s| s.to_string()).collect() };
    let tdir = theme_dir(theme);

    let mut res = ResourceResolver::new();
    res.add_source(SqPackResource::from_existing(&args[1]));
    fs::create_dir_all(out.join("tex")).expect("can't make the output folder");

    let mut lua = String::new();
    lua.push_str("-- Written by xifui-xivimport from your own FFXIV client. Not part of xifui; never shipped.\n");
    let _ = writeln!(lua, "return {{ theme = {}, hr = 2, textures = {{}}, addons = {{", lua_str(theme));
    let mut textures: BTreeMap<String, (u32, u32, u32, u32)> = BTreeMap::new();
    let (mut found, mut missing) = (0, Vec::new());

    for name in &addons {
        let path = format!("ui/uld/{name}.uld");
        let bytes = match res.read(&path) {
            Ok(b) => b,
            Err(_) => { missing.push(name.clone()); continue; }
        };
        found += 1;
        let (assets, parts) = parse_uld(&bytes);
        let _ = writeln!(lua, "  [{}] = {{", lua_str(name));
        lua.push_str("    assets = {\n");
        for a in &assets {
            // ui/uld/Foo.tex -> the high-resolution ui/uld/[theme/]Foo_hr1.tex
            let file = a.path.rsplit('/').next().unwrap_or(&a.path).trim_end_matches(".tex").to_string();
            let dir = a.path.rsplitn(2, '/').nth(1).unwrap_or("ui/uld");
            let themed_dir = if a.themed && !tdir.is_empty() { format!("{dir}/{tdir}") } else { format!("{dir}/") };
            let key = file.clone();
            if !textures.contains_key(&key) {
                let target = out.join("tex").join(format!("{key}.png"));
                let tries = [format!("{themed_dir}{file}_hr1.tex"), format!("{dir}/{file}_hr1.tex"), a.path.clone()];
                let mut done = None;
                for t in &tries {
                    if let Some(size) = export_texture(&mut res, t, &target) { done = Some(size); break; }
                }
                if let Some(size) = done { textures.insert(key.clone(), size); }
            }
            let _ = writeln!(lua, "      [{}] = {},", a.id, lua_str(&key));
        }
        lua.push_str("    },\n    parts = {\n");
        for (id, list) in &parts {
            let _ = write!(lua, "      [{id}] = {{");
            for p in list {
                let _ = write!(lua, " {{ {}, {}, {}, {}, {} }},", p.tex, p.u, p.v, p.w, p.h);
            }
            lua.push_str(" },\n");
        }
        lua.push_str("    },\n  },\n");
    }
    lua.push_str("} }\n");
    let mut tl = String::from("-- Written by xifui-xivimport. Not part of xifui; never shipped.\nreturn {\n");
    for (k, (w, h, pw, ph)) in &textures { let _ = writeln!(tl, "  [{}] = {{ {w}, {h}, {pw}, {ph} }},", lua_str(k)); }
    tl.push_str("}\n");

    fs::write(out.join("parts.lua"), lua).expect("can't write parts.lua");
    fs::write(out.join("textures.lua"), tl).expect("can't write textures.lua");
    println!("{found} interfaces read, {} textures written to {}", textures.len(), out.display());
    if !missing.is_empty() { println!("not in this client: {}", missing.join(", ")); }
}
