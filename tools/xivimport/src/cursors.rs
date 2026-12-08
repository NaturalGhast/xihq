//! XIV's mouse cursors, for XIHQ's cursors that change with what is under the mouse.
//!
//! XIV keeps its mouse cursors in its program, ffxiv_dx11.exe, as Windows cursors (each in three sizes,
//! 64, 128 and 256 pixels, a group per size, with the point that clicks: the hotspot). They are read from
//! there with Windows' own resource calls, which Wine has too. The 128-pixel ones (twice the standard size,
//! like the interface's _hr1 textures) are written as cursor\<kind>.png and the 64-pixel ones as
//! cursor\<kind>_64.png, with cursor\cursors.lua saying each one's hotspot and where its picture is solid.
//! The menu's pointing hand comes from the interface (ui/uld/Cursor_hr1.tex, and Cursor.tex at 64).

use std::fmt::Write as _;
use std::fs;
use std::path::Path;

use physis::resource::ResourceResolver;
use physis::tex::Texture;

/// (XIHQ's name, the cursor group in ffxiv_dx11.exe holding the 128-pixel one, the group holding the
/// 64-pixel one). Named by what XIV shows them for, or, where that isn't sure, by how they look. The
/// 64-pixel groups (129..139, 148..152, 156) are in another order: paired by matching the pictures.
pub const CURSORS: &[(&str, u16, u16)] = &[
    ("arrow", 157, 139),       // the arrow
    ("walk", 158, 138),        // arrow and boot
    ("examine", 159, 132),     // arrow and magnifying glass
    ("talk", 160, 152),        // arrow and speech bubble
    ("interact", 161, 130),    // arrow and hand
    ("attack", 162, 131),      // sword
    ("grab", 163, 136),        // open hand
    ("resize_we", 164, 151),   // left-right arrows
    ("resize_ns", 165, 149),   // up-down arrows
    ("resize_nwse", 166, 150), // diagonal arrows, top-left to bottom-right
    ("resize_nesw", 167, 148), // diagonal arrows, top-right to bottom-left
    ("link", 168, 133),        // pointing finger
    ("text", 169, 129),        // text bar
    ("drop", 170, 134),        // arrow into a page
    ("grabbing", 171, 135),    // closed hand
    ("speech", 172, 156),      // speech bubble with dots
    ("no", 173, 137),          // circle with a line through it
];

/// The size read: 128 pixels, twice the standard 64 (XIV's large cursors); SMALL, the standard ones too.
const SIZE: u32 = 128;
const SMALL: u32 = 64;

pub struct Cursor { pub w: u32, pub h: u32, pub hot: (u32, u32), pub rgba: Vec<u8> }

fn u16_at(b: &[u8], o: usize) -> Option<u16> { b.get(o..o + 2).map(|s| u16::from_le_bytes([s[0], s[1]])) }
fn u32_at(b: &[u8], o: usize) -> Option<u32> { b.get(o..o + 4).map(|s| u32::from_le_bytes([s[0], s[1], s[2], s[3]])) }

/// A Windows cursor resource (RT_CURSOR): the hotspot (two u16), then the picture, a 32-bit bottom-up
/// bitmap (height doubled, its AND mask after the colours) or a PNG.
pub fn decode(b: &[u8]) -> Option<Cursor> {
    let hot = (u16_at(b, 0)? as u32, u16_at(b, 2)? as u32);
    let pic = b.get(4..)?;
    if pic.starts_with(b"\x89PNG") {
        let mut r = png::Decoder::new(std::io::Cursor::new(pic));
        r.set_transformations(png::Transformations::EXPAND | png::Transformations::ALPHA);
        let mut r = r.read_info().ok()?;
        let mut buf = vec![0; r.output_buffer_size()];
        let info = r.next_frame(&mut buf).ok()?;
        if info.color_type != png::ColorType::Rgba || info.bit_depth != png::BitDepth::Eight { return None; }
        buf.truncate(info.buffer_size());
        return Some(Cursor { w: info.width, h: info.height, hot, rgba: buf });
    }
    let head = u32_at(pic, 0)? as usize;
    let w = u32_at(pic, 4)? as i32;
    let h = u32_at(pic, 8)? as i32 / 2;
    let bits = u16_at(pic, 14)?;
    let compression = u32_at(pic, 16)?;
    if bits != 32 || compression != 0 || w <= 0 || h <= 0 || w > 1024 || h > 1024 { return None; }
    let (w, h) = (w as usize, h as usize);
    let colours = pic.get(head..head + w * h * 4)?;
    let mask_stride = w.div_ceil(32) * 4;
    let mask = pic.get(head + w * h * 4..);
    let mut rgba = vec![0u8; w * h * 4];
    let has_alpha = colours.chunks(4).any(|p| p[3] != 0);
    for y in 0..h {
        let src = h - 1 - y;   // bottom-up
        for x in 0..w {
            let s = (src * w + x) * 4;
            let d = (y * w + x) * 4;
            rgba[d] = colours[s + 2];
            rgba[d + 1] = colours[s + 1];
            rgba[d + 2] = colours[s];
            rgba[d + 3] = if has_alpha {
                colours[s + 3]
            } else {
                // no alpha: the AND mask says which pixels are see-through (1)
                let bit = mask.and_then(|m| m.get(src * mask_stride + x / 8)).map(|v| v >> (7 - x % 8) & 1).unwrap_or(0);
                if bit == 1 { 0 } else { 255 }
            };
        }
    }
    Some(Cursor { w: w as u32, h: h as u32, hot, rgba })
}

