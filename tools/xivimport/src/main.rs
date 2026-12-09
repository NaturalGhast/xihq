//! xihq-xivimport: copies FFXIV interface textures from your own installed FFXIV client into a local
//! folder, so XIHQ can draw its windows with FFXIV's look.
//!
//! It reads the client's files (never changes them) and writes PNGs plus a `parts.lua` that says which
//! rectangle of which texture each interface piece is, XIV's mouse cursors into cursor\ (cursors.rs), and the
//! target ring's effect textures into tex\vfx\ (vfx.rs).
//! The output goes to Ashita's config folder for XIHQ;
//! it is not part of XIHQ and is never committed or shipped.
//!
//! Usage: xihq-xivimport [--status <file>] <ffxiv folder | auto> <output folder> [theme] [addon ...]
//!   ffxiv folder: where FFXIV is installed (or its game folder); auto: found by itself (detect.rs)
//!   theme: all (default: Dark into tex\, and every other theme the client has into tex\<theme>\, listed
//!          in themes.lua), or one of THEMES' ids alone (into tex\)
//!   addon: interface names to read (each is ui/uld/<name>.uld); a built-in list when none are given.
//!   --status: a file to say how it is going in, for XIHQ's settings (they run this in the background).
//!   xihq-xivimport --find: prints where FFXIV is.
//!   xihq-xivimport --status <file> --detect: says in the status file whether FFXIV is here ("found" and its
//!   game folder, or "missing"); copies nothing. XIHQ runs it hidden on its first load.
//!   xihq-xivimport --icons <ffxiv folder | auto> <folder> <from>-<to> ...: icons by id range, <id>.png each,
//!          for the default-icon tools' similarity check (stays on this PC).
//!   xihq-xivimport --update check|fetch ...: XIHQ's in-game updater's downloads (update.rs).
//!   xihq-xivimport --wiki <url> <out>: a wiki page for XIHQ's /wiki reader (update.rs).
//!   xihq-xivimport --get <url> <out>: a picture for XIHQ's Help Guide, from GitHub (update.rs).
//!
//! It is a plain Windows program, so it also runs under Wine or Proton (Linux, Steam Deck) with the game.

mod cursors;
mod detect;
mod elementhq;
mod padglyph;
mod swap;
mod timeline;
mod update;
mod vfx;

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};

use physis::resource::{ResourceResolver, SqPackResource};
use physis::tex::Texture;

/// What this importer's output holds, written to xiv\import.lua as `version`. Bump it whenever the import
/// gains parts (a new interface, sheet or file XIHQ draws with), and set XIHQ's modules/ui/autoimport.lua
/// FORMAT to the same: an older import (or one with no stamp, 0) is then re-imported by itself in game.
/// 1: the gamepad art (button glyphs, MainCross, Cursor, CursorRect, the pad pictures, timelines).
/// 2: the element icons (0.9.5).
pub const FORMAT: u32 = 2;

/// The stamp, xiv\import.lua (written last: an import cut short has none, or the old one).
fn stamp_lua() -> String {
    format!("-- Written by xihq-xivimport: what this import holds (XIHQ re-imports an older one).\nreturn {{ version = {FORMAT} }}\n")
}

/// Interfaces whose textures and parts XIHQ uses (windows, bars, lists, buttons, icons' frames).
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
    "MiniTalk", "Talk", "BattleTalk",   // NPC speech balloons and boxes
    "TargetCursor",                     // the arrow over the target (and the lock-on ring)
    "EurekaElementalEdit",              // its painted element art: XIHQ's element icons drawn large (ui/elements)
    // gamepad mode's own (docs/development.md): the main menu, the WXHB, the hand and focus frame, the button
    // help pill, the cross hotbar's editor, and the controller settings' pad pictures
    "MainCross", "ActionDoubleCrossLeft", "ActionDoubleCrossRight", "ActionCrossEditor", "Cursor",
    "CursorRect", "CursorLocation", "OperationGuide", "ConfigPadCustomize", "ConfigPadCalibration",
];

/// Icons XIHQ draws: you on the maps, the weather and the elements (ui/icon/060000), the gil coin (065000), and the main
/// commands' red-and-gold icons (000000; the ids are the MainCommand sheet's Icon column). Written as the
/// interface
/// "Icons", each icon its own part list (by its id), so they draw like any other piece.
const ICONS: &[u32] = &[
    60443, // you: the blue arrow
    60201, 60202, 60203, 60204, 60205, 60206, 60207, 60208, 60209, 60210, 60211, 60212, 60213, 60214,
    60215, 60216, 60217, 60218, 60222, 60232, // weather (Clear .. Auroras, Gloom; Darkness, Stellar Glare)
    60651, 60652, 60653, 60654, 60655, 60656, // the elements: Fire, Ice, Wind, Earth, Lightning, Water (ui/elements)
    65002, // gil
    // main commands: Character, Inventory, Actions & Traits, Journal, Map, Party Members, Armoury Chest,
    // Currency, System Configuration, Character Configuration; the main menu's Social and Logs buttons
    1, 2, 4, 5, 7, 17, 32, 63, 29, 48, 18, 21,
];

fn icon_path(id: u32, hr: bool) -> String {
    format!("ui/icon/{:06}/{:06}{}.tex", id / 1000 * 1000, id, if hr { "_hr1" } else { "" })
}

/// Exports icons; returns (id, texture key, width, height, high resolution) of those found.
fn export_icons(res: &mut ResourceResolver, out: &Path, ids: &[u32], textures: &mut BTreeMap<String, (u32, u32, u32, u32)>)
    -> Vec<(u32, String, u32, u32, bool)> {
    let mut done = Vec::new();
    for &id in ids {
        let key = format!("icon_{id:06}");
        let target = out.join("tex").join(format!("{key}.png"));
        for hr in [true, false] {
            if let Some(size) = export_texture(res, &icon_path(id, hr), &target) {
                textures.insert(key.clone(), size);
                done.push((id, key.clone(), size.0, size.1, hr));
                break;
            }
        }
    }
    done
}

/// FFXIV's interface themes: (XIHQ's id, the client's folder under ui/uld, the name). Each themed texture
/// of an interface has its own version in each folder. The last two are named by how they look.
const THEMES: &[(&str, &str, &str)] = &[
    ("dark", "", "Dark"),
    ("light", "img01/", "Light"),
    ("classic", "img02/", "Classic FF"),
    ("clearblue", "img03/", "Clear Blue"),
    ("clearwhite", "img04/", "Clear White"),
    ("cleargreen", "img05/", "Clear Green"),
    ("clearblack", "img06/", "Clear Black"),
    ("clearpink", "img07/", "Clear Pink"),
];

/// A theme's folder; "clear" (the old name) is Clear Blue.
fn theme_dir(theme: &str) -> &'static str {
    let theme = if theme == "clear" { "clearblue" } else { theme };
    THEMES.iter().find(|t| t.0 == theme).map(|t| t.1).unwrap_or("")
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

// ---------------------------------------------------------------- fonts

/// The interface fonts XIHQ draws text with: titles (TrumpGothic), gold capitals (Jupiter), text (AXIS),
/// numbers (Miedinger). Sizes the client doesn't have are skipped.
const FONTS: &[&str] = &[
    "AXIS_12", "AXIS_14", "AXIS_18", "AXIS_36",
    "TrumpGothic_23", "TrumpGothic_34", "TrumpGothic_68",
    "Jupiter_16", "Jupiter_20", "Jupiter_23", "Jupiter_45", "Jupiter_46", "Jupiter_90",
    "Meidinger_16", "Meidinger_20", "Meidinger_40",
    "MiedingerMid_10", "MiedingerMid_12", "MiedingerMid_14", "MiedingerMid_18", "MiedingerMid_36",
];

/// UTF-8 bytes packed big-endian in a u32 (as the .fdt keeps them) -> a code point.
fn utf8_packed(v: u32) -> Option<u32> {
    let bytes: Vec<u8> = v.to_be_bytes().into_iter().skip_while(|&b| b == 0).collect();
    if bytes.is_empty() { return Some(0); }
    std::str::from_utf8(&bytes).ok()?.chars().next().map(|c| c as u32)
}

/// Keeps Latin, punctuation, arrows and the game's own icon glyphs; leaves out CJK (not drawn by XIHQ).
fn wanted(cp: u32) -> bool { cp < 0x2200 || (0x2460..0x2800).contains(&cp) || (0xE000..0xF900).contains(&cp) }