/// A cursor group (RT_GROUP_CURSOR): its entries' (width, cursor id). The one `want` wide, else the largest.
pub fn pick(group: &[u8], want: u32) -> Option<u16> {
    let count = u16_at(group, 4)? as usize;
    let mut best: Option<(u16, u16)> = None;
    for i in 0..count {
        let o = 6 + i * 14;
        let (w, id) = (u16_at(group, o)?, u16_at(group, o + 12)?);
        let w = if w == 0 { 256 } else { w };
        if w as u32 == want { return Some(id); }
        if best.is_none_or(|b| w > b.0) { best = Some((w, id)); }
    }
    best.map(|b| b.1)
}

/// Where a picture is solid (alpha at least half): x0, y0, x1, y1, x1 and y1 past the last such pixel.
/// The faint shadow round the art is left out.
pub fn solid_box(rgba: &[u8], w: u32, h: u32) -> Option<(u32, u32, u32, u32)> {
    let mut b: Option<(u32, u32, u32, u32)> = None;
    for y in 0..h {
        for x in 0..w {
            if rgba.get(((y * w + x) * 4 + 3) as usize).is_some_and(|&a| a >= 128) {
                b = Some(match b {
                    None => (x, y, x + 1, y + 1),
                    Some((x0, y0, x1, y1)) => (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1)),
                });
            }
        }
    }
    b
}

/// One cursors.lua entry's fields after `file`: hot, w, h, size (the picture's width: 64 standard, 128
/// twice that), scale (size / 64) and box (solid_box).
pub fn fields(c: &Cursor) -> String {
    let mut f = format!("hot = {{ {}, {} }}, w = {}, h = {}, size = {}, scale = {}", c.hot.0, c.hot.1, c.w, c.h,
        c.w, (c.w / SMALL).max(1));
    if let Some((x0, y0, x1, y1)) = solid_box(&c.rgba, c.w, c.h) {
        let _ = write!(f, ", box = {{ {x0}, {y0}, {x1}, {y1} }}");
    }
    f
}

/// The menu's pointing hand: its hotspot is the fingertip, the rightmost solid pixel.
pub fn fingertip(rgba: &[u8], w: u32, h: u32) -> (u32, u32) {
    for x in (0..w).rev() {
        let solid: Vec<u32> = (0..h).filter(|&y| rgba[((y * w + x) * 4 + 3) as usize] >= 128).collect();
        if !solid.is_empty() { return (x, (solid[0] + solid[solid.len() - 1]) / 2); }
    }
    (w / 2, h / 2)
}