/// Reads the client's font tables (.fdt) and writes fonts.lua, and each font texture's four colour planes
/// as white PNGs with the plane in alpha (the client packs four glyph sheets into one texture's channels).
fn export_fonts(res: &mut ResourceResolver, out: &Path) {
    let dir = out.join("fonts");
    if fs::create_dir_all(&dir).is_err() { return; }
    let mut lua = String::from("-- Written by xihq-xivimport from your own FFXIV client. Not part of XIHQ; never shipped.\n");
    lua.push_str("-- Glyphs: [code point] = { sheet, x, y, w, h, advance, y offset }; sheets are fonts/font<N>_<plane>.png\n");
    lua.push_str("return {\n");
    let mut sheets_used = std::collections::BTreeSet::new();
    let mut fonts_done = 0;
    let mut big = BigSource::default();   // Jupiter_46, the source of the large Jupiter
    for name in FONTS {
        let Ok(b) = res.read(&format!("common/font/{name}.fdt")) else { continue };
        if b.get(0..8) != Some(b"fcsv0100") { continue; }
        let (Some(fth), Some(knh)) = (u32_at(&b, 8), u32_at(&b, 12)) else { continue };
        let fth = fth as usize;
        if b.get(fth..fth + 4) != Some(b"fthd") { continue; }
        // fthd: glyph count, kerning count, (pad), sheet width, height, size, line height, ascent
        let count = u32_at(&b, fth + 4).unwrap_or(0) as usize;
        let tex_w = u16_at(&b, fth + 16).unwrap_or(0);
        let tex_h = u16_at(&b, fth + 18).unwrap_or(0);
        let size = f32::from_le_bytes(b[fth + 20..fth + 24].try_into().unwrap());
        let line = u32_at(&b, fth + 24).unwrap_or(0);
        let ascent = u32_at(&b, fth + 28).unwrap_or(0);
        let is_big = *name == BIG_FROM;
        if is_big { big.size = size; big.line = line; big.ascent = ascent; }
        let _ = writeln!(lua, "  [{}] = {{ size = {size}, line = {line}, ascent = {ascent}, tw = {tex_w}, th = {tex_h}, g = {{", lua_str(name));
        let mut o = fth + 0x20;   // the glyph table follows the 0x20-byte header
        for _ in 0..count.min(20000) {
            let (Some(cu), Some(ti), Some(x), Some(y)) = (u32_at(&b, o), u16_at(&b, o + 6), u16_at(&b, o + 8), u16_at(&b, o + 10)) else { break };
            let (w, h) = (b[o + 12], b[o + 13]);
            let (adv, oy) = (b[o + 14] as i8, b[o + 15] as i8);
            o += 16;
            let Some(cp) = utf8_packed(cu) else { continue };
            if !wanted(cp) { continue; }
            sheets_used.insert(ti);
            if is_big && cp < 0x250 { big.glyphs.push((cp, ti, x, y, w, h, w as i32 + adv as i32, oy as i32)); }
            let _ = writeln!(lua, "    [{cp}] = {{ {ti}, {x}, {y}, {w}, {h}, {}, {oy} }},", w as i32 + adv as i32);
        }
        lua.push_str("  }, k = {");
        let knh = knh as usize;
        if knh > 0 && b.get(knh..knh + 4) == Some(b"knhd") {
            let kc = u32_at(&b, knh + 4).unwrap_or(0) as usize;
            let mut k = knh + 16;
            for _ in 0..kc.min(20000) {
                let (Some(l), Some(r), Some(off)) = (u32_at(&b, k), u32_at(&b, k + 4), u32_at(&b, k + 12)) else { break };
                k += 16;
                let (Some(lc), Some(rc)) = (utf8_packed(l), utf8_packed(r)) else { continue };
                if wanted(lc) && wanted(rc) && off != 0 {
                    let _ = write!(lua, " [{}] = {},", lc as u64 * 65536 + rc as u64, off as i32);
                    if is_big { big.kerning.push((lc as u64 * 65536 + rc as u64, off as i32)); }
                }
            }
        }
        lua.push_str(" } },\n");
        fonts_done += 1;
    }
    // each sheet index: texture file = index / 4 (font1.tex ...), plane = index % 4
    let files: std::collections::BTreeSet<u16> = sheets_used.iter().map(|ti| ti / 4).collect();
    let mut planes_written = 0;
    for f in files {
        let path = format!("common/font/font{}.tex", f + 1);
        // The font textures are B4G4R4A4 (format 0x1440): four 4-bit planes per 16-bit pixel. Read the
        // first surface straight from the file (the texture header gives its offset at 0x1C).
        let Ok(raw) = res.read(&path) else { continue };
        let (Some(format), Some(w), Some(h)) = (u32_at(&raw, 4), u16_at(&raw, 8), u16_at(&raw, 10)) else { continue };
        if format != 0x1440 { eprintln!("{path}: unexpected format {format:#x}, skipped"); continue; }
        let (w, h) = (w as u32, h as u32);
        let start = u32_at(&raw, 0x1C).unwrap_or(0x50) as usize;
        let Some(px) = raw.get(start..start + (w * h * 2) as usize) else { continue };
        for plane in 0..4u16 {
            if !sheets_used.contains(&(f * 4 + plane)) { continue; }
            // which nibble holds this plane: the client's channel order is B, G, R, A (plane 0 = red)
            let shift = [8u32, 4, 0, 12][plane as usize];
            let mut img = vec![255u8; (w * h * 4) as usize];
            for i in 0..(w * h) as usize {
                let v = u16::from_le_bytes([px[i * 2], px[i * 2 + 1]]);
                img[i * 4 + 3] = ((v >> shift) & 0xF) as u8 * 17;
            }
            let ti = f * 4 + plane;
            if big.glyphs.iter().any(|g| g.1 == ti) {
                big.planes.insert(ti, (w, h, img.iter().skip(3).step_by(4).copied().collect()));
            }
            if write_png(&dir.join(format!("font{}_{}.png", f + 1, plane)), w, h, &img).is_ok() { planes_written += 1; }
        }
    }
    let big_sheets = write_big(&big, &dir, &mut lua);
    if big_sheets > 0 { fonts_done += 1; planes_written += big_sheets; }
    lua.push_str("}\n");
    if fs::write(out.join("fonts.lua"), lua).is_ok() {
        println!("{fonts_done} fonts, {planes_written} glyph sheets written");
    }
}

// The client's largest Jupiter with every letter is 46; drawn as tall as a zone's name on a 4K screen
// it is blown up nearly four times and blurs. So a large Jupiter is made from it: each glyph enlarged
// smoothly (Catmull-Rom), its edge sharpened again, packed into sheets of its own.
const BIG_FROM: &str = "Jupiter_46";
const BIG_SCALE: u32 = 4;
const BIG_SHEET: u32 = 2048;
const BIG_FIRST: u16 = 400;   // its sheets' indices: fonts/font<index / 4 + 1>_<index % 4>.png (font101_0.png ...)

#[derive(Default)]
struct BigSource {
    size: f32, line: u32, ascent: u32,
    glyphs: Vec<(u32, u16, u16, u16, u8, u8, i32, i32)>,   // code point, sheet, x, y, w, h, advance, y offset
    kerning: Vec<(u64, i32)>,
    planes: std::collections::HashMap<u16, (u32, u32, Vec<u8>)>,   // sheet -> (w, h, coverage)
}

fn catmull(p0: f32, p1: f32, p2: f32, p3: f32, t: f32) -> f32 {
    0.5 * (2.0 * p1 + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t)
}

/// A glyph cell enlarged s times, sharpened: (its width, height, coverage).
fn enlarge(cov: &[u8], sw: u32, x: u32, y: u32, w: u32, h: u32, s: u32) -> (u32, u32, Vec<u8>) {
    let at = |cx: i64, cy: i64| -> f32 {
        if cx < 0 || cy < 0 || cx >= w as i64 || cy >= h as i64 { return 0.0; }
        cov[((y as i64 + cy) * sw as i64 + x as i64 + cx) as usize] as f32 / 255.0
    };
    let (ow, oh) = (w * s, h * s);
    let half = 1.0 / s as f32;   // the edge's softness, in coverage: about a pixel at the new size
    let (lo, hi) = (0.5 - half, 0.5 + half);
    let mut out = vec![0u8; (ow * oh) as usize];
    for oy in 0..oh {
        let fy = (oy as f32 + 0.5) / s as f32 - 0.5;
        let (iy, ty) = (fy.floor() as i64, fy - fy.floor());
        for ox in 0..ow {
            let fx = (ox as f32 + 0.5) / s as f32 - 0.5;
            let (ix, tx) = (fx.floor() as i64, fx - fx.floor());
            let mut col = [0f32; 4];
            for (j, c) in col.iter_mut().enumerate() {
                let yy = iy - 1 + j as i64;
                *c = catmull(at(ix - 1, yy), at(ix, yy), at(ix + 1, yy), at(ix + 2, yy), tx);
            }
            let a = catmull(col[0], col[1], col[2], col[3], ty);
            let t = ((a - lo) / (hi - lo)).clamp(0.0, 1.0);
            out[(oy * ow + ox) as usize] = (t * t * (3.0 - 2.0 * t) * 255.0 + 0.5) as u8;
        }
    }
    (ow, oh, out)
}