/// Reads the cursors from XIV's program in game and the menu hand from its interface, into out\cursor.
/// Returns how many were written.
pub fn export(res: &mut ResourceResolver, game: &Path, out: &Path) -> usize {
    let dir = out.join("cursor");
    if fs::create_dir_all(&dir).is_err() { return 0; }
    let mut lua = String::from("-- Written by xihq-xivimport from your own FFXIV client. Not part of XIHQ; never shipped.\n");
    lua.push_str("-- XIV's mouse cursors, at twice their standard size (size = 128, scale = 2); small: the same at the\n");
    lua.push_str("-- standard size (64). hot: the point that clicks, in the picture's pixels. box: x0, y0, x1, y1 where\n");
    lua.push_str("-- the picture is solid (alpha at least half; its faint shadow left out), x1 and y1 exclusive.\nreturn {\n");
    let mut n = 0;
    let mut put = |name: &str, c: &Cursor, small: Option<&Cursor>, lua: &mut String| {
        if crate::write_png(&dir.join(format!("{name}.png")), c.w, c.h, &c.rgba).is_err() { return; }
        let mut e = format!("  {name} = {{ file = '{name}.png', {}", fields(c));
        if let Some(s) = small {
            if crate::write_png(&dir.join(format!("{name}_64.png")), s.w, s.h, &s.rgba).is_ok() {
                let _ = write!(e, ",\n    small = {{ file = '{name}_64.png', {} }}", fields(s));
            }
        }
        let _ = writeln!(lua, "{e} }},");
        n += 1;
    };
    for (name, c, small) in read_program(&game.join("ffxiv_dx11.exe")) {
        put(name, &c, small.as_ref(), &mut lua);
    }
    let mut hand = |path: &str| -> Option<Cursor> {
        let rgba = res.parsed::<Texture>(path).ok().and_then(|t| t.decode(0, 0))?;
        let (w, h) = (rgba.width as u32, rgba.height as u32);
        if (w * h * 4) as usize != rgba.data.len() { return None; }
        let hot = fingertip(&rgba.data, w, h);
        Some(Cursor { w, h, hot, rgba: rgba.data })
    };
    if let Some(big) = hand("ui/uld/Cursor_hr1.tex") {
        let small = hand("ui/uld/Cursor.tex").filter(|s| s.w * 2 == big.w);
        put("menu", &big, small.as_ref(), &mut lua);
    }
    lua.push_str("}\n");
    if n > 0 && fs::write(dir.join("cursors.lua"), lua).is_err() { return 0; }
    n
}

/// The cursors in XIV's program, by XIHQ's names (those found): the 128-pixel one, and the 64-pixel one.
#[cfg(windows)]
fn read_program(exe: &Path) -> Vec<(&'static str, Cursor, Option<Cursor>)> {
    use std::ffi::c_void;
    use std::os::windows::ffi::OsStrExt;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn LoadLibraryExW(name: *const u16, file: *mut c_void, flags: u32) -> *mut c_void;
        fn FreeLibrary(module: *mut c_void) -> i32;
        fn FindResourceW(module: *mut c_void, name: *const u16, ty: *const u16) -> *mut c_void;
        fn LoadResource(module: *mut c_void, res: *mut c_void) -> *mut c_void;
        fn LockResource(data: *mut c_void) -> *const u8;
        fn SizeofResource(module: *mut c_void, res: *mut c_void) -> u32;
    }
    const AS_DATAFILE: u32 = 0x02;
    const AS_IMAGE_RESOURCE: u32 = 0x20;
    const RT_CURSOR: usize = 1;
    const RT_GROUP_CURSOR: usize = 12;

    let path: Vec<u16> = exe.as_os_str().encode_wide().chain(Some(0)).collect();
    let module = unsafe { LoadLibraryExW(path.as_ptr(), std::ptr::null_mut(), AS_DATAFILE | AS_IMAGE_RESOURCE) };
    if module.is_null() { return Vec::new(); }
    // a resource's bytes, by its numeric id and type (MAKEINTRESOURCE)
    let get = |id: usize, ty: usize| -> Option<Vec<u8>> {
        unsafe {
            let r = FindResourceW(module, id as *const u16, ty as *const u16);
            if r.is_null() { return None; }
            let size = SizeofResource(module, r) as usize;
            let data = LockResource(LoadResource(module, r));
            if data.is_null() || size == 0 { return None; }
            Some(std::slice::from_raw_parts(data, size).to_vec())
        }
    };
    let mut found = Vec::new();
    let read = |group: u16, want: u32| -> Option<Cursor> {
        get(group as usize, RT_GROUP_CURSOR)
            .and_then(|g| pick(&g, want))
            .and_then(|id| get(id as usize, RT_CURSOR))
            .and_then(|b| decode(&b))
    };
    for &(name, group, small) in CURSORS {
        if let Some(c) = read(group, SIZE) {
            let s = read(small, SMALL).filter(|s| s.w * 2 == c.w);
            found.push((name, c, s));
        }
    }
    unsafe { FreeLibrary(module); }
    found
}