/// Writes the large Jupiter's sheets and its entry in fonts.lua; the number of sheets written.
fn write_big(big: &BigSource, dir: &Path, lua: &mut String) -> u32 {
    if big.glyphs.len() < 100 || big.size <= 0.0 { return 0; }
    let s = BIG_SCALE;
    let mut sheets: Vec<Vec<u8>> = vec![];
    let (mut px, mut py, mut row_h) = (0u32, 0u32, 0u32);
    let mut entries = String::new();
    for &(cp, ti, x, y, w, h, adv, oy) in &big.glyphs {
        let Some((sw, _, cov)) = big.planes.get(&ti) else { continue };
        let (gw, gh, mut g) = if w == 0 || h == 0 { (0, 0, vec![]) } else { enlarge(cov, *sw, x as u32, y as u32, w as u32, h as u32, s) };
        // only the rows with ink (and a pixel either side) go in the sheet
        let ink = |r: u32| (0..gw).any(|c| g[(r * gw + c) as usize] > 0);
        let top = (0..gh).find(|&r| ink(r)).map_or(0, |r| r.saturating_sub(1));
        let bottom = (0..gh).rev().find(|&r| ink(r)).map_or(0, |r| (r + 2).min(gh));
        let th = bottom.saturating_sub(top);
        if th > 0 { g = g[(top * gw) as usize..(bottom * gw) as usize].to_vec(); }
        let (cw, ch) = if th > 0 { (gw, th) } else { (0, 0) };
        if px + cw + 1 > BIG_SHEET { px = 0; py += row_h + 1; row_h = 0; }
        if sheets.is_empty() || py + ch + 1 > BIG_SHEET {
            sheets.push(vec![0u8; (BIG_SHEET * BIG_SHEET) as usize]);
            px = 0; py = 0; row_h = 0;
        }
        let sheet = sheets.last_mut().unwrap();
        for r in 0..ch {
            let d = ((py + r) * BIG_SHEET + px) as usize;
            sheet[d..d + cw as usize].copy_from_slice(&g[(r * cw) as usize..((r + 1) * cw) as usize]);
        }
        let index = BIG_FIRST + sheets.len() as u16 - 1;
        let _ = writeln!(entries, "    [{cp}] = {{ {index}, {px}, {py}, {cw}, {ch}, {}, {} }},", adv * s as i32, oy * s as i32 + top as i32);
        px += cw + 1;
        row_h = row_h.max(ch);
    }
    let mut written = 0;
    for (i, sheet) in sheets.iter().enumerate() {
        let index = BIG_FIRST as u32 + i as u32;
        let mut img = vec![255u8; (BIG_SHEET * BIG_SHEET * 4) as usize];
        for (p, &a) in sheet.iter().enumerate() { img[p * 4 + 3] = a; }
        let name = format!("font{}_{}.png", index / 4 + 1, index % 4);
        if write_png(&dir.join(name), BIG_SHEET, BIG_SHEET, &img).is_ok() { written += 1; }
    }
    if written as usize != sheets.len() { return 0; }
    let _ = writeln!(lua, "  [\"Jupiter_{}\"] = {{ size = {}, line = {}, ascent = {}, tw = {BIG_SHEET}, th = {BIG_SHEET}, g = {{",
        (big.size * s as f32).round() as u32, big.size * s as f32, big.line * s, big.ascent * s);
    lua.push_str(&entries);
    lua.push_str("  }, k = {");
    for &(k, off) in &big.kerning { let _ = write!(lua, " [{k}] = {},", off * s as i32); }
    lua.push_str(" } },\n");
    written
}

// ---------------------------------------------------------------- how it is going

/// The status file XIHQ's settings follow (--status): three lines and on: running, done or failed; the time
/// (Unix seconds); what it is doing or what went wrong.
static STATUS: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();

fn status(state: &str, message: &str) {
    let Some(path) = STATUS.get() else { return };
    if let Some(dir) = path.parent() { let _ = fs::create_dir_all(dir); }
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    let _ = fs::write(path, format!("{state}\n{now}\n{message}"));
}