#[cfg(not(windows))]
fn read_program(_exe: &Path) -> Vec<(&'static str, Cursor, Option<Cursor>)> { Vec::new() }

#[cfg(test)]
mod tests {
    use super::*;

    /// A 2x2 cursor resource: hotspot (1, 0), 32-bit bottom-up colours, then the AND mask.
    fn resource(alpha: u8) -> Vec<u8> {
        let mut b = vec![1, 0, 0, 0];
        let mut head = vec![0u8; 40];
        head[0..4].copy_from_slice(&40u32.to_le_bytes());
        head[4..8].copy_from_slice(&2i32.to_le_bytes());
        head[8..12].copy_from_slice(&4i32.to_le_bytes());
        head[12..14].copy_from_slice(&1u16.to_le_bytes());
        head[14..16].copy_from_slice(&32u16.to_le_bytes());
        b.extend(head);
        // bottom row first: blue, green; then the top row: red, white (BGRA)
        for px in [[255, 0, 0], [0, 255, 0], [0, 0, 255], [255, 255, 255]] {
            b.extend([px[0], px[1], px[2], alpha]);
        }
        // the mask, bottom row first, 4 bytes a row: bottom-left see-through
        b.extend([0x80, 0, 0, 0, 0, 0, 0, 0]);
        b
    }

    #[test]
    fn decodes_a_bitmap_cursor_top_down_in_rgba() {
        let c = decode(&resource(200)).unwrap();
        assert_eq!((c.w, c.h, c.hot), (2, 2, (1, 0)));
        assert_eq!(&c.rgba[0..4], &[255, 0, 0, 200]);    // top-left: red
        assert_eq!(&c.rgba[8..12], &[0, 0, 255, 200]);   // bottom-left: blue
    }

    #[test]
    fn uses_the_mask_when_there_is_no_alpha() {
        let c = decode(&resource(0)).unwrap();
        assert_eq!(c.rgba[3], 255);    // top-left: solid
        assert_eq!(c.rgba[11], 0);     // bottom-left: see-through
        assert_eq!(c.rgba[15], 255);
    }

    #[test]
    fn picks_the_128_pixel_entry_else_the_largest() {
        let entry = |w: u16, id: u16| { let mut e = vec![0u8; 14]; e[0..2].copy_from_slice(&w.to_le_bytes()); e[12..14].copy_from_slice(&id.to_le_bytes()); e };
        let mut g = vec![0, 0, 2, 0, 3, 0];
        g.extend(entry(64, 5)); g.extend(entry(128, 7)); g.extend(entry(0, 9));
        assert_eq!(pick(&g, SIZE), Some(7));
        assert_eq!(pick(&g, SMALL), Some(5));
        let mut g = vec![0, 0, 2, 0, 2, 0];
        g.extend(entry(64, 5)); g.extend(entry(0, 9));
        assert_eq!(pick(&g, SIZE), Some(9));   // 0 is 256
    }

    #[test]
    fn the_box_is_where_the_picture_is_solid() {
        let (w, h) = (6u32, 5u32);
        let mut rgba = vec![0u8; (w * h * 4) as usize];
        let mut set = |x: u32, y: u32, a: u8| rgba[((y * w + x) * 4 + 3) as usize] = a;
        set(1, 1, 255); set(3, 3, 128);
        set(5, 4, 100); set(0, 0, 40);   // shadow: left out
        assert_eq!(solid_box(&rgba, w, h), Some((1, 1, 4, 4)));
        assert_eq!(solid_box(&vec![0u8; 16], 2, 2), None);
    }

    #[test]
    fn an_entry_says_its_size_and_box() {
        let mut rgba = vec![0u8; 64 * 64 * 4];
        rgba[((10 * 64 + 20) * 4 + 3) as usize] = 255;
        let c = Cursor { w: 64, h: 64, hot: (32, 24), rgba };
        assert_eq!(fields(&c), "hot = { 32, 24 }, w = 64, h = 64, size = 64, scale = 1, box = { 20, 10, 21, 11 }");
    }

    #[test]
    fn every_cursor_has_its_own_groups() {
        let mut seen = std::collections::HashSet::new();
        for &(name, big, small) in CURSORS {
            assert!((157..=173).contains(&big), "{name}");
            assert!((129..=156).contains(&small), "{name}");
            assert!(seen.insert(big) && seen.insert(small), "{name}: a group used twice");
        }
    }

    #[test]
    fn the_menu_hand_points_with_its_rightmost_pixels() {
        let (w, h) = (4u32, 4u32);
        let mut rgba = vec![0u8; 64];
        for (x, y) in [(0, 1), (1, 1), (2, 1), (2, 2), (1, 2)] { rgba[((y * w + x) * 4 + 3) as usize] = 255; }
        assert_eq!(fingertip(&rgba, w, h), (2, 1));
    }
}