const USAGE: &str = "usage: xihq-xivimport [--status <file>] <xiv folder | auto> <output folder> [all|dark|light|classic|clearblue|...] [addon ...]\n       xihq-xivimport --find\n       xihq-xivimport --status <file> --detect";
const NOT_FOUND: &str = "XIV wasn't found on this PC. If it is installed, give its folder (the one with game\\sqpack in it): XIV folder in XIHQ's settings.";

fn main() {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    if let Some(i) = args.iter().position(|a| a == "--status") {
        if i + 1 < args.len() { let _ = STATUS.set(PathBuf::from(args.remove(i + 1))); }
        args.remove(i);
    }
    // a crash says so in the status file too
    let default_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        let msg = info.payload().downcast_ref::<&str>().map(|s| s.to_string())
            .or_else(|| info.payload().downcast_ref::<String>().cloned()).unwrap_or_default();
        status("failed", &format!("The importer stopped: {msg}"));
        default_hook(info);
    }));
    // --update check|fetch ...: XIHQ's in-game updater, run hidden in the background (update.rs)
    if args.first().map(String::as_str) == Some("--update") { std::process::exit(update::run(&args[1..])); }
    // --wiki <url> <out>: one wiki API page for XIHQ's /wiki reader (update.rs)
    if args.first().map(String::as_str) == Some("--wiki") { std::process::exit(update::wiki(&args[1..])); }
    // --get <url> <out>: one picture for XIHQ's Help Guide (update.rs)
    if args.first().map(String::as_str) == Some("--get") { std::process::exit(update::picture(&args[1..])); }
    // --detect: whether XIV is here, said in the status file only ("found" and its game folder, or "missing");
    // nothing copied. XIHQ runs it hidden on its first load, to offer the import.
    if args.first().map(String::as_str) == Some("--detect") {
        match detect::find() {
            Some(g) => { status("found", &g.display().to_string()); println!("{}", g.display()); }
            None => { status("missing", ""); std::process::exit(1); }
        }
        return;
    }
    // --find: where FFXIV is (its game folder), for scripts and to check
    if args.first().map(String::as_str) == Some("--find") {
        match detect::find() {
            Some(g) => println!("{}", g.display()),
            None => { eprintln!("{NOT_FOUND}"); std::process::exit(1); }
        }
        return;
    }
    // --probe-icons <game> <folder> <from> <to>: every icon in the range as icon_NNNNNN.png (to find ids)
    if args.len() == 5 && args[0] == "--probe-icons" {
        let mut res = ResourceResolver::new();
        res.add_source(SqPackResource::from_existing(&args[1]));
        let out = PathBuf::from(&args[2]);
        fs::create_dir_all(out.join("tex")).expect("can't make the output folder");
        let (from, to): (u32, u32) = (args[3].parse().unwrap_or(0), args[4].parse().unwrap_or(0));
        let ids: Vec<u32> = (from..=to).collect();
        let mut t = BTreeMap::new();
        let n = export_icons(&mut res, &out, &ids, &mut t).len();
        println!("{n} icons written");
        return;
    }
    // --icons <game | auto> <folder> <from>-<to> ...: XIV's icons in those id ranges, each <id>.png at its own
    // size (high resolution when the client has it), as the reference set the default-icon tools check their
    // pictures against (tools/icongen, docs/icon-gen/plan.md 5). Stays on this PC; never committed or shipped.
    if args.len() >= 4 && args[0] == "--icons" {
        let game = if args[1].eq_ignore_ascii_case("auto") { detect::find() } else { detect::given(&args[1]) };
        let Some(game) = game else { eprintln!("{NOT_FOUND}"); std::process::exit(1); };
        let out = detect::to_path(&args[2]);
        fs::create_dir_all(&out).expect("can't make the output folder");
        let _ = fs::write(out.join("NOT-PART-OF-XIHQ.txt"),
            "XIV's own icons, read from this PC's FFXIV client by xihq-xivimport --icons, for the default-icon\n\
             tools' similarity check. Never commit, share or ship them.\n");
        let mut res = ResourceResolver::new();
        res.add_source(SqPackResource::from_existing(&game.to_string_lossy()));
        let mut n = 0;
        for range in &args[3..] {
            let (a, b) = range.split_once('-').unwrap_or((range, range));
            let (from, to): (u32, u32) = (a.parse().unwrap_or(1), b.parse().unwrap_or(0));
            for id in from..=to {
                for hr in [true, false] {
                    let Ok(tex) = res.parsed::<Texture>(&icon_path(id, hr)) else { continue };
                    let Some(rgba) = tex.decode(0, 0) else { continue };
                    if write_png(&out.join(format!("{id:06}.png")), rgba.width as u32, rgba.height as u32, &rgba.data).is_ok() {
                        n += 1;
                    }
                    break;
                }
            }
        }
        println!("{n} icons written to {}", out.display());
        return;
    }
    if args.len() < 2 {
        eprintln!("{USAGE}");
        std::process::exit(2);
    }
    status("running", "Looking for XIV...");
    let game = if args[0].is_empty() || args[0].eq_ignore_ascii_case("auto") {
        detect::find().ok_or_else(|| NOT_FOUND.to_string())
    } else {
        detect::given(&args[0]).ok_or_else(|| format!(
            "XIV isn't in '{}'. Give the folder it is installed in (the one with game\\sqpack in it).", args[0]))
    };
    let result = game.and_then(|g| import(&g, &args[1..]));
    match result {
        Ok(summary) => status("done", &summary),
        Err(e) => {
            status("failed", &e);
            eprintln!("{e}");
            std::process::exit(1);
        }
    }
}

/// Reads the interfaces, icons and fonts from the client at game into the output folder (rest[0]); rest[1]:
/// the theme; rest[2..]: the interfaces (the built-in list when none). Returns what was done, in a line.
/// It is built beside the real folder and swapped in only when complete (swap.rs): a run cut short or failed
/// leaves the import XIHQ has as it was.
fn import(game: &Path, rest: &[String]) -> Result<String, String> {
    let dest = detect::to_path(&rest[0]);   // a Linux path (under Wine) is on Z:
    let work = swap::prepare(&dest)?;
    match build(game, &work, rest) {
        Ok(summary) => swap::commit(&work, &dest).map(|_| summary),
        Err(e) => { swap::abandon(&work); Err(e) }
    }
}

/// The import itself, written into out (the folder beside the real one).
fn build(game: &Path, out: &Path, rest: &[String]) -> Result<String, String> {
    let out = out.to_path_buf();
    let theme = rest.get(1).map(String::as_str).unwrap_or("all");
    let all = theme == "all";
    let theme = if all { "dark" } else { theme };
    let addons: Vec<String> = if rest.len() > 2 { rest[2..].to_vec() } else { DEFAULT_ADDONS.iter().map(|s| s.to_string()).collect() };
    let tdir = theme_dir(theme);
    println!("XIV: {}", game.display());

    let mut res = ResourceResolver::new();
    res.add_source(SqPackResource::from_existing(&game.to_string_lossy()));
    fs::create_dir_all(out.join("tex")).map_err(|e| format!("Can't make the output folder: {e}"))?;

    let mut lua = String::new();
    lua.push_str("-- Written by xihq-xivimport from your own FFXIV client. Not part of XIHQ; never shipped.\n");
    let _ = writeln!(lua, "return {{ theme = {}, hr = 2, textures = {{}}, addons = {{", lua_str(theme));
    let mut textures: BTreeMap<String, (u32, u32, u32, u32)> = BTreeMap::new();
    let (mut found, mut missing) = (0, Vec::new());
    let mut themed: BTreeMap<String, (String, String)> = BTreeMap::new();   // key -> (folder, file)

    for (i, name) in addons.iter().enumerate() {
        if i % 5 == 0 { status("running", &format!("Copying the interface ({} of {})...", i + 1, addons.len())); }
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
            if a.themed { themed.insert(key.clone(), (dir.to_string(), file.clone())); }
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
        lua.push_str("    },\n");
        if timeline::ANIMATED.contains(&name.as_str()) { lua.push_str(&timeline::lua(&bytes)); }
        lua.push_str("  },\n");
    }
    if found == 0 {
        return Err(format!("Nothing could be read from XIV in '{}' (is it fully installed and updated?).", game.display()));
    }
    // the map icons, as the interface "Icons": asset n is an icon, part list <id> is all of it (in half pixels,
    // as the interfaces' parts are, when the icon is the high-resolution one)
    status("running", "Copying the map icons...");
    let icons = export_icons(&mut res, &out, ICONS, &mut textures);
    if !icons.is_empty() {
        lua.push_str("  [\"Icons\"] = {\n    assets = {\n");
        for (n, (_, key, _, _, _)) in icons.iter().enumerate() { let _ = writeln!(lua, "      [{}] = {},", n + 1, lua_str(key)); }
        lua.push_str("    },\n    parts = {\n");
        for (n, (id, _, w, h, hr)) in icons.iter().enumerate() {
            let (pw, ph) = if *hr { (w / 2, h / 2) } else { (*w, *h) };
            let _ = writeln!(lua, "      [{id}] = {{ {{ {}, 0, 0, {pw}, {ph} }}, }},", n + 1);
        }
        lua.push_str("    },\n  },\n");
    }
    // the element icons, made small from Eureka's painted art (elementhq.rs)
    status("running", "Making the element icons...");
    if let Some((part, size)) = elementhq::export(&mut res, &out) {
        lua.push_str(&part);
        textures.insert("ElementsHQ".to_string(), size);
    }
    lua.push_str("} }\n");
    let mut tl = String::from("-- Written by xihq-xivimport. Not part of XIHQ; never shipped.\nreturn {\n");
    for (k, (w, h, pw, ph)) in &textures { let _ = writeln!(tl, "  [{}] = {{ {w}, {h}, {pw}, {ph} }},", lua_str(k)); }
    tl.push_str("}\n");

    // the other themes: their versions of the themed textures, each in tex\<theme>\
    let mut themes_lua = String::from("-- Written by xihq-xivimport from your own FFXIV client. Not part of XIHQ; never shipped.\n");
    let _ = writeln!(themes_lua, "return {{ base = {}, list = {{", lua_str(theme));
    let base_name = THEMES.iter().find(|t| t.0 == theme).map(|t| t.2).unwrap_or("Dark");
    let _ = writeln!(themes_lua, "  {{ id = {}, name = {} }},", lua_str(theme), lua_str(base_name));
    let mut theme_count = 1;
    if all {
        for (id, tdir, name) in THEMES.iter().skip(1) {
            if res.read(&format!("ui/uld/{tdir}ButtonA_hr1.tex")).is_err() { continue; }   // not in this client
            status("running", &format!("Copying the {name} theme..."));
            let dir_out = out.join("tex").join(id);
            fs::create_dir_all(&dir_out).map_err(|e| format!("Can't make the output folder: {e}"))?;
            let _ = writeln!(themes_lua, "  {{ id = {}, name = {}, tex = {{", lua_str(id), lua_str(name));
            for (key, (dir, file)) in &themed {
                if let Some((w, h, pw, ph)) = export_texture(&mut res, &format!("{dir}/{tdir}{file}_hr1.tex"), &dir_out.join(format!("{key}.png"))) {
                    let _ = writeln!(themes_lua, "    [{}] = {{ {w}, {h}, {pw}, {ph} }},", lua_str(key));
                }
            }
            themes_lua.push_str("  } },\n");
            theme_count += 1;
        }
    }
    themes_lua.push_str("} }\n");

    status("running", "Copying the mouse cursors...");
    let cursor_count = cursors::export(&mut res, game, &out);

    status("running", "Copying the target ring...");
    let vfx_count = vfx::export(&mut res, &out);

    status("running", "Copying the controller buttons...");
    let pad_count = padglyph::export(&mut res, &out);

    status("running", "Copying the typefaces...");
    export_fonts(&mut res, &out);
    fs::write(out.join("parts.lua"), lua).map_err(|e| format!("Can't write parts.lua: {e}"))?;
    fs::write(out.join("textures.lua"), tl).map_err(|e| format!("Can't write textures.lua: {e}"))?;
    fs::write(out.join("themes.lua"), themes_lua).map_err(|e| format!("Can't write themes.lua: {e}"))?;
    fs::write(out.join("import.lua"), stamp_lua()).map_err(|e| format!("Can't write import.lua: {e}"))?;
    println!("{found} interfaces read, {} textures written to {}", textures.len(), out.display());
    if !missing.is_empty() { println!("not in this client: {}", missing.join(", ")); }
    println!("{cursor_count} mouse cursors written to {}", out.join("cursor").display());
    println!("{vfx_count} target ring textures written to {}", out.join("tex").join("vfx").display());
    println!("{pad_count} controller button pictures written to {}", out.join("tex").join("pad").display());
    let themes_said = if theme_count > 1 { format!(", {theme_count} themes") } else { String::new() };
    let cursors_said = if cursor_count > 0 { format!(", {cursor_count} cursors") } else { String::new() };
    Ok(format!("{found} interfaces read, {} textures written{themes_said}{cursors_said}", textures.len()))
}
